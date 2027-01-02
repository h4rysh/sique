part of 'app_database.dart';

int _readBundledCatalogVersion(Database db) {
  final rows = db.select(
    'SELECT value FROM app_settings WHERE key = ? LIMIT 1;',
    [AppDatabase.bundledCatalogVersionKey],
  );
  if (rows.isNotEmpty) {
    final parsed = int.tryParse((rows.first['value'] as String?) ?? '');
    if (parsed != null) return parsed;
  }

  // Legacy v8 databases pre-dating explicit bundled_catalog_version.
  final foodCount =
      (db.select('SELECT COUNT(*) AS cnt FROM foods;').first['cnt'] as num)
          .toInt();
  final nutrientFactCount =
      (db.select('SELECT COUNT(*) AS cnt FROM food_nutrients;').first['cnt']
              as num)
          .toInt();
  final barcodeCount =
      (db.select('SELECT COUNT(*) AS cnt FROM barcode_cache;').first['cnt']
              as num)
          .toInt();
  final verifiedTagCount =
      (db
                  .select(
                    'SELECT COUNT(*) AS cnt FROM foods WHERE tags_verified = 1;',
                  )
                  .first['cnt']
              as num)
          .toInt();
  if (foodCount >= 2400 &&
      nutrientFactCount > 0 &&
      barcodeCount >= 20 &&
      verifiedTagCount > 0) {
    return 1;
  }
  return 0;
}

void _writeBundledCatalogVersion(Database db, int version) {
  final stmt = db.prepare('''
      INSERT INTO app_settings (key, value)
      VALUES (?, ?)
      ON CONFLICT(key) DO UPDATE SET value = excluded.value;
    ''');
  try {
    stmt.execute([AppDatabase.bundledCatalogVersionKey, version.toString()]);
  } finally {
    stmt.close();
  }
}

/// Synchronizes [db] against a master catalog SQLite file at [masterDbPath]
/// when `bundled_catalog_version < AppDatabase.currentCatalogVersion`.
///
/// Returns `true` if a catalog upgrade sync was executed, `false` if already
/// up to date.
bool _syncBundledMasterCatalogFromFileImpl(Database db, String masterDbPath) {
  final storedVersion = _readBundledCatalogVersion(db);
  if (storedVersion >= AppDatabase.currentCatalogVersion) {
    return false;
  }

  var attached = false;
  try {
    final escaped = masterDbPath.replaceAll("'", "''");
    db.execute("ATTACH DATABASE '$escaped' AS master_cat;");
    attached = true;

    db.execute('BEGIN TRANSACTION;');
    try {
      db.execute('''
          INSERT OR IGNORE INTO foods (
            id, uuid, name, category, region, calories, protein, carbs,
            fat, fiber, icon_svg, source, aliases, is_verified,
            diet_tags, allergen_tags, tags_verified, is_single_ingredient
          )
          SELECT
            id, uuid, name, category, region, calories, protein, carbs,
            fat, fiber, icon_svg, source, aliases, is_verified,
            diet_tags, allergen_tags, tags_verified, is_single_ingredient
          FROM master_cat.foods
          WHERE id > 0;
        ''');
      // Back-propagate catalog metadata, region, icons, aliases, visibility,
      // and verified tags in a single UPDATE ... FROM join ONLY onto matching
      // bundled catalog rows (id + uuid) so user custom foods remain untouched.
      db.execute('''
          UPDATE foods
          SET
            name = COALESCE(m.name, foods.name),
            category = COALESCE(m.category, foods.category),
            region = COALESCE(m.region, foods.region),
            icon_svg = COALESCE(m.icon_svg, foods.icon_svg),
            aliases = COALESCE(m.aliases, foods.aliases),
            calories = COALESCE(m.calories, foods.calories),
            protein = COALESCE(m.protein, foods.protein),
            carbs = COALESCE(m.carbs, foods.carbs),
            fat = COALESCE(m.fat, foods.fat),
            fiber = COALESCE(m.fiber, foods.fiber),
            is_verified = COALESCE(m.is_verified, foods.is_verified),
            diet_tags = m.diet_tags,
            allergen_tags = m.allergen_tags,
            tags_verified = COALESCE(m.tags_verified, foods.tags_verified),
            is_single_ingredient = COALESCE(m.is_single_ingredient, foods.is_single_ingredient)
          FROM master_cat.foods AS m
          WHERE foods.id = m.id
            AND foods.uuid = m.uuid
            AND foods.id > 0
            AND foods.created_by_user_id IS NULL;
        ''');
      db.execute('DELETE FROM portion_units WHERE food_id > 0;');
      db.execute('''
          INSERT INTO portion_units (
            food_id, unit_name, gram_weight, is_default
          )
          SELECT food_id, unit_name, gram_weight, is_default
          FROM master_cat.portion_units
          WHERE food_id > 0;
        ''');
      db.execute('''
          INSERT INTO nutrient_definitions (
            id, slug, display_name, category, unit,
            default_rda_male, default_rda_female, upper_tolerable_limit
          )
          SELECT
            id, slug, display_name, category, unit,
            default_rda_male, default_rda_female, upper_tolerable_limit
          FROM master_cat.nutrient_definitions
          WHERE true
          ON CONFLICT(id) DO UPDATE SET
            slug = excluded.slug,
            display_name = excluded.display_name,
            category = excluded.category,
            unit = excluded.unit,
            default_rda_male = excluded.default_rda_male,
            default_rda_female = excluded.default_rda_female,
            upper_tolerable_limit = excluded.upper_tolerable_limit;
        ''');
      db.execute('DELETE FROM food_nutrients WHERE food_id > 0;');
      db.execute('''
          INSERT INTO food_nutrients (
            food_id, nutrient_id, amount_per_100g
          )
          SELECT food_id, nutrient_id, amount_per_100g
          FROM master_cat.food_nutrients
          WHERE food_id > 0;
        ''');
      db.execute('''
          INSERT INTO barcode_cache (
            barcode, food_name, brand_name, serving_size_g, calories,
            protein, carbs, fat, fiber, micros_json, cached_at
          )
          SELECT
            barcode, food_name, brand_name, serving_size_g, calories,
            protein, carbs, fat, fiber, micros_json, cached_at
          FROM master_cat.barcode_cache
          WHERE true
          ON CONFLICT(barcode) DO UPDATE SET
            food_name = excluded.food_name,
            brand_name = excluded.brand_name,
            serving_size_g = excluded.serving_size_g,
            calories = excluded.calories,
            protein = excluded.protein,
            carbs = excluded.carbs,
            fat = excluded.fat,
            fiber = excluded.fiber,
            micros_json = excluded.micros_json,
            cached_at = excluded.cached_at
          WHERE excluded.cached_at >= barcode_cache.cached_at;
        ''');
      db.execute("INSERT INTO foods_fts(foods_fts) VALUES('rebuild');");
      _writeBundledCatalogVersion(db, AppDatabase.currentCatalogVersion);
      db.execute('COMMIT;');
      return true;
    } catch (_) {
      try {
        db.execute('ROLLBACK;');
      } catch (rbErr, rbSt) {
        developer.log(
          'ROLLBACK failed in syncBundledMasterCatalogFromFile',
          name: 'AppDatabase',
          error: rbErr,
          stackTrace: rbSt,
        );
      }
      rethrow;
    }
  } finally {
    if (attached) {
      try {
        db.execute('DETACH DATABASE master_cat;');
      } catch (detachErr, detachSt) {
        developer.log(
          'DETACH master_cat failed in syncBundledMasterCatalogFromFile',
          name: 'AppDatabase',
          error: detachErr,
          stackTrace: detachSt,
        );
      }
    }
  }
}

bool _needsBundledCatalogSync(String dbPath) {
  Database? probe;
  try {
    probe = sqlite3.open(dbPath);
    probe.execute('PRAGMA busy_timeout = 5000;');
    return _readBundledCatalogVersion(probe) <
        AppDatabase.currentCatalogVersion;
  } on SqliteException catch (e) {
    final msg = e.message.toLowerCase();
    if (msg.contains('no such table') || msg.contains('no such column')) {
      return true;
    }
    return false;
  } finally {
    probe?.close();
  }
}

bool _runCatalogSyncWorker(String dbPath, String masterDbPath) {
  Database? workerDb;
  try {
    workerDb = sqlite3.open(dbPath);
    workerDb.execute('PRAGMA busy_timeout = 5000;');
    final migrated = DatabaseMigrations.initializeAndMigrate(workerDb);
    initializeFtsAndTriggers(workerDb);
    if (migrated) {
      initializeIndexes(workerDb);
      ensureMultiTenancySupport(workerDb);
    }
    return _syncBundledMasterCatalogFromFileImpl(workerDb, masterDbPath);
  } finally {
    workerDb?.close();
  }
}

bool runCatalogSyncWorkerForTesting(String dbPath, String masterDbPath) =>
    _runCatalogSyncWorker(dbPath, masterDbPath);

Future<void> deleteTempDbWithSidecarsForTesting(String basePath) =>
    _deleteTempDbWithSidecars(basePath);

Future<void> _deleteTempDbWithSidecars(String basePath) async {
  for (final suffix in const ['', '-wal', '-shm', '-journal']) {
    final f = File('$basePath$suffix');
    if (await f.exists()) {
      try {
        await f.delete();
      } catch (delErr, delSt) {
        developer.log(
          'Temp catalog cleanup failed for $basePath$suffix',
          name: 'AppDatabase',
          error: delErr,
          stackTrace: delSt,
        );
      }
    }
  }
}

/// Runs bundled master catalog upgrade sync inside a background [Isolate.run]
/// worker after writing asset bytes on the main isolate. Cleans up the temp
/// file and SQLite sidecars even if the worker throws.
Future<void> _syncBundledMasterCatalogInIsolate(
  String dbPath,
  String parentDirPath,
) async {
  final tempPath = p.join(
    parentDirPath,
    'sique_master_sync_${DateTime.now().microsecondsSinceEpoch}_$pid.tmp.db',
  );
  try {
    final data = await rootBundle.load('assets/database/foods_master.db');
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    await File(tempPath).writeAsBytes(bytes, flush: true);
    await Isolate.run(() => _runCatalogSyncWorker(dbPath, tempPath));
  } catch (e, st) {
    developer.log(
      'Master catalog upgrade sync skipped/failed',
      name: 'AppDatabase',
      error: e,
      stackTrace: st,
    );
  } finally {
    await _deleteTempDbWithSidecars(tempPath);
  }
}
