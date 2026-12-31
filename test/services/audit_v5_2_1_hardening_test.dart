import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/repositories/backup_export_repository.dart';
import 'package:sique/data/repositories/firestore_user_repository.dart';
import 'package:sique/data/services/local_notification_service.dart';
import 'package:sique/data/utils/backup_codec.dart';
import 'package:sique/domain/models/food_models.dart';
import 'package:sique/domain/models/lifestyle_models.dart';
import 'package:sique/domain/models/macro_program.dart';
import 'package:sique/domain/models/user_account.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/domain/models/workout_session.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/providers/plate_staging_provider.dart';
import 'package:sique/presentation/screens/auth/delete_account_dialog.dart';
import 'package:sique/presentation/screens/weight_log_modal.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/data_export_dialogs.dart';
import 'package:sique/presentation/widgets/food/staging_plate_sheet.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

class _FakeCloudRepo implements UserCloudRepository {
  final List<String> callLog = [];
  Completer<void>? hydrateGate;
  bool shouldFailDelete = false;
  List<WorkoutSession>? lastPushedWorkouts = [];
  bool lastPushedWorkoutsWasNull = false;

  @override
  Future<void> pushRootState({
    required String uid,
    required UserProfile? profile,
    required Map<String, String> settings,
    required WeeklyMacroProgram? activeProgram,
    required bool onboardingCompleted,
  }) async {
    callLog.add('pushRoot:$uid');
  }

  @override
  Future<void> pushDailyBucket({
    required String uid,
    required String dateStr,
    required List<FoodLogEntry> foodLogs,
    List<WaterLog> waterLogs = const [],
    required bool? dayComplete,
    required String? dayNote,
    required int? steps,
    required String? stepSource,
    required List<FastingSession> fastingSessions,
    List<WorkoutSession>? workouts,
  }) async {
    callLog.add('pushDaily:$dateStr');
    lastPushedWorkouts = workouts;
    lastPushedWorkoutsWasNull = workouts == null;
  }

  @override
  Future<void> deleteWeightLog({
    required String uid,
    required String dateStr,
  }) async {
    if (shouldFailDelete) throw Exception('offline');
    callLog.add('deleteWeight:$dateStr');
  }

  @override
  Future<void> hydrateLocalCache({
    required String uid,
    required AppDatabase db,
  }) async {
    callLog.add('hydrate:$uid');
    if (hydrateGate != null) {
      await hydrateGate!.future;
    }
  }

  @override
  Future<void> pushAllFromLocalCache({
    required String uid,
    required AppDatabase db,
  }) async {
    callLog.add('pushAll:$uid');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) async {}
}

void main() {
  group('v11 Migration & Multi-tenant Cleanup (#8, #13, #14)', () {
    test(
      'v10 -> v11 migration adds pending_sync_deletes & pending_dirty_days',
      () {
        final raw = sqlite.sqlite3.openInMemory();
        addTearDown(raw.close);

        // Start at fresh v11 then downgrade marker + drop v11 tables to simulate v10.
        DatabaseMigrations.initializeAndMigrate(raw, isInMemory: true);
        raw.execute('DROP TABLE pending_sync_deletes;');
        raw.execute('DROP TABLE pending_dirty_days;');
        raw.execute('PRAGMA user_version = 10;');

        final migrated = DatabaseMigrations.initializeAndMigrate(
          raw,
          isInMemory: true,
        );
        expect(migrated, isTrue);
        expect(
          raw.select('PRAGMA user_version;').first.values.first,
          DatabaseMigrations.currentVersion,
        );

        final tables = raw
            .select("SELECT name FROM sqlite_master WHERE type='table';")
            .map((r) => r['name'] as String)
            .toSet();
        expect(
          tables,
          containsAll(['pending_sync_deletes', 'pending_dirty_days']),
        );
      },
    );

    test('clearUserData and clearAllData wipe v11 sync tables', () {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      db.recordPendingSyncDelete(
        entityType: 'weight_log',
        entityId: '2026-12-27',
        userId: 'u1',
      );
      db.markDayDirty('2026-12-27', userId: 'u1');
      db.recordPendingSyncDelete(
        entityType: 'weight_log',
        entityId: '2026-12-26',
        userId: 'u2',
      );
      db.markDayDirty('2026-12-26', userId: 'u2');

      db.clearUserData('u1');
      expect(db.getPendingSyncDeletes(userId: 'u1'), isEmpty);
      expect(db.getDirtyDays(userId: 'u1'), isEmpty);
      expect(db.getPendingSyncDeletes(userId: 'u2'), hasLength(1));
      expect(db.getDirtyDays(userId: 'u2'), contains('2026-12-26'));

      db.clearAllData();
      expect(db.getPendingSyncDeletes(userId: 'u2'), isEmpty);
      expect(db.getDirtyDays(userId: 'u2'), isEmpty);
    });

    test('migrateDefaultUserDataTo deletes orphaned default_user:* keys', () {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      db.setUserId('default_user');
      db.setSetting('unit_system', 'imperial');
      final migrated = db.migrateDefaultUserDataTo('uid_real');
      expect(migrated, isTrue);

      final leftover = db.rawDb.select(
        "SELECT key FROM app_settings WHERE key LIKE 'default_user:%';",
      );
      expect(leftover, isEmpty);
      expect(
        db.settingsDao.getSetting('unit_system', '', userId: 'uid_real'),
        'imperial',
      );
    });
  });

  group('Cloud Sync Hardening (#8, #9, #10, #13)', () {
    test(
      'syncNow replays pending deletes before hydrate and coalesces calls',
      () async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        db.setUserId('u_sync');
        db.saveAccountSession(
          UserAccount(
            id: 'u_sync',
            googleUserId: 'g_sync',
            displayName: 'Sync Tester',
            email: 'sync@test.com',
            createdAt: DateTime(2026, 12, 1),
            updatedAt: DateTime(2026, 12, 1),
          ),
        );
        db.recordPendingSyncDelete(
          entityType: 'weight_log',
          entityId: '2026-12-25',
          userId: 'u_sync',
        );

        final fakeRepo = _FakeCloudRepo()..hydrateGate = Completer<void>();
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            userCloudRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        );
        addTearDown(container.dispose);

        final f1 = container.read(cloudSyncStateProvider.notifier).syncNow();
        final f2 = container.read(cloudSyncStateProvider.notifier).syncNow();
        fakeRepo.hydrateGate!.complete();
        final results = await Future.wait([f1, f2]);
        expect(results, [true, true]);

        // Assert exact ordering of syncNow's own steps (ignoring any trailing
        // background checkCurrentUser hydration triggered by AuthNotifier.build).
        expect(fakeRepo.callLog.take(3).toList(), [
          'deleteWeight:2026-12-25',
          'hydrate:u_sync',
          'pushAll:u_sync',
        ]);
        expect(db.getPendingSyncDeletes(userId: 'u_sync'), isEmpty);
      },
    );

    test(
      'markNotificationDayComplete no-ops on wiped DB and marks dirty when active',
      () {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        // Wiped DB without profile or onboarding completed: no-op.
        final wroteWiped = markNotificationDayComplete(
          db,
          now: DateTime(2026, 12, 27),
        );
        expect(wroteWiped, isFalse);
        expect(db.getDirtyDays(), isEmpty);

        // Active onboarded DB: marks day complete AND marks dirty.
        db.setSetting('onboarding_completed', 'true');
        final wroteActive = markNotificationDayComplete(
          db,
          now: DateTime(2026, 12, 27),
        );
        expect(wroteActive, isTrue);
        expect(db.getDirtyDays(), contains('2026-12-27'));
      },
    );

    test('buildDailyBucketMap omits workouts when null', () {
      final map = FirestoreUserRepository.buildDailyBucketMap(
        dateStr: '2026-12-27',
        foodLogs: const [],
        dayComplete: true,
        dayNote: null,
        steps: 5000,
        stepSource: 'health_connect',
        fastingSessions: const [],
      );
      expect(map.containsKey('workouts'), isFalse);
    });
  });

  group('BackupCodec & Hydrator Resilience (#2, #3)', () {
    test(
      'day_note:* is disallowed in allowlist and migrated to dayNotes on decode',
      () {
        expect(
          BackupExportRepository.isRestorableSettingKey('day_note:2026-12-27'),
          isFalse,
        );

        final decoded = BackupCodec.decodeAndValidate('''
        {
          "app": "Sique",
          "schemaVersion": 8,
          "appSettings": {
            "day_note:2026-12-20": "Legacy note",
            "unit_system": "metric",
            "oversized": "${'x' * 20000}"
          }
        }
      ''');
        expect(decoded.appSettings.containsKey('day_note:2026-12-20'), isFalse);
        expect(decoded.appSettings.containsKey('oversized'), isFalse);
        expect(decoded.appSettings['unit_system'], 'metric');
        expect(decoded.dayNotes['2026-12-20'], 'Legacy note');
      },
    );

    test(
      'NaN-safe clamping and per-record error isolation during hydration',
      () {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        db.setUserId('u_hyd');

        final repeat = BackupCodec.repeatItemFromMap({
          'id': 'r1',
          'food_id': 1,
          'food_name': 'Oats',
          'serving_quantity': double.nan,
          'gram_weight': double.infinity,
          'calories': double.nan,
          'protein': double.nan,
          'carbs': double.nan,
          'fat': double.nan,
        });
        expect(repeat.servingQuantity.isFinite, isTrue);
        expect(repeat.calories, 0.0);

        // One malformed weight_log doc must not roll back the valid doc.
        FirestoreUserHydrator.applyCloudSnapshotToDatabase(
          db,
          const CloudUserSnapshot(
            weightLogs: [
              {'date': '2026-12-26', 'weightKg': 72.5},
              {'date': '2026-12-27', 'weightKg': 'bad_value'},
            ],
          ),
          userId: 'u_hyd',
        );
        expect(db.getAllWeightLogs(), hasLength(1));
        expect(db.getAllWeightLogs().first.weightKg, 72.5);
      },
    );
  });

  group('Security & Usability Dialogs (#1, #6, #16, #18)', () {
    testWidgets(
      'DeleteAccountDialog requires typing DELETE and mentions cloud',
      (tester) async {
        final user = UserAccount(
          id: 'u1',
          googleUserId: 'g1',
          displayName: 'Alex',
          email: 'alex@example.com',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(body: DeleteAccountDialog(user: user)),
            ),
          ),
        );

        expect(find.textContaining('cloud backup'), findsOneWidget);
        final btnBefore = tester.widget<ElevatedButton>(
          find.byKey(const Key('delete_account_confirm_btn')),
        );
        expect(btnBefore.onPressed, isNull);

        await tester.enterText(
          find.byKey(const Key('delete_account_confirm_input')),
          'DELETE',
        );
        await tester.pump();
        final btnAfter = tester.widget<ElevatedButton>(
          find.byKey(const Key('delete_account_confirm_btn')),
        );
        expect(btnAfter.onPressed, isNotNull);
      },
    );

    testWidgets(
      'showBackupPassphraseDialog has toggle and rejects edge spaces',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showBackupPassphraseDialog(
                    context,
                    title: 'Encrypt',
                    hint: 'Passphrase',
                    confirmPassword: true,
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.textContaining('cannot be recovered'), findsOneWidget);
        expect(find.byTooltip('Show passphrase'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('backup_passphrase_input')),
          ' secret123',
        );
        await tester.enterText(
          find.byKey(const Key('backup_passphrase_confirm_input')),
          ' secret123',
        );
        await tester.tap(find.text('Continue'));
        await tester.pump();
        expect(
          find.text('Remove spaces at the start or end of your passphrase.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'StagingPlateSheet shows visible remove button and removes item on tap',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        const food = FoodItem(
          id: 42,
          uuid: 'food_stage_42',
          name: 'Paneer Bhurji',
          category: 'Dairy',
          region: 'North India',
          caloriesPer100g: 220,
          proteinPer100g: 16,
          carbsPer100g: 4,
          fatPer100g: 16,
          fiberPer100g: 0,
          iconSvg: 'i1.svg',
          source: 'IFCT',
          aliases: 'paneer',
        );
        const unit = PortionUnit(
          id: 1,
          foodId: 42,
          unitName: 'Grams',
          gramsPerUnit: 1,
          isDefault: true,
        );
        final container = ProviderContainer(
          overrides: [databaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);
        container
            .read(plateStagingProvider.notifier)
            .addItem(food, unit: unit, quantity: 100);
        final itemId = container.read(plateStagingProvider).single.id;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: StagingPlateSheet(
                  mealType: MealType.lunch,
                  loggedAt: DateTime(2026, 12, 27, 13, 0),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final removeBtn = find.byKey(Key('staged_item_remove_$itemId'));
        expect(removeBtn, findsOneWidget);
        await tester.tap(removeBtn);
        await tester.pumpAndSettle();
        expect(container.read(plateStagingProvider), isEmpty);
      },
    );

    testWidgets(
      'WeightLogModal displays friendly date and confirms before deleting',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        db.setUserId('u_wt');
        db.weightDao.insertWeightLog('2026-12-27', 74.0, null, userId: 'u_wt');

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              clockProvider.overrideWithValue(() => DateTime(2026, 12, 27, 9)),
              selectedDateProvider.overrideWith(
                () => SelectedDateNotifier('2026-12-27'),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const Scaffold(body: WeightLogModal()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Today · Dec 27'), findsOneWidget);
        expect(find.text('2026-12-27'), findsNothing);

        await tester.ensureVisible(
          find.byKey(const Key('weight_log_delete_text_btn')),
        );
        await tester.tap(find.byKey(const Key('weight_log_delete_text_btn')));
        await tester.pumpAndSettle();

        expect(find.text('Delete weigh-in?'), findsOneWidget);
        expect(
          find.byKey(const Key('weight_log_delete_confirm_btn')),
          findsOneWidget,
        );
        expect(db.getAllWeightLogs(), hasLength(1));

        await tester.tap(
          find.byKey(const Key('weight_log_delete_confirm_btn')),
        );
        await tester.pumpAndSettle();
        expect(db.getAllWeightLogs(), isEmpty);
      },
    );
  });
}
