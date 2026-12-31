part of 'food_dao.dart';

extension FoodDaoAnalytics on FoodDao {
  /// Returns total count of indexed foods.
  int getFoodCount() {
    try {
      final stmt = _db.prepare('SELECT COUNT(*) as count FROM foods;');
      try {
        final result = stmt.select();
        return (result.first['count'] as num).toInt();
      } finally {
        stmt.close();
      }
    } on SqliteException catch (e, st) {
      developer.log(
        'Failed to get food count',
        name: 'FoodDao',
        error: e,
        stackTrace: st,
      );
      return 0;
    }
  }

  /// Returns total logged calories mapped by date string 'YYYY-MM-DD' scoped to user_id.
  Map<String, double> getDailyCalorieTotals({String? userId}) {
    final uid = userId ?? effectiveUserId;
    final stmt = _db.prepare('''
      SELECT date, SUM(calories) as total_cals
      FROM food_logs
      WHERE user_id = ? AND deleted_at IS NULL
      GROUP BY date;
    ''');
    try {
      final result = stmt.select([uid]);
      final map = <String, double>{};
      for (final row in result) {
        map[row['date'] as String] = (row['total_cals'] as num).toDouble();
      }
      return map;
    } finally {
      stmt.close();
    }
  }

  /// Returns daily logged calories, protein, distinct meal slot count, and entry count
  /// mapped by date string 'YYYY-MM-DD' strictly within `[startDate .. endDate]`
  /// scoped to user_id.
  Map<
    String,
    ({double calories, double protein, int mealSlotCount, int foodEntryCount})
  >
  getDailyFoodLogSummariesInRange(
    String startDate,
    String endDate, {
    String? userId,
  }) {
    final uid = userId ?? effectiveUserId;
    final stmt = _db.prepare('''
      SELECT date,
             SUM(calories) as total_cals,
             SUM(protein) as total_protein,
             COUNT(DISTINCT LOWER(meal_type)) as meal_slots,
             COUNT(*) as entry_count
      FROM food_logs
      WHERE user_id = ? AND deleted_at IS NULL AND date BETWEEN ? AND ?
      GROUP BY date;
    ''');
    try {
      final result = stmt.select([uid, startDate, endDate]);
      final map =
          <
            String,
            ({
              double calories,
              double protein,
              int mealSlotCount,
              int foodEntryCount,
            })
          >{};
      for (final row in result) {
        final date = row['date'] as String;
        map[date] = (
          calories: (row['total_cals'] as num?)?.toDouble() ?? 0.0,
          protein: (row['total_protein'] as num?)?.toDouble() ?? 0.0,
          mealSlotCount: (row['meal_slots'] as num?)?.toInt() ?? 0,
          foodEntryCount: (row['entry_count'] as num?)?.toInt() ?? 0,
        );
      }
      return map;
    } finally {
      stmt.close();
    }
  }

  /// Returns daily logged calories, protein, distinct meal slot count, and entry count
  /// mapped by date string 'YYYY-MM-DD' scoped to user_id.
  Map<
    String,
    ({double calories, double protein, int mealSlotCount, int foodEntryCount})
  >
  getDailyFoodLogSummaries({String? userId}) {
    final uid = userId ?? effectiveUserId;
    final stmt = _db.prepare('''
      SELECT date,
             SUM(calories) as total_cals,
             SUM(protein) as total_protein,
             COUNT(DISTINCT LOWER(meal_type)) as meal_slots,
             COUNT(*) as entry_count
      FROM food_logs
      WHERE user_id = ? AND deleted_at IS NULL
      GROUP BY date;
    ''');
    try {
      final result = stmt.select([uid]);
      final map =
          <
            String,
            ({
              double calories,
              double protein,
              int mealSlotCount,
              int foodEntryCount,
            })
          >{};
      for (final row in result) {
        map[row['date'] as String] = (
          calories: (row['total_cals'] as num?)?.toDouble() ?? 0.0,
          protein: (row['total_protein'] as num?)?.toDouble() ?? 0.0,
          mealSlotCount: (row['meal_slots'] as num?)?.toInt() ?? 0,
          foodEntryCount: (row['entry_count'] as num?)?.toInt() ?? 0,
        );
      }
      return map;
    } finally {
      stmt.close();
    }
  }

  FoodItem _mapFoodRow(Row row) =>
      FoodDaoMappers.mapFoodRow(row, loadPortionUnits: getPortionUnitsForFood);

  FoodItem _mapFoodRowShallow(Row row) =>
      FoodDaoMappers.mapFoodRow(row, loadPortionUnits: (_) => const []);

  /// Batch-loads `portion_units` for all [foods] in chunked `IN (...)` queries
  /// (eliminating per-row N+1 SQLite queries during search and browse).
  List<FoodItem> _attachPortionUnitsBatch(List<FoodItem> foods) {
    if (foods.isEmpty) return <FoodItem>[];
    const chunkSize = 200;
    final unitsByFoodId = <int, List<PortionUnit>>{};
    final ids = foods.map((f) => f.id).toSet().toList(growable: false);

    for (var i = 0; i < ids.length; i += chunkSize) {
      final end = (i + chunkSize < ids.length) ? i + chunkSize : ids.length;
      final chunk = ids.sublist(i, end);
      final placeholders = List.filled(chunk.length, '?').join(',');
      final stmt = _db.prepare(
        'SELECT * FROM portion_units WHERE food_id IN ($placeholders) ORDER BY is_default DESC, id ASC;',
      );
      try {
        for (final row in stmt.select(chunk)) {
          final fid = row['food_id'] as int;
          unitsByFoodId
              .putIfAbsent(fid, () => [])
              .add(
                PortionUnit(
                  id: row['id'] as int,
                  foodId: fid,
                  unitName: row['unit_name'] as String,
                  gramWeight: (row['gram_weight'] as num).toDouble(),
                  isDefault: (row['is_default'] as int) == 1,
                ),
              );
        }
      } finally {
        stmt.close();
      }
    }

    return foods
        .map(
          (f) => FoodItem(
            id: f.id,
            uuid: f.uuid,
            name: f.name,
            category: f.category,
            region: f.region,
            caloriesPer100g: f.caloriesPer100g,
            proteinPer100g: f.proteinPer100g,
            carbsPer100g: f.carbsPer100g,
            fatPer100g: f.fatPer100g,
            fiberPer100g: f.fiberPer100g,
            iconSvg: f.iconSvg,
            source: f.source,
            aliases: f.aliases,
            portionUnits: unitsByFoodId[f.id] ?? const [],
            isVerified: f.isVerified,
            dietTags: f.dietTags,
            allergenTags: f.allergenTags,
            tagsVerified: f.tagsVerified,
            isSingleIngredient: f.isSingleIngredient,
          ),
        )
        .toList(growable: false);
  }

  FoodLogEntry _mapFoodLogEntryRow(Row row) =>
      FoodDaoMappers.mapFoodLogEntryRow(row);

  /// Inserts [entries] atomically inside a single SQLite transaction
  /// when [manageTransaction] is true.
  List<int> insertFoodLogsBatch(
    List<FoodLogEntry> entries, {
    String? userId,
    bool manageTransaction = true,
  }) {
    if (entries.isEmpty) return const [];
    final insertedIds = <int>[];
    if (manageTransaction) _db.execute('BEGIN TRANSACTION;');
    try {
      for (final entry in entries) {
        insertedIds.add(insertFoodLog(entry, userId: userId));
      }
      if (manageTransaction) _db.execute('COMMIT;');
      return insertedIds;
    } catch (_) {
      if (manageTransaction) {
        try {
          _db.execute('ROLLBACK;');
        } catch (rbErr, rbSt) {
          developer.log(
            'ROLLBACK failed in insertFoodLogsBatch',
            name: 'FoodDao',
            error: rbErr,
            stackTrace: rbSt,
          );
        }
      }
      rethrow;
    }
  }

  /// Deletes food logs by [ids] atomically inside a single SQLite transaction
  /// when [manageTransaction] is true.
  void deleteFoodLogsBatch(
    List<int> ids, {
    String? userId,
    bool manageTransaction = true,
  }) {
    if (ids.isEmpty) return;
    if (manageTransaction) {
      _db.execute('BEGIN TRANSACTION;');
    }
    try {
      for (final id in ids) {
        deleteFoodLog(id, userId: userId);
      }
      if (manageTransaction) {
        _db.execute('COMMIT;');
      }
    } catch (_) {
      if (manageTransaction) {
        try {
          _db.execute('ROLLBACK;');
        } catch (rbErr, rbSt) {
          developer.log(
            'ROLLBACK failed in deleteFoodLogsBatch',
            name: 'FoodDao',
            error: rbErr,
            stackTrace: rbSt,
          );
        }
      }
      rethrow;
    }
  }

  /// Searches foods applying [filterKey] predicates in SQLite before `LIMIT`.
  List<FoodItem> searchFoodsFiltered(
    String query, {
    String filterKey = 'all',
    int limit = 60,
    String? userId,
  }) {
    final uid = userId ?? effectiveUserId;
    final safeLimit = limit.clamp(1, 200);
    final trimmed = query.trim();
    final freqMap = _loadUserFoodFrequencyMap(uid);
    if (trimmed.isEmpty) {
      final predicate = FoodSearchFilterSql.buildFilterPredicate(filterKey, '');
      return _loadEmptyBrowseCandidates(
        uid: uid,
        freqMap: freqMap,
        safeLimit: safeLimit,
        filterKey: filterKey,
        filterPredicate: predicate,
      );
    }

    final sanitized = FoodDao.sanitizeFts5Query(trimmed);
    if (sanitized.isNotEmpty) {
      final ftsPredicate = FoodSearchFilterSql.buildFilterPredicate(
        filterKey,
        'f',
      );
      try {
        final candidateLimit = safeLimit < 150 ? 150 : safeLimit;
        final ftsStmt = _db.prepare('''
          SELECT f.* FROM foods f
          INNER JOIN foods_fts ON f.id = foods_fts.rowid
          WHERE foods_fts MATCH ? AND f.is_verified >= 0
            AND (f.created_by_user_id IS NULL OR f.created_by_user_id = ?)
            AND ($ftsPredicate)
          ORDER BY bm25(foods_fts) ASC, f.is_verified DESC, f.id ASC
          LIMIT ?;
        ''');
        try {
          final rows = ftsStmt.select([sanitized, uid, candidateLimit]);
          if (rows.isNotEmpty) {
            final ranked = FoodSearchRanker.rank(
              rows.map(_mapFoodRowShallow).toList(),
              trimmed,
              frequencyMap: freqMap,
            );
            return _attachPortionUnitsBatch(ranked.take(safeLimit).toList());
          }
        } finally {
          ftsStmt.close();
        }
      } catch (e, st) {
        developer.log(
          'FTS5 filtered search fallback to LIKE',
          name: 'FoodDao',
          error: e,
          stackTrace: st,
        );
      }
    }

    final tokens = trimmed
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .take(4)
        .toList();
    if (tokens.isEmpty) return const [];

    final likeClauses = <String>[];
    final args = <Object?>[uid];
    for (final tok in tokens) {
      final pattern = '%${FoodSearchFilterSql.escapeLikeToken(tok)}%';
      likeClauses.add(
        "(LOWER(name) LIKE ? ESCAPE '\\' OR LOWER(aliases) LIKE ? ESCAPE '\\' OR LOWER(category) LIKE ? ESCAPE '\\')",
      );
      args.addAll([pattern, pattern, pattern]);
    }
    args.add(safeLimit);

    final predicate = FoodSearchFilterSql.buildFilterPredicate(filterKey, '');
    final stmt = _db.prepare('''
      SELECT * FROM foods
      WHERE is_verified >= 0
        AND (created_by_user_id IS NULL OR created_by_user_id = ?)
        AND ${likeClauses.join(' AND ')} AND ($predicate)
      ORDER BY is_verified DESC, name ASC
      LIMIT ?;
    ''');
    try {
      return _attachPortionUnitsBatch(
        stmt.select(args).map(_mapFoodRowShallow).toList(),
      );
    } finally {
      stmt.close();
    }
  }
}
