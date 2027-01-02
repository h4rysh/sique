import 'package:sqlite3/common.dart';

/// Canonical `entity_type` keys for SQLite v12 `pending_dirty_entities`.
abstract final class SyncEntityType {
  // Root document singleton sections (entity_id = 'singleton')
  static const String rootSingletonId = 'singleton';
  static const String rootProfile = 'root_profile';
  static const String rootSettings = 'root_settings';
  static const String rootProgram = 'root_program';
  static const String rootOnboarding = 'root_onboarding';

  // Daily bucket fields (entity_id = YYYY-MM-DD)
  static const String dayNote = 'day_note';
  static const String daySteps = 'day_steps';
  static const String dayFasting = 'day_fasting';
  static const String dayWorkouts = 'day_workouts';

  // Subcollection records
  static const String weightLog = 'weight_log';
  static const String bodyMeasurement = 'body_measurement';
  static const String checkIn = 'check_in';
  static const String weeklyChallenge = 'weekly_challenge';
  static const String customRecipe = 'custom_recipe';
  static const String customFood = 'custom_food';
  static const String repeatItem = 'repeat_item';
  static const String microGoal = 'micro_goal';

  /// Upserts a dirty-entity marker with a monotonically incremented `revision`.
  ///
  /// Safe to call inside any open SQLite transaction. Clears no tombstones;
  /// callers that re-insert an entity should also remove matching rows from
  /// `pending_sync_deletes`.
  static void markDirty(
    CommonDatabase db, {
    required String userId,
    required String entityType,
    required String entityId,
  }) {
    if (userId.isEmpty || entityType.isEmpty || entityId.isEmpty) return;
    final hasTable = db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'pending_dirty_entities' LIMIT 1;",
        )
        .isNotEmpty;
    if (!hasTable) return;
    final stmt = db.prepare('''
      INSERT INTO pending_dirty_entities (user_id, entity_type, entity_id, revision, updated_at)
      VALUES (?, ?, ?, 1, ?)
      ON CONFLICT (user_id, entity_type, entity_id)
      DO UPDATE SET
        revision = pending_dirty_entities.revision + 1,
        updated_at = excluded.updated_at;
    ''');
    try {
      stmt.execute([
        userId,
        entityType,
        entityId,
        DateTime.now().toUtc().toIso8601String(),
      ]);
    } finally {
      stmt.close();
    }
  }

  /// Removes a matching `pending_dirty_entities` marker on delete so deleted
  /// entities never block future hydration with deterministic IDs.
  static void clearDirty(
    CommonDatabase db, {
    required String userId,
    required String entityType,
    required String entityId,
  }) {
    if (userId.isEmpty || entityType.isEmpty || entityId.isEmpty) return;
    final hasTable = db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'pending_dirty_entities' LIMIT 1;",
        )
        .isNotEmpty;
    if (!hasTable) return;
    final stmt = db.prepare(
      'DELETE FROM pending_dirty_entities WHERE user_id = ? AND entity_type = ? AND entity_id = ?;',
    );
    try {
      stmt.execute([userId, entityType, entityId]);
    } finally {
      stmt.close();
    }
  }

  /// Removes a matching `pending_sync_deletes` tombstone on re-insert/upsert.
  static void clearPendingDelete(
    CommonDatabase db, {
    required String userId,
    required String entityType,
    required String entityId,
  }) {
    if (userId.isEmpty || entityType.isEmpty || entityId.isEmpty) return;
    final hasTable = db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'pending_sync_deletes' LIMIT 1;",
        )
        .isNotEmpty;
    if (!hasTable) return;
    final stmt = db.prepare(
      'DELETE FROM pending_sync_deletes WHERE user_id = ? AND entity_type = ? AND entity_id = ?;',
    );
    try {
      stmt.execute([userId, entityType, entityId]);
    } finally {
      stmt.close();
    }
  }

  /// Composite map key for dirty-entity revision snapshots.
  static String snapshotKey(String entityType, String entityId) =>
      '$entityType\x00$entityId';

  /// Canonical collision-free Firestore doc ID / dirty-entity ID for a custom food.
  static String customFoodDocId({required int id, required String uuid}) {
    final trimmed = uuid.trim().replaceAll('/', '_');
    if (trimmed.isNotEmpty) return trimmed;
    return 'custom_$id';
  }
}
