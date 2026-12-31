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
      // and verified tags ONLY onto matching bundled catalog rows (id + uuid)
      // so user custom foods remain untouched.
      db.execute('''
          UPDATE foods
          SET
            name = COALESCE(
              (SELECT m.name FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
              name
            ),
            category = COALESCE(
              (SELECT m.category FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
              category
            ),
            region = COALESCE(
              (SELECT m.region FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
              region
            ),
            icon_svg = COALESCE(
              (SELECT m.icon_svg FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
              icon_svg
            ),
            aliases = COALESCE(
              (SELECT m.aliases FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
              aliases
            ),
            calories = COALESCE(
              (SELECT m.calories FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
              calories
            ),
            protein = COALESCE(
              (SELECT m.protein FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
              protein
            ),
            carbs = COALESCE(
              (SELECT m.carbs FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
              carbs
            ),
            fat = COALESCE(
              (SELECT m.fat FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
              fat
            ),
            fiber = COALESCE(
              (SELECT m.fiber FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
              fiber
            ),
            is_verified = COALESCE(
              (SELECT m.is_verified FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
              is_verified
            ),
            diet_tags = (SELECT m.diet_tags FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
            allergen_tags = (SELECT m.allergen_tags FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
            tags_verified = COALESCE(
              (SELECT m.tags_verified FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
              tags_verified
            ),
            is_single_ingredient = COALESCE(
              (SELECT m.is_single_ingredient FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid),
              is_single_ingredient
            )
          WHERE foods.id > 0 AND foods.created_by_user_id IS NULL AND EXISTS (
            SELECT 1 FROM master_cat.foods m WHERE m.id = foods.id AND m.uuid = foods.uuid
          );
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

/// Incrementally merges newly bundled foods, portion units, sparse
/// micronutrients, and retail barcodes from `assets/database/foods_master.db`
/// when `bundled_catalog_version < AppDatabase.currentCatalogVersion`.
Future<void> _syncBundledMasterCatalogIfStale(
  Database db,
  String parentDirPath,
) async {
  File? tempAssetFile;
  try {
    if (_readBundledCatalogVersion(db) >= AppDatabase.currentCatalogVersion) {
      return;
    }

    final tempPath = p.join(parentDirPath, 'sique_master_sync.tmp.db');
    tempAssetFile = File(tempPath);
    final data = await rootBundle.load('assets/database/foods_master.db');
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    await tempAssetFile.writeAsBytes(bytes, flush: true);

    _syncBundledMasterCatalogFromFileImpl(db, tempPath);
  } catch (e, st) {
    developer.log(
      'Master catalog upgrade sync skipped/failed',
      name: 'AppDatabase',
      error: e,
      stackTrace: st,
    );
  } finally {
    if (tempAssetFile != null && await tempAssetFile.exists()) {
      try {
        await tempAssetFile.delete();
      } catch (delErr, delSt) {
        developer.log(
          'Temp catalog cleanup failed',
          name: 'AppDatabase',
          error: delErr,
          stackTrace: delSt,
        );
      }
    }
  }
}
