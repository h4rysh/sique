import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/utils/backup_crypto.dart';
import 'package:sique/domain/models/workout_session.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  group('Wave 4 — BackupCrypto bounded prefix check', () {
    test('rejects short strings and non-envelope JSON without full decode', () {
      expect(BackupCrypto.isEncryptedEnvelope(''), isFalse);
      expect(BackupCrypto.isEncryptedEnvelope('{}'), isFalse);
      expect(
        BackupCrypto.isEncryptedEnvelope(
          '{"hello":"world","pad":"${'x' * 600}"}',
        ),
        isFalse,
      );
    });

    test(
      'accepts valid encrypted envelope header and handles leading whitespace',
      () async {
        final enc = await BackupCrypto.encryptBackup(
          plaintextJson: '{"test":true}',
          password: 'StrongPassword123',
          iterations: 200000,
        );
        expect(BackupCrypto.isEncryptedEnvelope('   \n  $enc'), isTrue);
        expect(BackupCrypto.isEncryptedEnvelope('${' ' * 600}$enc'), isTrue);
        expect(
          BackupCrypto.isEncryptedEnvelope(
            '{"format":"sique_encrypted_backup", invalid json payload padding ${'x' * 64}',
          ),
          isFalse,
        );
      },
    );
  });

  group('Wave 4 — Type-safe deleteWorkoutSession', () {
    test('deletes workout session by typed String id', () {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      final start = DateTime(2026, 12, 27, 8, 0);
      db.insertWorkoutSessions([
        WorkoutSession(
          id: 'w-typed-1',
          source: 'manual',
          title: 'Morning Lift',
          startTime: start,
          endTime: start.add(const Duration(minutes: 45)),
          durationMinutes: 45,
          caloriesBurned: 280,
          createdAt: start,
        ),
      ]);
      expect(db.getAllWorkoutSessions().length, equals(1));

      db.deleteWorkoutSession('w-typed-1');
      expect(db.getAllWorkoutSessions(), isEmpty);
    });
  });

  group('Wave 4 — Master catalog UPDATE ... FROM sync inside Isolate.run', () {
    test(
      'updates bundled foods, preserves custom foods (id < 0), and runs in Isolate.run',
      () async {
        final tmpDir = await Directory.systemTemp.createTemp('sique_w4_cat_');
        addTearDown(() async {
          if (await tmpDir.exists()) {
            await tmpDir.delete(recursive: true);
          }
        });

        final userDbPath = p.join(tmpDir.path, 'user.db');
        final masterDbPath = p.join(tmpDir.path, 'master.db');

        void createCatalogSchema(Database db) {
          db.execute('''
            CREATE TABLE IF NOT EXISTS foods (
              id INTEGER PRIMARY KEY, uuid TEXT NOT NULL, name TEXT NOT NULL, category TEXT NOT NULL,
              region TEXT NOT NULL, calories REAL NOT NULL, protein REAL NOT NULL, carbs REAL NOT NULL,
              fat REAL NOT NULL, fiber REAL NOT NULL, icon_svg TEXT NOT NULL, source TEXT NOT NULL, aliases TEXT,
              is_verified INTEGER NOT NULL DEFAULT 1,
              diet_tags TEXT, allergen_tags TEXT, tags_verified INTEGER NOT NULL DEFAULT 0, is_single_ingredient INTEGER NOT NULL DEFAULT 0,
              created_by_user_id TEXT
            );
            CREATE TABLE IF NOT EXISTS portion_units (
              id INTEGER PRIMARY KEY AUTOINCREMENT, food_id INTEGER NOT NULL, unit_name TEXT NOT NULL,
              gram_weight REAL NOT NULL, is_default INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE IF NOT EXISTS nutrient_definitions (
              id INTEGER PRIMARY KEY, slug TEXT NOT NULL, display_name TEXT NOT NULL, category TEXT NOT NULL,
              unit TEXT NOT NULL, default_rda_male REAL, default_rda_female REAL, upper_tolerable_limit REAL
            );
            CREATE TABLE IF NOT EXISTS food_nutrients (
              food_id INTEGER NOT NULL, nutrient_id INTEGER NOT NULL, amount_per_100g REAL NOT NULL,
              PRIMARY KEY (food_id, nutrient_id)
            );
            CREATE TABLE IF NOT EXISTS barcode_cache (
              barcode TEXT PRIMARY KEY, food_name TEXT NOT NULL, brand_name TEXT,
              serving_size_g REAL NOT NULL, calories REAL NOT NULL, protein REAL NOT NULL,
              carbs REAL NOT NULL, fat REAL NOT NULL, fiber REAL NOT NULL,
              micros_json TEXT, cached_at TEXT NOT NULL
            );
          ''');
        }

        final userDb = sqlite3.open(userDbPath);
        createCatalogSchema(userDb);
        userDb.execute('''
          INSERT INTO foods (id, uuid, name, category, region, calories, protein, carbs, fat, fiber, icon_svg, source, aliases, is_verified, tags_verified, is_single_ingredient, created_by_user_id)
          VALUES
            (1, 'u-1', 'Old Oats', 'Grains', 'Global', 350, 12, 60, 6, 8, 'i.svg', 'BUNDLE', 'oats', 1, 0, 1, NULL),
            (3, 'u-3', 'User Owned Positive', 'Custom', 'Custom', 111, 1, 2, 3, 0, 'i.svg', 'CUSTOM', 'mine', 0, 0, 0, 'user-1'),
            (-5, 'cust-5', 'My Custom Shake', 'Custom', 'Custom', 220, 30, 10, 5, 2, 'i.svg', 'CUSTOM', 'shake', 0, 0, 0, 'user-1');
        ''');
        userDb.close();

        final masterDb = sqlite3.open(masterDbPath);
        createCatalogSchema(masterDb);
        masterDb.execute('''
          INSERT INTO foods (id, uuid, name, category, region, calories, protein, carbs, fat, fiber, icon_svg, source, aliases, is_verified, tags_verified, is_single_ingredient)
          VALUES
            (1, 'u-1', 'Updated Rolled Oats', 'Grains', 'Global', 389, 16.9, 66.3, 6.9, 10.6, 'oats.svg', 'BUNDLE', 'rolled oats', 1, 1, 1),
            (2, 'u-2', 'Quinoa Dry', 'Grains', 'Global', 368, 14.1, 64.2, 6.1, 7.0, 'q.svg', 'BUNDLE', 'quinoa', 1, 1, 1),
            (3, 'u-3', 'Should Not Overwrite', 'Grains', 'Global', 999, 99, 99, 99, 99, 'x.svg', 'BUNDLE', 'bad', 1, 1, 1);
        ''');
        masterDb.close();

        final synced = await Isolate.run(
          () => runCatalogSyncWorkerForTesting(userDbPath, masterDbPath),
        );
        expect(synced, isTrue);

        final verifyDb = sqlite3.open(userDbPath);
        try {
          final updated = verifyDb.select(
            'SELECT name, calories, tags_verified FROM foods WHERE id = 1;',
          );
          expect(updated.single['name'], equals('Updated Rolled Oats'));
          expect(updated.single['calories'], equals(389.0));
          expect(updated.single['tags_verified'], equals(1));

          final inserted = verifyDb.select(
            'SELECT name FROM foods WHERE id = 2;',
          );
          expect(inserted.single['name'], equals('Quinoa Dry'));

          final userOwnedPos = verifyDb.select(
            'SELECT name, calories FROM foods WHERE id = 3;',
          );
          expect(userOwnedPos.single['name'], equals('User Owned Positive'));
          expect(userOwnedPos.single['calories'], equals(111.0));

          final custom = verifyDb.select(
            'SELECT name, calories FROM foods WHERE id = -5;',
          );
          expect(custom.single['name'], equals('My Custom Shake'));
          expect(custom.single['calories'], equals(220.0));

          final ftsMatch = verifyDb.select(
            "SELECT rowid FROM foods_fts WHERE foods_fts MATCH 'quinoa';",
          );
          expect(ftsMatch, hasLength(1));
          expect(ftsMatch.single['rowid'], equals(2));

          final portionIdx = verifyDb.select(
            "SELECT name FROM sqlite_master WHERE type = 'index' AND name = 'idx_portion_units_food_id';",
          );
          expect(portionIdx, hasLength(1));
        } finally {
          verifyDb.close();
        }

        // Verify sidecar cleanup helper removes base + -wal/-shm/-journal files.
        final tempBase = p.join(tmpDir.path, 'sique_master_sync.tmp.db');
        for (final suffix in const ['', '-wal', '-shm', '-journal']) {
          File('$tempBase$suffix').writeAsStringSync('tmp');
        }
        await deleteTempDbWithSidecarsForTesting(tempBase);
        for (final suffix in const ['', '-wal', '-shm', '-journal']) {
          expect(File('$tempBase$suffix').existsSync(), isFalse);
        }
      },
    );
  });
}
