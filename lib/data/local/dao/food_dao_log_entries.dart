part of 'food_dao.dart';

extension FoodDaoLogEntries on FoodDao {
  /// Logs a food entry scoped to user_id.
  int insertFoodLog(FoodLogEntry entry, {String? userId}) {
    final uid = userId ?? effectiveUserId;
    final syncUuid = (entry.syncUuid != null && entry.syncUuid!.isNotEmpty)
        ? entry.syncUuid!
        : _generateSyncUuidV4();
    final updatedAt = (entry.updatedAt ?? DateTime.now().toUtc())
        .toUtc()
        .toIso8601String();
    final stmt = _db.prepare('''
      INSERT INTO food_logs (
        user_id, date, meal_type, food_id, food_name, serving_quantity,
        unit_name, gram_weight, calories, protein, carbs,
        fat, fiber, oil_modifier, logged_at, icon_svg, sync_uuid, updated_at, deleted_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL);
    ''');
    try {
      stmt.execute([
        uid,
        entry.date,
        entry.mealType.name,
        entry.foodId,
        entry.foodName,
        entry.servingQuantity,
        entry.unitName,
        entry.gramWeight,
        entry.calories,
        entry.protein,
        entry.carbs,
        entry.fat,
        entry.fiber,
        entry.oilModifier.name,
        entry.loggedAt.toIso8601String(),
        entry.iconSvg,
        syncUuid,
        updatedAt,
      ]);
      _freqCacheByUser.remove(uid);
      return _db.lastInsertRowId;
    } finally {
      stmt.close();
    }
  }

  /// Atomically updates an existing food log entry in-place by id and user_id.
  void updateFoodLog(FoodLogEntry entry, {String? userId}) {
    final id = entry.id;
    if (id == null) {
      throw ArgumentError('Cannot update a FoodLogEntry without an id.');
    }
    final uid = userId ?? effectiveUserId;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final stmt = _db.prepare('''
      UPDATE food_logs SET
        date = ?,
        meal_type = ?,
        food_id = ?,
        food_name = ?,
        serving_quantity = ?,
        unit_name = ?,
        gram_weight = ?,
        calories = ?,
        protein = ?,
        carbs = ?,
        fat = ?,
        fiber = ?,
        oil_modifier = ?,
        logged_at = ?,
        icon_svg = ?,
        updated_at = ?
      WHERE id = ? AND user_id = ?;
    ''');
    try {
      stmt.execute([
        entry.date,
        entry.mealType.name,
        entry.foodId,
        entry.foodName,
        entry.servingQuantity,
        entry.unitName,
        entry.gramWeight,
        entry.calories,
        entry.protein,
        entry.carbs,
        entry.fat,
        entry.fiber,
        entry.oilModifier.name,
        entry.loggedAt.toIso8601String(),
        entry.iconSvg,
        nowIso,
        id,
        uid,
      ]);
      _freqCacheByUser.remove(uid);
    } finally {
      stmt.close();
    }
  }

  /// Restores a previously deleted food entry, preserving its original id,
  /// date, and timestamp scoped to user_id.
  int restoreFoodLog(FoodLogEntry entry, {String? userId}) {
    final uid = userId ?? effectiveUserId;
    if (entry.id == null) {
      return insertFoodLog(entry, userId: uid);
    }
    final stmt = _db.prepare('''
      INSERT INTO food_logs (
        id, user_id, date, meal_type, food_id, food_name, serving_quantity,
        unit_name, gram_weight, calories, protein, carbs,
        fat, fiber, oil_modifier, logged_at, icon_svg, sync_uuid, updated_at, deleted_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
      ON CONFLICT(id) DO UPDATE SET
        date = excluded.date,
        meal_type = excluded.meal_type,
        food_id = excluded.food_id,
        food_name = excluded.food_name,
        serving_quantity = excluded.serving_quantity,
        unit_name = excluded.unit_name,
        gram_weight = excluded.gram_weight,
        calories = excluded.calories,
        protein = excluded.protein,
        carbs = excluded.carbs,
        fat = excluded.fat,
        fiber = excluded.fiber,
        oil_modifier = excluded.oil_modifier,
        logged_at = excluded.logged_at,
        icon_svg = excluded.icon_svg,
        sync_uuid = COALESCE(excluded.sync_uuid, food_logs.sync_uuid),
        updated_at = excluded.updated_at,
        deleted_at = NULL
      WHERE food_logs.user_id = excluded.user_id;
    ''');
    try {
      final syncUuid = (entry.syncUuid != null && entry.syncUuid!.isNotEmpty)
          ? entry.syncUuid!
          : _generateSyncUuidV4();
      final updatedAt = (entry.updatedAt ?? DateTime.now().toUtc())
          .toUtc()
          .toIso8601String();
      stmt.execute([
        entry.id,
        uid,
        entry.date,
        entry.mealType.name,
        entry.foodId,
        entry.foodName,
        entry.servingQuantity,
        entry.unitName,
        entry.gramWeight,
        entry.calories,
        entry.protein,
        entry.carbs,
        entry.fat,
        entry.fiber,
        entry.oilModifier.name,
        entry.loggedAt.toIso8601String(),
        entry.iconSvg,
        syncUuid,
        updatedAt,
      ]);
      _freqCacheByUser.remove(uid);
      return entry.id!;
    } finally {
      stmt.close();
    }
  }

  /// Retrieves all logged food items for a date (YYYY-MM-DD) scoped to user_id.
  List<FoodLogEntry> getFoodLogsForDate(String date, {String? userId}) {
    final uid = userId ?? effectiveUserId;
    final stmt = _db.prepare('''
      SELECT * FROM food_logs
      WHERE user_id = ? AND date = ? AND deleted_at IS NULL
      ORDER BY logged_at ASC, id ASC;
    ''');
    try {
      final result = stmt.select([uid, date]);
      return result.map(_mapFoodLogEntryRow).toList();
    } finally {
      stmt.close();
    }
  }

  /// Soft-deletes a food log entry by id (records `deleted_at` tombstone)
  /// so offline deletions do not resurrect on cloud hydration.
  void deleteFoodLog(int id, {String? userId, bool hardDelete = false}) {
    final uid = userId ?? effectiveUserId;
    if (hardDelete) {
      final stmt = _db.prepare(
        'DELETE FROM food_logs WHERE id = ? AND user_id = ?;',
      );
      try {
        stmt.execute([id, uid]);
        _freqCacheByUser.remove(uid);
      } finally {
        stmt.close();
      }
      return;
    }
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final stmt = _db.prepare('''
      UPDATE food_logs
      SET deleted_at = ?, updated_at = ?
      WHERE id = ? AND user_id = ?;
    ''');
    try {
      stmt.execute([nowIso, nowIso, id, uid]);
      _freqCacheByUser.remove(uid);
    } finally {
      stmt.close();
    }
  }

  /// Returns `sync_uuid` tombstones for soft-deleted food logs on [date].
  Set<String> getDeletedFoodLogSyncUuidsForDate(String date, {String? userId}) {
    final uid = userId ?? effectiveUserId;
    final stmt = _db.prepare('''
      SELECT sync_uuid FROM food_logs
      WHERE user_id = ? AND date = ? AND deleted_at IS NOT NULL AND sync_uuid IS NOT NULL;
    ''');
    try {
      final result = <String>{};
      for (final row in stmt.select([uid, date])) {
        final u = row['sync_uuid'] as String?;
        if (u != null && u.isNotEmpty) result.add(u);
      }
      return result;
    } finally {
      stmt.close();
    }
  }

  /// Retrieves distinct recently logged foods scoped to user_id without loading full history.
  List<FoodItem> getRecentFoods({int limit = 10, String? userId}) {
    final uid = userId ?? effectiveUserId;
    final stmt = _db.prepare('''
      SELECT f.*
      FROM foods f
      INNER JOIN (
        SELECT food_id, MAX(logged_at) AS last_logged
        FROM food_logs
        WHERE user_id = ? AND deleted_at IS NULL
        GROUP BY food_id
        ORDER BY last_logged DESC
        LIMIT ?
      ) recent ON f.id = recent.food_id
      WHERE f.created_by_user_id IS NULL OR f.created_by_user_id = ?
      ORDER BY recent.last_logged DESC;
    ''');
    try {
      final result = stmt.select([uid, limit, uid]);
      return _attachPortionUnitsBatch(result.map(_mapFoodRowShallow).toList());
    } finally {
      stmt.close();
    }
  }

  /// Retrieves all logged food entries across all dates scoped to user_id.
  List<FoodLogEntry> getAllFoodLogs({String? userId}) {
    final uid = userId ?? effectiveUserId;
    final stmt = _db.prepare('''
      SELECT * FROM food_logs WHERE user_id = ? AND deleted_at IS NULL ORDER BY date DESC, logged_at DESC;
    ''');
    try {
      final result = stmt.select([uid]);
      return result.map(_mapFoodLogEntryRow).toList();
    } finally {
      stmt.close();
    }
  }

  /// Returns total count of active food logs scoped to user_id without loading rows.
  int countFoodLogs({String? userId}) {
    final uid = userId ?? effectiveUserId;
    final stmt = _db.prepare(
      'SELECT COUNT(*) AS cnt FROM food_logs WHERE user_id = ? AND deleted_at IS NULL;',
    );
    try {
      return (stmt.select([uid]).first['cnt'] as num).toInt();
    } finally {
      stmt.close();
    }
  }
}
