import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/repositories/backup_export_repository.dart';
import 'package:sique/data/repositories/firestore_user_hydrator.dart';
import 'package:sique/data/utils/backup_codec.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  group('Wave 1 SQLite v12 Dirty-Entity Outbox', () {
    test(
      'v11 -> v12 migration preserves rows and adds pending_dirty_entities + pending_dirty_days.revision',
      () {
        final rawDb = sqlite3.openInMemory();
        addTearDown(rawDb.close);

        // Build a v11 database directly.
        for (var v = 1; v <= 11; v++) {
          DatabaseMigrations.applyStepForTest(rawDb, v);
        }
        rawDb.execute(
          "INSERT INTO pending_dirty_days (user_id, date, updated_at) VALUES ('u1', '2026-12-20', '2026-12-20T00:00:00Z');",
        );

        final migrated = DatabaseMigrations.initializeAndMigrate(
          rawDb,
          isInMemory: true,
        );
        expect(migrated, isTrue);

        final ver = rawDb.select('PRAGMA user_version;').first.values.first;
        expect(ver, 12);

        final dayRows = rawDb.select(
          "SELECT user_id, date, revision FROM pending_dirty_days WHERE user_id = 'u1';",
        );
        expect(dayRows, hasLength(1));
        expect(dayRows.first['revision'], 1);

        final tables = rawDb
            .select(
              "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'pending_dirty_entities';",
            )
            .toList();
        expect(tables, hasLength(1));
      },
    );

    test('monotonic revision protects edit-during-push from clearing', () {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      db.markEntityDirty(SyncEntityType.dayNote, '2026-12-25', userId: 'u1');
      final snap1 = db.getPendingDirtyEntityRevisions(userId: 'u1');
      final key = SyncEntityType.snapshotKey(
        SyncEntityType.dayNote,
        '2026-12-25',
      );
      expect(snap1[key], 1);

      // Edit occurs while push is in flight.
      db.markEntityDirty(SyncEntityType.dayNote, '2026-12-25', userId: 'u1');
      expect(db.getPendingDirtyEntityRevisions(userId: 'u1')[key], 2);

      // Clearing revision <= snap1 must keep revision 2 dirty.
      db.clearDirtyEntitiesUpToSnapshot(snap1, userId: 'u1');
      expect(
        db.getPendingDirtyEntityMap(userId: 'u1')[SyncEntityType.dayNote],
        contains('2026-12-25'),
      );

      // Clearing revision <= 2 removes it cleanly.
      db.clearDirtyEntityIfRevision(
        SyncEntityType.dayNote,
        '2026-12-25',
        2,
        userId: 'u1',
      );
      expect(
        db.getPendingDirtyEntityMap(userId: 'u1')[SyncEntityType.dayNote],
        isNull,
      );
    });

    test(
      'guest -> account migration merges dirty flags on PK collision without stranding default_user rows',
      () {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        // Pre-seed target user with revision 1 and guest with revision 3.
        db.markEntityDirty(
          SyncEntityType.dayNote,
          '2026-12-20',
          userId: 'acct_1',
        );
        db.markEntityDirty(SyncEntityType.dayNote, '2026-12-20');
        db.markEntityDirty(SyncEntityType.dayNote, '2026-12-20');
        db.markEntityDirty(SyncEntityType.dayNote, '2026-12-20');

        db.markDayDirty('2026-12-20', userId: 'acct_1');
        db.markDayDirty('2026-12-20');
        db.markDayDirty('2026-12-20');

        final migrated = db.migrateDefaultUserDataTo('acct_1');
        expect(migrated, isTrue);

        expect(
          db.getPendingDirtyEntityRevisions(userId: 'default_user'),
          isEmpty,
        );
        expect(db.getDirtyDayRevisions(userId: 'default_user'), isEmpty);

        final acctEntities = db.getPendingDirtyEntityRevisions(
          userId: 'acct_1',
        );
        expect(
          acctEntities[SyncEntityType.snapshotKey(
            SyncEntityType.dayNote,
            '2026-12-20',
          )],
          4,
        );
        expect(db.getDirtyDayRevisions(userId: 'acct_1')['2026-12-20'], 3);
      },
    );

    test(
      'dual-source day_note stays protected from both root settings and daily_logs null wipe',
      () {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        db.setUserId('u1');

        db.diaryToolsDao.saveDayNote(
          '2026-12-24',
          'Offline note',
          userId: 'u1',
        );

        FirestoreUserHydrator.applyCloudSnapshotToDatabase(
          db,
          const CloudUserSnapshot(
            rootData: {
              'settings': {'day_note:2026-12-24': 'Stale root note'},
            },
            dailyLogs: [
              {'date': '2026-12-24', 'dayNote': null},
            ],
          ),
          userId: 'u1',
        );

        expect(
          db.diaryToolsDao.getDayNote('2026-12-24', userId: 'u1'),
          'Offline note',
        );
      },
    );

    test(
      'ProfileDao.clearUserData and clearAllData wipe pending_dirty_entities',
      () {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        db.markEntityDirty(SyncEntityType.dayNote, '2026-12-21', userId: 'u1');
        db.markEntityDirty(SyncEntityType.dayNote, '2026-12-22', userId: 'u2');

        db.profileDao.clearUserData('u1');
        expect(db.getPendingDirtyEntityRevisions(userId: 'u1'), isEmpty);
        expect(db.getPendingDirtyEntityRevisions(userId: 'u2'), hasLength(1));

        db.profileDao.clearAllData();
        expect(db.getPendingDirtyEntityRevisions(userId: 'u2'), isEmpty);
      },
    );

    test(
      'backup restore preserves unrelated tombstones and marks restored rows dirty under explicit uid',
      () {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        db.recordPendingSyncDelete(
          entityType: SyncEntityType.weightLog,
          entityId: '2026-12-01',
          userId: 'u1',
        );

        final decoded = DecodedBackup(
          schemaVersion: 1,
          exportedAt: '2026-12-20T00:00:00Z',
          profile: const UserProfile(
            id: 'u1',
            name: 'Athlete',
            currentWeightKg: 75,
            targetWeightKg: 70,
            heightCm: 175,
            age: 30,
            isMale: true,
            goalType: GoalType.fatLoss,
            programMode: ProgramMode.coached,
            weeklyRateOfChangePct: -0.5,
            proteinPreference: ProteinPreference.moderate,
            calorieFloor: 1500,
            baselineExpenditureKcal: 2400,
          ),
          foodLogs: const [],
          weightLogs: const [],
          expenditureHistory: const [],
          dailyBiometrics: [
            DailyBiometricsEntry(
              date: '2026-12-19',
              userId: 'u1',
              steps: 9500,
              stepSource: 'hc',
              updatedAt: DateTime.utc(2026, 12, 19),
            ),
          ],
        );

        BackupExportRepository.restoreBackupIntoDatabase(
          db,
          decoded,
          userId: 'u1',
        );

        expect(
          db.getPendingSyncDeleteMap(userId: 'u1')[SyncEntityType.weightLog],
          contains('2026-12-01'),
        );
        final dirty = db.getPendingDirtyEntityMap(userId: 'u1');
        expect(dirty[SyncEntityType.rootProfile], contains('singleton'));
        expect(dirty[SyncEntityType.daySteps], contains('2026-12-19'));
      },
    );

    test(
      'UUID-less negative custom food tombstone matches canonical docId and portionUnits hydrate with isVerified=false',
      () {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        db.setUserId('u1');

        db.recordPendingSyncDelete(
          entityType: SyncEntityType.customFood,
          entityId: 'custom_-5',
          userId: 'u1',
        );

        FirestoreUserHydrator.applyCloudSnapshotToDatabase(
          db,
          const CloudUserSnapshot(
            customFoods: [
              // Deleted UUID-less negative custom food (must NOT resurrect).
              {
                'id': -5,
                'uuid': '',
                'name': 'Deleted Food',
                'caloriesPer100g': 100,
              },
              // Active custom food with embedded portionUnits & forged isVerified=true.
              {
                'id': -8,
                'uuid': 'custom_keep_8',
                'name': 'Paneer Bite',
                'caloriesPer100g': 265,
                'isVerified': true,
                'tags_verified': 1,
                'portionUnits': [
                  {'unitName': 'cube', 'gramWeight': 30.0, 'isDefault': true},
                ],
              },
            ],
          ),
          userId: 'u1',
        );

        final foods = db.foodDao.getCustomFoods(userId: 'u1');
        expect(foods.map((f) => f.name), isNot(contains('Deleted Food')));
        final kept = foods.firstWhere((f) => f.uuid == 'custom_keep_8');
        expect(kept.isVerified, isFalse);
        expect(kept.tagsVerified, 0);

        final units = db.foodDao.getPortionUnitsForFood(kept.id);
        expect(units, hasLength(1));
        expect(units.first.unitName, 'cube');
        expect(units.first.gramWeight, 30.0);
        expect(units.first.isDefault, isTrue);

        // Verify delete-beats-dirty for an entity present in both tables.
        db.markEntityDirty(
          SyncEntityType.customFood,
          'custom_-5',
          userId: 'u1',
        );
        FirestoreUserHydrator.applyCloudSnapshotToDatabase(
          db,
          const CloudUserSnapshot(
            customFoods: [
              {
                'id': -5,
                'uuid': '',
                'name': 'Deleted Food',
                'caloriesPer100g': 100,
              },
            ],
          ),
          userId: 'u1',
        );
        expect(
          db.foodDao.getCustomFoods(userId: 'u1').map((f) => f.name),
          isNot(contains('Deleted Food')),
        );
      },
    );

    test(
      'customFoodDocId helper matches FirestoreUserRepository canonical format',
      () {
        expect(SyncEntityType.customFoodDocId(id: -5, uuid: ''), 'custom_-5');
        expect(SyncEntityType.customFoodDocId(id: -5, uuid: 'a/b/c'), 'a_b_c');
      },
    );
  });
}
