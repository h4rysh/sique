import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sique/data/local/dao/barcode_dao.dart';
import 'package:sique/data/local/dao/biometrics_dao.dart';
import 'package:sique/data/local/dao/body_measurements_dao.dart';
import 'package:sique/data/local/dao/challenges_dao.dart';
import 'package:sique/data/local/dao/challenges_query_helpers.dart';
import 'package:sique/data/local/dao/diary_tools_dao.dart';
import 'package:sique/data/local/dao/expenditure_dao.dart';
import 'package:sique/data/local/dao/fasting_dao.dart';
import 'package:sique/data/local/dao/food_dao.dart';
import 'package:sique/data/local/dao/nutrient_explorer_dao.dart';
import 'package:sique/data/local/dao/profile_dao.dart';
import 'package:sique/data/local/dao/recipes_dao.dart';
import 'package:sique/data/local/dao/settings_dao.dart';
import 'package:sique/data/local/dao/sqlite_whole_food_catalog_port.dart';
import 'package:sique/data/local/dao/water_dao.dart';
import 'package:sique/data/local/dao/weight_dao.dart';
import 'package:sique/data/local/dao/workout_dao.dart';
import 'package:sique/data/local/database_migrations.dart';
import 'package:sique/data/local/sync_entity_types.dart';
import 'package:sique/domain/algorithms/challenge_generation_service.dart';
import 'package:sique/domain/models/all_data_snapshot.dart';
import 'package:sique/domain/models/challenge_template_spec.dart';
import 'package:sique/domain/models/food_models.dart';
import 'package:sique/domain/models/scale_weight_entry.dart';
import 'package:sique/domain/models/user_account.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/domain/models/workout_session.dart';
import 'package:sique/domain/ports/whole_food_catalog_port.dart';
import 'package:sqlite3/sqlite3.dart';

export 'app_database_coaching.dart';
export 'sync_entity_types.dart';
export 'app_database_expenditure.dart';
export 'dao/barcode_dao.dart';
export 'dao/biometrics_dao.dart';
export 'dao/body_measurements_dao.dart';
export 'dao/challenges_dao.dart';
export 'dao/diary_tools_dao.dart';
export 'dao/expenditure_dao.dart';
export 'dao/fasting_dao.dart';
export 'dao/food_dao.dart';
export 'dao/profile_dao.dart';
export 'dao/recipes_dao.dart';
export 'dao/settings_dao.dart';
export 'dao/water_dao.dart';
export 'dao/weight_dao.dart';
export 'dao/workout_dao.dart';
export 'database_migrations.dart';
export 'database_schema.dart';

part 'app_database_schema_bootstrap.dart';
part 'app_database_catalog_sync.dart';

/// Exception thrown when [AppDatabase.open] fails to initialize or open persistent storage.
class DatabaseOpenException implements Exception {
  const DatabaseOpenException(this.message, [this.cause]);
  final String message;
  final Object? cause;

  @override
  String toString() =>
      'DatabaseOpenException: $message${cause != null ? ' (Cause: $cause)' : ''}';
}

/// Local high-performance SQLite database facade delegating to specialized DAOs.
class AppDatabase {
  AppDatabase(this._db, {this.isInMemory = false, this.dbPath})
    : foodDao = FoodDao(_db, dbPath: dbPath),
      weightDao = WeightDao(_db),
      profileDao = ProfileDao(_db),
      workoutDao = WorkoutDao(_db),
      expenditureDao = ExpenditureDao(_db),
      settingsDao = SettingsDao(_db),
      bodyMeasurementsDao = BodyMeasurementsDao(_db),
      challengesDao = ChallengesDao(_db),
      waterDao = WaterDao(_db),
      fastingDao = FastingDao(_db),
      recipesDao = RecipesDao(_db),
      barcodeDao = BarcodeDao(_db),
      diaryToolsDao = DiaryToolsDao(_db),
      biometricsDao = BiometricsDao(_db) {
    _wireDaoUserIds();
    final migrated = DatabaseMigrations.initializeAndMigrate(
      _db,
      isInMemory: isInMemory,
    );
    if (migrated || isInMemory) {
      initializeFtsAndTriggers(_db);
      _initializeIndexes();
      _ensureMultiTenancySupport();
    }
  }

  /// Current version of the bundled `assets/database/foods_master.db` catalog.
  static const int currentCatalogVersion = 5;

  /// Key in `app_settings` tracking the synced bundled catalog version.
  static const String bundledCatalogVersionKey = 'bundled_catalog_version';

  final Database _db;
  final bool isInMemory;
  final String? dbPath;
  final FoodDao foodDao;
  final WeightDao weightDao;
  final ProfileDao profileDao;
  final WorkoutDao workoutDao;
  final ExpenditureDao expenditureDao;
  final SettingsDao settingsDao;
  final BodyMeasurementsDao bodyMeasurementsDao;
  final ChallengesDao challengesDao;
  final WaterDao waterDao;
  final FastingDao fastingDao;
  final RecipesDao recipesDao;
  final BarcodeDao barcodeDao;
  final DiaryToolsDao diaryToolsDao;
  final BiometricsDao biometricsDao;

  String _currentUserId = 'default_user';

  /// Active user tenant identifier (ISS-6-03, AUD-12).
  String get currentUserId => _currentUserId;
  set currentUserId(String value) {
    if (value.trim().isNotEmpty) {
      _currentUserId = value.trim();
      foodDao.userId = _currentUserId;
      weightDao.userId = _currentUserId;
      settingsDao.userId = _currentUserId;
      expenditureDao.userId = _currentUserId;
      workoutDao.userId = _currentUserId;
      profileDao.userId = _currentUserId;
      bodyMeasurementsDao.userId = _currentUserId;
      challengesDao.userId = _currentUserId;
      waterDao.userId = _currentUserId;
      fastingDao.userId = _currentUserId;
      recipesDao.userId = _currentUserId;
      barcodeDao.userId = _currentUserId;
      diaryToolsDao.userId = _currentUserId;
      biometricsDao.userId = _currentUserId;
    }
  }

  /// Sets active tenant user id for multi-user session isolation.
  void setUserId(String userId) => currentUserId = userId;

  /// One-time idempotent migration from legacy `'default_user'` tenant rows to
  /// an authenticated [targetUserId] when upgrading from pre-tenant-scoped builds
  /// or signing in from a fresh guest session.
  ///
  /// Only runs when [targetUserId] has no `user_profile` row and no
  /// `onboarding_completed` setting yet, preventing cross-tenant leakage.
  bool migrateDefaultUserDataTo(String targetUserId) =>
      _migrateDefaultUserDataToImpl(targetUserId);

  /// Underlying raw sqlite3 database handle for low-level or test operations.
  Database get rawDb => _db;

  void _wireDaoUserIds() {
    foodDao.userIdProvider = () => _currentUserId;
    weightDao.userIdProvider = () => _currentUserId;
    settingsDao.userIdProvider = () => _currentUserId;
    expenditureDao.userIdProvider = () => _currentUserId;
    workoutDao.userIdProvider = () => _currentUserId;
    profileDao.userIdProvider = () => _currentUserId;
    bodyMeasurementsDao.userIdProvider = () => _currentUserId;
    challengesDao.userIdProvider = () => _currentUserId;
    waterDao.userIdProvider = () => _currentUserId;
    fastingDao.userIdProvider = () => _currentUserId;
    recipesDao.userIdProvider = () => _currentUserId;
    barcodeDao.userIdProvider = () => _currentUserId;
    diaryToolsDao.userIdProvider = () => _currentUserId;
    biometricsDao.userIdProvider = () => _currentUserId;
  }

  /// Legacy initializer - retained for compatibility.
  void initUserTables() {
    _wireDaoUserIds();
    DatabaseMigrations.initializeAndMigrate(_db, isInMemory: true);
    _initializeFtsAndTriggers();
    _initializeIndexes();
    _ensureMultiTenancySupport();
  }

  /// Returns the lowercase column names for [tableName].
  /// Exposed for testing so PRAGMA errors can be verified to propagate cleanly.
  Set<String> getTableColumnsForTesting(String tableName) =>
      _getTableColumns(tableName);

  List<FoodItem> searchFoods(String query, {int limit = 30}) =>
      foodDao.searchFoods(query, limit: limit);

  Future<List<FoodItem>> searchFoodsAsync(String query, {int limit = 30}) =>
      foodDao.searchFoodsAsync(query, limit: limit);

  FoodItem? getFoodById(int id) => foodDao.getFoodById(id);

  List<PortionUnit> getPortionUnitsForFood(int foodId) =>
      foodDao.getPortionUnitsForFood(foodId);

  List<PortionUnit> getPortionUnits(int foodId) =>
      foodDao.getPortionUnitsForFood(foodId);

  void insertFood(FoodItem food) => foodDao.insertFood(food);

  void insertPortionUnit(PortionUnit unit) => foodDao.insertPortionUnit(unit);

  int insertFoodLog(FoodLogEntry entry) =>
      foodDao.insertFoodLog(entry, userId: _currentUserId);
  void updateFoodLog(FoodLogEntry entry) =>
      foodDao.updateFoodLog(entry, userId: _currentUserId);

  int restoreFoodLog(FoodLogEntry entry) =>
      foodDao.restoreFoodLog(entry, userId: _currentUserId);

  List<FoodLogEntry> getFoodLogsForDate(String date) =>
      foodDao.getFoodLogsForDate(date, userId: _currentUserId);

  void deleteFoodLog(int id) =>
      foodDao.deleteFoodLog(id, userId: _currentUserId);

  List<FoodLogEntry> getAllFoodLogs() =>
      foodDao.getAllFoodLogs(userId: _currentUserId);

  List<FoodItem> getRecentFoods({int limit = 10}) =>
      foodDao.getRecentFoods(limit: limit, userId: _currentUserId);

  Map<String, double> getDailyCalorieTotals() =>
      foodDao.getDailyCalorieTotals(userId: _currentUserId);

  Map<
    String,
    ({double calories, double protein, int mealSlotCount, int foodEntryCount})
  >
  getDailyFoodLogSummaries() =>
      foodDao.getDailyFoodLogSummaries(userId: _currentUserId);

  Map<
    String,
    ({double calories, double protein, int mealSlotCount, int foodEntryCount})
  >
  getDailyFoodLogSummariesInRange(String startDate, String endDate) =>
      foodDao.getDailyFoodLogSummariesInRange(
        startDate,
        endDate,
        userId: _currentUserId,
      );

  int getFoodCount() => foodDao.getFoodCount();

  // ==========================================
  // Weight Logging Forwarding Methods
  // ==========================================

  void insertWeightLog(
    String date,
    double scaleWeight,
    String? note, {
    String source = 'manual',
  }) => weightDao.insertWeightLog(
    date,
    scaleWeight,
    note,
    source: source,
    userId: _currentUserId,
  );

  void insertScaleWeight(DateTime date, double weightKg, [String? note]) =>
      weightDao.insertScaleWeight(date, weightKg, note, _currentUserId);

  List<ScaleWeightEntry> getScaleWeights(String startDate, String endDate) =>
      weightDao.getScaleWeights(startDate, endDate, userId: _currentUserId);

  List<ScaleWeightEntry> getAllWeightLogs() =>
      weightDao.getAllWeightLogs(userId: _currentUserId);

  ScaleWeightEntry? getWeightLogForDate(String date) =>
      weightDao.getWeightLogForDate(date, userId: _currentUserId);

  List<ScaleWeightEntry> getWeightEntries({int limit = 90}) =>
      weightDao.getWeightEntries(limit: limit, userId: _currentUserId);

  void deleteWeightLogForDate(String date) =>
      weightDao.deleteWeightLogForDate(date, userId: _currentUserId);

  // ==========================================
  // User Profile & Preferences Forwarding Methods
  // ==========================================

  void saveUserProfile(UserProfile profile, {String? userId}) =>
      profileDao.saveUserProfile(profile, userId: userId ?? _currentUserId);

  UserProfile? getUserProfile({String? userId}) =>
      profileDao.getUserProfile(userId: userId ?? _currentUserId);

  String getSetting(String key, String defaultValue) =>
      settingsDao.getSetting(key, defaultValue, userId: _currentUserId);

  void setSetting(String key, String value) =>
      settingsDao.setSetting(key, value, userId: _currentUserId);

  Map<String, String> getAllSettings() =>
      settingsDao.getAllSettings(userId: _currentUserId);

  void saveAccountSession(UserAccount session) =>
      profileDao.saveAccountSession(session);

  UserAccount? getAccountSession() => profileDao.getAccountSession();

  void clearAccountSession() => profileDao.clearAccountSession();

  void clearAllData() {
    foodDao.invalidateFrequencyCache();
    profileDao.clearAllData();
  }

  void clearUserData(String userId) {
    foodDao.invalidateFrequencyCache(userId);
    profileDao.clearUserData(userId);
  }

  // ==========================================
  // Workout Sessions Forwarding Methods
  // ==========================================

  void insertWorkoutSessions(
    List<WorkoutSession> sessions, {
    bool manageTransaction = true,
  }) => workoutDao.insertWorkoutSessions(
    sessions,
    userId: _currentUserId,
    manageTransaction: manageTransaction,
  );

  List<WorkoutSession> getAllWorkoutSessions() =>
      workoutDao.getAllWorkoutSessions(userId: _currentUserId);

  List<WorkoutSession> getWorkoutSessionsInRange(
    DateTime start,
    DateTime end,
  ) => workoutDao.getWorkoutSessionsInRange(start, end, userId: _currentUserId);

  void deleteWorkoutSession(String id) =>
      workoutDao.deleteWorkoutSession(id, userId: _currentUserId);

  /// Closes and disposes the database handle.
  void close() {
    _db.close();
  }

  /// Creates an in-memory SQLite database instance with food & user schemas.
  static AppDatabase inMemory() {
    final rawDb = sqlite3.openInMemory();
    rawDb.execute('''
      CREATE TABLE IF NOT EXISTS foods (
        id INTEGER PRIMARY KEY, uuid TEXT NOT NULL UNIQUE, name TEXT NOT NULL, category TEXT NOT NULL,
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
      CREATE VIRTUAL TABLE IF NOT EXISTS foods_fts USING fts5(
        name, aliases, category, content='foods', content_rowid='id', tokenize='porter unicode61'
      );
    ''');
    final appDb = AppDatabase(rawDb, isInMemory: true);
    return appDb;
  }

  /// Opens the application database, bundling foods_master.db if first launch.
  /// Explicitly throws [DatabaseOpenException] on failure so callers know if open failed
  /// rather than silently falling back to an in-memory database.
  static Future<AppDatabase> open({String? customPath}) async {
    try {
      final String dbPath;
      if (customPath != null) {
        dbPath = customPath;
      } else {
        final docsDir = await getApplicationDocumentsDirectory();
        dbPath = p.join(docsDir.path, 'sique_local.db');
      }
      final file = File(dbPath);

      final existed = await file.exists();
      if (!existed) {
        final parentDir = file.parent;
        if (!await parentDir.exists()) {
          await parentDir.create(recursive: true);
        }

        final data = await rootBundle.load('assets/database/foods_master.db');
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        final tmpFile = File(
          '$dbPath.${DateTime.now().microsecondsSinceEpoch}.tmp',
        );
        try {
          await tmpFile.writeAsBytes(bytes, flush: true);
          await tmpFile.rename(dbPath);
        } catch (_) {
          if (await tmpFile.exists()) {
            await tmpFile.delete();
          }
          rethrow;
        }
      }

      if (existed) {
        final needsSync = _needsBundledCatalogSync(dbPath);
        if (needsSync) {
          await _syncBundledMasterCatalogInIsolate(dbPath, file.parent.path);
        }
      }

      final rawDb = sqlite3.open(dbPath);
      final appDb = AppDatabase(rawDb, dbPath: dbPath);
      if (!existed) {
        _writeBundledCatalogVersion(rawDb, currentCatalogVersion);
      }
      return appDb;
    } catch (e, st) {
      developer.log(
        'AppDatabase.open failed to open persistent SQLite database; throwing explicitly',
        name: 'AppDatabase',
        error: e,
        stackTrace: st,
      );
      throw DatabaseOpenException('Failed to open database: $e', e);
    }
  }

  static bool syncBundledMasterCatalogFromFile(
    Database db,
    String masterDbPath,
  ) => _syncBundledMasterCatalogFromFileImpl(db, masterDbPath);

  /// Returns true when the bundled `foods` catalog table exists in SQLite.
  bool get hasFoodsTable => _db
      .select(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'foods' LIMIT 1;",
      )
      .isNotEmpty;

  /// Records a pending remote delete so pull-before-push hydration does not
  /// resurrect an offline-deleted record.
  void recordPendingSyncDelete({
    required String entityType,
    required String entityId,
    String? userId,
  }) {
    if (entityType.isEmpty || entityId.isEmpty) return;
    final uid = userId ?? _currentUserId;
    final stmt = _db.prepare('''
      INSERT OR REPLACE INTO pending_sync_deletes (user_id, entity_type, entity_id, deleted_at)
      VALUES (?, ?, ?, ?);
    ''');
    try {
      stmt.execute([
        uid,
        entityType,
        entityId,
        DateTime.now().toUtc().toIso8601String(),
      ]);
    } finally {
      stmt.close();
    }
  }

  /// Clears a matching pending delete tombstone after remote deletion succeeds
  /// or when the record is re-created locally with the same deterministic ID.
  void clearPendingSyncDelete({
    required String entityType,
    required String entityId,
    String? userId,
  }) {
    if (entityType.isEmpty || entityId.isEmpty) return;
    final uid = userId ?? _currentUserId;
    final stmt = _db.prepare(
      'DELETE FROM pending_sync_deletes WHERE user_id = ? AND entity_type = ? AND entity_id = ?;',
    );
    try {
      stmt.execute([uid, entityType, entityId]);
    } finally {
      stmt.close();
    }
  }

  /// Returns all queued remote deletes for [userId].
  List<({String entityType, String entityId, String deletedAt})>
  getPendingSyncDeletes({String? userId}) {
    final uid = userId ?? _currentUserId;
    final rows = _db.select(
      'SELECT entity_type, entity_id, deleted_at FROM pending_sync_deletes WHERE user_id = ? ORDER BY deleted_at ASC;',
      [uid],
    );
    return [
      for (final row in rows)
        (
          entityType: row['entity_type'] as String,
          entityId: row['entity_id'] as String,
          deletedAt: row['deleted_at'] as String,
        ),
    ];
  }

  /// Returns pending delete entity IDs grouped by `entity_type` for fast lookup.
  Map<String, Set<String>> getPendingSyncDeleteMap({String? userId}) {
    final result = <String, Set<String>>{};
    for (final row in getPendingSyncDeletes(userId: userId)) {
      result.putIfAbsent(row.entityType, () => <String>{}).add(row.entityId);
    }
    return result;
  }

  /// Marks a day as having local `day_completions` changes not yet pushed to cloud.
  void markDayDirty(String dateStr, {String? userId}) {
    if (dateStr.isEmpty) return;
    final uid = userId ?? _currentUserId;
    final stmt = _db.prepare('''
      INSERT INTO pending_dirty_days (user_id, date, revision, updated_at)
      VALUES (?, ?, 1, ?)
      ON CONFLICT (user_id, date)
      DO UPDATE SET
        revision = pending_dirty_days.revision + 1,
        updated_at = excluded.updated_at;
    ''');
    try {
      stmt.execute([uid, dateStr, DateTime.now().toUtc().toIso8601String()]);
    } finally {
      stmt.close();
    }
  }

  /// Clears a dirty-day flag after a successful cloud upload.
  void clearDirtyDay(String dateStr, {String? userId, int? maxRevision}) {
    if (dateStr.isEmpty) return;
    final uid = userId ?? _currentUserId;
    final stmt = maxRevision != null
        ? _db.prepare(
            'DELETE FROM pending_dirty_days WHERE user_id = ? AND date = ? AND revision <= ?;',
          )
        : _db.prepare(
            'DELETE FROM pending_dirty_days WHERE user_id = ? AND date = ?;',
          );
    try {
      if (maxRevision != null) {
        stmt.execute([uid, dateStr, maxRevision]);
      } else {
        stmt.execute([uid, dateStr]);
      }
    } finally {
      stmt.close();
    }
  }

  /// Clears only dirty-day flags whose revision is `<=` the snapshotted revision.
  void clearDirtyDaysUpToSnapshot(Map<String, int> snapshot, {String? userId}) {
    if (snapshot.isEmpty) return;
    final uid = userId ?? _currentUserId;
    final stmt = _db.prepare(
      'DELETE FROM pending_dirty_days WHERE user_id = ? AND date = ? AND revision <= ?;',
    );
    try {
      for (final entry in snapshot.entries) {
        stmt.execute([uid, entry.key, entry.value]);
      }
    } finally {
      stmt.close();
    }
  }

  /// Returns dirty-day revisions keyed by ISO date (`YYYY-MM-DD`).
  Map<String, int> getDirtyDayRevisions({String? userId}) {
    final uid = userId ?? _currentUserId;
    final rows = _db.select(
      'SELECT date, revision FROM pending_dirty_days WHERE user_id = ?;',
      [uid],
    );
    return {
      for (final row in rows) row['date'] as String: row['revision'] as int,
    };
  }

  /// Clears all dirty-day flags for [userId] after a full local-to-cloud push.
  void clearAllDirtyDays({String? userId}) {
    final uid = userId ?? _currentUserId;
    final stmt = _db.prepare(
      'DELETE FROM pending_dirty_days WHERE user_id = ?;',
    );
    try {
      stmt.execute([uid]);
    } finally {
      stmt.close();
    }
  }

  /// Returns all dates with unpushed local `day_completions` changes.
  Set<String> getDirtyDays({String? userId}) {
    final uid = userId ?? _currentUserId;
    final rows = _db.select(
      'SELECT date FROM pending_dirty_days WHERE user_id = ?;',
      [uid],
    );
    return {for (final row in rows) row['date'] as String};
  }

  /// Marks an entity as having unpushed local changes with a monotonic revision.
  void markEntityDirty(String entityType, String entityId, {String? userId}) {
    SyncEntityType.markDirty(
      _db,
      userId: userId ?? _currentUserId,
      entityType: entityType,
      entityId: entityId,
    );
  }

  /// Clears a dirty-entity flag only if its revision is `<= maxRevision`.
  void clearDirtyEntityIfRevision(
    String entityType,
    String entityId,
    int maxRevision, {
    String? userId,
  }) {
    if (entityType.isEmpty || entityId.isEmpty) return;
    final uid = userId ?? _currentUserId;
    final stmt = _db.prepare(
      'DELETE FROM pending_dirty_entities WHERE user_id = ? AND entity_type = ? AND entity_id = ? AND revision <= ?;',
    );
    try {
      stmt.execute([uid, entityType, entityId, maxRevision]);
    } finally {
      stmt.close();
    }
  }

  /// Clears dirty-entity flags whose revision is `<=` the snapshotted revision.
  void clearDirtyEntitiesUpToSnapshot(
    Map<String, int> snapshot, {
    String? userId,
  }) {
    if (snapshot.isEmpty) return;
    final uid = userId ?? _currentUserId;
    final stmt = _db.prepare(
      'DELETE FROM pending_dirty_entities WHERE user_id = ? AND entity_type = ? AND entity_id = ? AND revision <= ?;',
    );
    try {
      for (final entry in snapshot.entries) {
        final sep = entry.key.indexOf('\x00');
        if (sep <= 0) continue;
        final entityType = entry.key.substring(0, sep);
        final entityId = entry.key.substring(sep + 1);
        stmt.execute([uid, entityType, entityId, entry.value]);
      }
    } finally {
      stmt.close();
    }
  }

  /// Returns dirty-entity revisions keyed by [SyncEntityType.snapshotKey].
  Map<String, int> getPendingDirtyEntityRevisions({String? userId}) {
    final uid = userId ?? _currentUserId;
    final rows = _db.select(
      'SELECT entity_type, entity_id, revision FROM pending_dirty_entities WHERE user_id = ?;',
      [uid],
    );
    return {
      for (final row in rows)
        SyncEntityType.snapshotKey(
          row['entity_type'] as String,
          row['entity_id'] as String,
        ): row['revision'] as int,
    };
  }

  /// Returns pending dirty entity IDs grouped by `entity_type` for fast lookup.
  Map<String, Set<String>> getPendingDirtyEntityMap({String? userId}) {
    final uid = userId ?? _currentUserId;
    final rows = _db.select(
      'SELECT entity_type, entity_id FROM pending_dirty_entities WHERE user_id = ?;',
      [uid],
    );
    final result = <String, Set<String>>{};
    for (final row in rows) {
      result
          .putIfAbsent(row['entity_type'] as String, () => <String>{})
          .add(row['entity_id'] as String);
    }
    return result;
  }

  /// Loads rolling 36-biomarker intake and RDA coverage for [windowDays].
  ({double coveragePct, List<BiomarkerSummary> items}) loadNutrientWindow({
    required int windowDays,
    required bool isFemale,
    required DateTime referenceDate,
    String? userId,
  }) => NutrientExplorerDao.loadWindow(
    _db,
    userId: userId ?? currentUserId,
    windowDays: windowDays,
    isFemale: isFemale,
    referenceDate: referenceDate,
  );

  /// Loads top contributing foods for [nutrientId] over [windowDays].
  List<NutrientFoodContributor> loadNutrientTopContributors({
    required int nutrientId,
    required int windowDays,
    required DateTime referenceDate,
    String? userId,
  }) => NutrientExplorerDao.topContributors(
    _db,
    userId: userId ?? currentUserId,
    nutrientId: nutrientId,
    windowDays: windowDays,
    referenceDate: referenceDate,
  );

  /// Loads wildcard challenge overlap records for Kalman sync.
  List<WildcardOverlapRow> loadWildcardOverlapRows({String? userId}) =>
      ChallengesQueryHelpers.loadWildcardOverlapRows(
        _db,
        userId: userId ?? currentUserId,
      );

  /// Returns dismissed challenge template IDs for [weekStartIso].
  Set<String> loadDismissedChallengeTemplatesForWeek(
    String weekStartIso, {
    String? userId,
  }) => ChallengesQueryHelpers.loadDismissedTemplateIdsForWeek(
    _db,
    userId: userId ?? currentUserId,
    weekStartIso: weekStartIso,
  );

  /// Returns true if a challenge row with [challengeId] exists for [userId].
  bool challengeIdExists(String challengeId, {String? userId}) =>
      ChallengesQueryHelpers.challengeIdExists(
        _db,
        userId: userId ?? currentUserId,
        challengeId: challengeId,
      );

  /// Runs V2 adaptive challenge generation using the local foods catalog when
  /// present, keeping `rawDb` encapsulated inside the data layer.
  List<WeeklyChallengeModel> generateAdaptiveChallengesV2({
    MinedDeficitMetricsV2? metrics,
    AllDataWeeklySnapshot? snapshot,
    required DateTime weekStart,
    String? userId,
    double proteinTargetG = 150.0,
    double? dailyCalorieTargetKcal,
    GoalType? goalType,
    String? dietType,
    Set<String>? allergies,
    int plannedWorkoutDays = 3,
    bool? extremeWildcardsEnabled,
    Set<String>? retiredTemplateIds,
    Set<String>? excludedTemplateIds,
    List<ChallengeTemplateSpec>? catalog,
    int limit = 3,
  }) => ChallengeGenerationService.generateAdaptiveChallengesV2(
    metrics: metrics,
    snapshot: snapshot,
    catalogPort: hasFoodsTable ? wholeFoodCatalogPort : null,
    weekStart: weekStart,
    userId: userId ?? currentUserId,
    proteinTargetG: proteinTargetG,
    dailyCalorieTargetKcal: dailyCalorieTargetKcal,
    goalType: goalType,
    dietType: dietType,
    allergies: allergies,
    plannedWorkoutDays: plannedWorkoutDays,
    extremeWildcardsEnabled: extremeWildcardsEnabled,
    retiredTemplateIds: retiredTemplateIds,
    excludedTemplateIds: excludedTemplateIds,
    catalog: catalog,
    limit: limit,
  );

  /// Pure Dart read-only port exposing food-catalog & profile-diet lookups
  /// for challenge generation and whole-food hint selection.
  WholeFoodCatalogPort get wholeFoodCatalogPort =>
      SqliteWholeFoodCatalogPort(_db, defaultUserId: currentUserId);

  /// Returns full sorted gap and wildcard candidate pools with `signalGroup`
  /// for inline swap cycling in the Weekly Check-In ritual.
  AdaptiveChallengePoolV2 generateAdaptiveChallengePoolV2({
    MinedDeficitMetricsV2? metrics,
    AllDataWeeklySnapshot? snapshot,
    required DateTime weekStart,
    String? userId,
    double proteinTargetG = 150.0,
    double? dailyCalorieTargetKcal,
    GoalType? goalType,
    String? dietType,
    Set<String>? allergies,
    int plannedWorkoutDays = 3,
    bool? extremeWildcardsEnabled,
    Set<String>? retiredTemplateIds,
    Set<String>? excludedTemplateIds,
    List<ChallengeTemplateSpec>? catalog,
  }) => ChallengeGenerationService.generateAdaptiveChallengePoolV2(
    metrics: metrics,
    snapshot: snapshot,
    catalogPort: hasFoodsTable ? wholeFoodCatalogPort : null,
    weekStart: weekStart,
    userId: userId ?? currentUserId,
    proteinTargetG: proteinTargetG,
    dailyCalorieTargetKcal: dailyCalorieTargetKcal,
    goalType: goalType,
    dietType: dietType,
    allergies: allergies,
    plannedWorkoutDays: plannedWorkoutDays,
    extremeWildcardsEnabled: extremeWildcardsEnabled,
    retiredTemplateIds: retiredTemplateIds,
    excludedTemplateIds: excludedTemplateIds,
    catalog: catalog,
  );
}
