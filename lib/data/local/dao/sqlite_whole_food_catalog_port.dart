import 'dart:developer' as developer;

import 'package:sique/domain/algorithms/whole_food_hint_classifier.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/domain/ports/whole_food_catalog_port.dart';
import 'package:sqlite3/common.dart';

/// SQLite implementation of [WholeFoodCatalogPort].
class SqliteWholeFoodCatalogPort implements WholeFoodCatalogPort {
  SqliteWholeFoodCatalogPort(this._db, {this.defaultUserId = 'default_user'});

  final CommonDatabase _db;
  final String defaultUserId;

  @override
  Map<int, List<PortionUnitOption>> loadPortionUnitsByFood() {
    final unitStmt = _db.prepare('''
      SELECT food_id, unit_name, gram_weight, is_default
      FROM portion_units
      WHERE gram_weight >= 10.0
      ORDER BY food_id ASC, is_default DESC, gram_weight DESC;
    ''');
    try {
      final unitsByFood = <int, List<PortionUnitOption>>{};
      for (final u in unitStmt.select()) {
        final fid = (u['food_id'] as num).toInt();
        unitsByFood.putIfAbsent(fid, () => []).add((
          name: (u['unit_name'] as String?) ?? 'serving',
          grams: (u['gram_weight'] as num).toDouble(),
          isDef: (u['is_default'] as num?)?.toInt() == 1,
        ));
      }
      return unitsByFood;
    } finally {
      unitStmt.close();
    }
  }

  @override
  List<Map<String, Object?>> queryNutrientRichFoods({
    required int nutrientId,
    int? secondaryNutrientId,
    bool isAdditivePair = false,
  }) {
    final String sql;
    final List<Object?> args;
    if (isAdditivePair && secondaryNutrientId != null) {
      sql = '''
        SELECT f.id AS id, f.name AS name, f.category AS category, f.source AS source,
               f.calories AS calories, f.protein AS protein,
               f.diet_tags AS diet_tags, f.allergen_tags AS allergen_tags,
               f.tags_verified AS tags_verified,
               f.is_single_ingredient AS is_single_ingredient,
               SUM(fn.amount_per_100g) AS amount_per_100g
        FROM foods f
        INNER JOIN food_nutrients fn ON fn.food_id = f.id
        WHERE f.is_single_ingredient = 1
          AND f.tags_verified = 1
          AND f.source IN ('ICMR-NIN IFCT 2017', 'ICMR_NIN_USDA')
          AND fn.nutrient_id IN (?, ?)
          AND fn.amount_per_100g > 0
        GROUP BY f.id;
      ''';
      args = [nutrientId, secondaryNutrientId];
    } else if (secondaryNutrientId != null) {
      sql = '''
        SELECT f.id AS id, f.name AS name, f.category AS category, f.source AS source,
               f.calories AS calories, f.protein AS protein,
               f.diet_tags AS diet_tags, f.allergen_tags AS allergen_tags,
               f.tags_verified AS tags_verified,
               f.is_single_ingredient AS is_single_ingredient,
               fn.amount_per_100g AS amount_per_100g
        FROM foods f
        INNER JOIN food_nutrients fn ON fn.food_id = f.id
        WHERE f.is_single_ingredient = 1
          AND f.tags_verified = 1
          AND f.source IN ('ICMR-NIN IFCT 2017', 'ICMR_NIN_USDA')
          AND fn.nutrient_id = ?
          AND fn.amount_per_100g > 0
          AND EXISTS (
            SELECT 1 FROM food_nutrients fn2
            WHERE fn2.food_id = f.id
              AND fn2.nutrient_id = ?
              AND fn2.amount_per_100g > 0
          );
      ''';
      args = [nutrientId, secondaryNutrientId];
    } else {
      sql = '''
        SELECT f.id AS id, f.name AS name, f.category AS category, f.source AS source,
               f.calories AS calories, f.protein AS protein,
               f.diet_tags AS diet_tags, f.allergen_tags AS allergen_tags,
               f.tags_verified AS tags_verified,
               f.is_single_ingredient AS is_single_ingredient,
               fn.amount_per_100g AS amount_per_100g
        FROM foods f
        INNER JOIN food_nutrients fn ON fn.food_id = f.id
        WHERE f.is_single_ingredient = 1
          AND f.tags_verified = 1
          AND f.source IN ('ICMR-NIN IFCT 2017', 'ICMR_NIN_USDA')
          AND fn.nutrient_id = ?
          AND fn.amount_per_100g > 0;
      ''';
      args = [nutrientId];
    }

    final stmt = _db.prepare(sql);
    try {
      return stmt
          .select(args)
          .map((r) => Map<String, Object?>.of(r))
          .toList(growable: false);
    } finally {
      stmt.close();
    }
  }

  @override
  List<Map<String, Object?>> queryProteinRichFoods() {
    final stmt = _db.prepare('''
      SELECT id, name, category, source, calories, protein,
             diet_tags, allergen_tags, tags_verified, is_single_ingredient
      FROM foods
      WHERE is_single_ingredient = 1
        AND tags_verified = 1
        AND source IN ('ICMR-NIN IFCT 2017', 'ICMR_NIN_USDA')
        AND protein >= 10.0;
    ''');
    try {
      return stmt
          .select()
          .map((r) => Map<String, Object?>.of(r))
          .toList(growable: false);
    } finally {
      stmt.close();
    }
  }

  @override
  List<Map<String, Object?>> queryFoodsByIds(List<int> ids) {
    if (ids.isEmpty) return const [];
    final placeholders = List.filled(ids.length, '?').join(',');
    final stmt = _db.prepare('''
      SELECT id, name, category, source, calories,
             diet_tags, allergen_tags, tags_verified, is_single_ingredient
      FROM foods
      WHERE id IN ($placeholders);
    ''');
    try {
      return stmt
          .select(ids)
          .map((r) => Map<String, Object?>.of(r))
          .toList(growable: false);
    } finally {
      stmt.close();
    }
  }

  @override
  List<Map<String, Object?>> queryFixingFoodCandidates(
    ChallengeType type, {
    int? nutrientId,
  }) {
    final String sql;
    final List<Object?> args;
    switch (type) {
      case ChallengeType.proteinAnchor:
      case ChallengeType.proteinVolume:
        sql = '''
          SELECT id, name, category, source, calories,
                 diet_tags, allergen_tags, tags_verified, is_single_ingredient,
                 printf('%.0fg P / 100g', protein) AS badge
          FROM foods
          WHERE protein >= 12 AND is_single_ingredient = 1 AND tags_verified = 1
          ORDER BY protein DESC;
        ''';
        args = const [];
        break;
      case ChallengeType.fiberBuilder:
        sql = '''
          SELECT id, name, category, source, calories,
                 diet_tags, allergen_tags, tags_verified, is_single_ingredient,
                 printf('%.1fg Fiber', fiber) AS badge
          FROM foods
          WHERE fiber >= 4 AND is_single_ingredient = 1 AND tags_verified = 1
          ORDER BY fiber DESC;
        ''';
        args = const [];
        break;
      case ChallengeType.micronutrientFix:
        final nid = nutrientId ?? 1;
        sql = '''
          SELECT f.id AS id, f.name AS name, f.category AS category, f.source AS source,
                 f.calories AS calories, f.diet_tags AS diet_tags,
                 f.allergen_tags AS allergen_tags, f.tags_verified AS tags_verified,
                 f.is_single_ingredient AS is_single_ingredient,
                 printf('%.1f %s/100g', fn.amount_per_100g, nd.unit) AS badge
          FROM food_nutrients fn
          INNER JOIN foods f ON f.id = fn.food_id
          INNER JOIN nutrient_definitions nd ON nd.id = fn.nutrient_id
          WHERE fn.nutrient_id = ? AND f.is_single_ingredient = 1 AND f.tags_verified = 1
          ORDER BY fn.amount_per_100g DESC;
        ''';
        args = [nid];
        break;
      case ChallengeType.produceBooster:
        sql = '''
          SELECT id, name, category, source, calories,
                 diet_tags, allergen_tags, tags_verified, is_single_ingredient,
                 'Whole Produce' AS badge
          FROM foods
          WHERE is_single_ingredient = 1 AND tags_verified = 1
            AND category IN ('Fruits & Produce', 'Vegetables')
          ORDER BY fiber DESC;
        ''';
        args = const [];
        break;
      default:
        return const [];
    }

    final stmt = _db.prepare(sql);
    try {
      return stmt
          .select(args)
          .map((r) => Map<String, Object?>.of(r))
          .toList(growable: false);
    } finally {
      stmt.close();
    }
  }

  @override
  ({String? dietType, List<String>? rawAllergies, double? customCalories})?
  loadProfileDietContext(String userId) {
    try {
      final effectiveUid = userId.isNotEmpty ? userId : defaultUserId;
      final rows = _db.select(
        '''
        SELECT diet_type, allergies, custom_calories
        FROM user_profile
        WHERE user_id = ? OR (id = ? AND user_id = 'default_user')
        ORDER BY CASE WHEN user_id = ? THEN 0 ELSE 1 END
        LIMIT 1;
      ''',
        [effectiveUid, effectiveUid, effectiveUid],
      );
      if (rows.isEmpty) return null;
      final row = rows.first;
      return (
        dietType: row['diet_type'] as String?,
        rawAllergies: UserProfile.parseAllergies(row['allergies']).toList(),
        customCalories: (row['custom_calories'] as num?)?.toDouble(),
      );
    } on SqliteException catch (e, st) {
      developer.log(
        'Minimal test DB without user_profile in loadProfileDietContext',
        name: 'SqliteWholeFoodCatalogPort',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }
}
