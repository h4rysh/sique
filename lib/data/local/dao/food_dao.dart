import 'dart:developer' as developer;
import 'dart:isolate';
import 'dart:math' as math;
import 'package:sique/data/local/dao/food_dao_mappers.dart';
import 'package:sique/data/local/dao/food_search_filter_sql.dart';
import 'package:sique/data/local/sync_entity_types.dart';
import 'package:sique/domain/models/food_models.dart';
import 'package:sique/domain/nutrition/food_search_ranker.dart';
import 'package:sqlite3/common.dart';
import 'package:sqlite3/sqlite3.dart';

part 'food_dao_log_entries.dart';
part 'food_dao_analytics.dart';

final math.Random _uuidRng = math.Random.secure();

String _generateSyncUuidV4() {
  final bytes = List<int>.generate(16, (_) => _uuidRng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int b) => b.toRadixString(16).padLeft(2, '0');
  return '${hex(bytes[0])}${hex(bytes[1])}${hex(bytes[2])}${hex(bytes[3])}-'
      '${hex(bytes[4])}${hex(bytes[5])}-'
      '${hex(bytes[6])}${hex(bytes[7])}-'
      '${hex(bytes[8])}${hex(bytes[9])}-'
      '${hex(bytes[10])}${hex(bytes[11])}${hex(bytes[12])}${hex(bytes[13])}${hex(bytes[14])}${hex(bytes[15])}';
}

/// Data Access Object managing foods catalog, portion units, full-text search, and multi-tenant food logs.
class FoodDao {
  FoodDao(
    this._db, {
    this.userId = 'default_user',
    this._userIdProvider,
    this.dbPath,
    Map<int, int>? initialFreqMap,
  }) {
    if (initialFreqMap != null) {
      _freqCacheByUser[userId] = initialFreqMap;
    }
  }

  final CommonDatabase _db;
  final String? dbPath;
  String userId;
  String Function()? _userIdProvider;
  final Map<String, Map<int, int>> _freqCacheByUser = {};

  void invalidateFrequencyCache([String? userId]) {
    if (userId != null) {
      _freqCacheByUser.remove(userId);
    } else {
      _freqCacheByUser.clear();
    }
  }

  set userIdProvider(String Function()? provider) => _userIdProvider = provider;

  /// Active tenant user id for multi-tenant data scoping.
  String get effectiveUserId =>
      _userIdProvider != null ? _userIdProvider!() : userId;

  /// Sanitizes an input search string for SQLite FTS5 by stripping control operators
  /// and enclosing each tokenized search term in double quotes, escaping internal quotes as `""`
  /// to prevent FTS5 syntax crashes on boolean keywords (e.g. AND, OR, NOT) or malformed quotes.
  static String sanitizeFts5Query(String query) {
    final cleaned = query
        .replaceAll(RegExp(r'''[*^~:(){}\[\]+\-?]'''), ' ')
        .trim();
    if (cleaned.isEmpty) return '';

    final words = cleaned
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '';

    return words
        .map((w) {
          final safe = w.replaceAll('"', '""');
          return '"$safe"*';
        })
        .join(' ');
  }

  /// Asynchronously searches foods off the main UI thread via worker isolate.
  Future<List<FoodItem>> searchFoodsAsync(
    String query, {
    int limit = 30,
    String? userId,
  }) async {
    final uid = userId ?? effectiveUserId;
    final path = dbPath;
    if (path != null && path.isNotEmpty) {
      final freqMap = _loadUserFoodFrequencyMap(uid);
      try {
        return await Isolate.run(
          () => _isolateSearchFoods(path, query, limit, uid, freqMap),
        );
      } catch (e, st) {
        developer.log(
          'Worker isolate search failed; falling back to local query',
          name: 'FoodDao',
          error: e,
          stackTrace: st,
        );
      }
    }
    return searchFoods(query, limit: limit, userId: uid);
  }

  /// Asynchronously searches foods with SQL-level filter predicates applied BEFORE `LIMIT`.
  Future<List<FoodItem>> searchFoodsFilteredAsync(
    String query, {
    String filterKey = 'all',
    int limit = 60,
    String? userId,
  }) async {
    final uid = userId ?? effectiveUserId;
    final path = dbPath;
    if (path != null && path.isNotEmpty) {
      final freqMap = _loadUserFoodFrequencyMap(uid);
      try {
        return await Isolate.run(
          () => _isolateSearchFoodsFiltered(
            path,
            query,
            filterKey,
            limit,
            uid,
            freqMap,
          ),
        );
      } catch (e, st) {
        developer.log(
          'Filtered worker isolate search failed; falling back to local query',
          name: 'FoodDao',
          error: e,
          stackTrace: st,
        );
      }
    }
    return searchFoodsFiltered(
      query,
      filterKey: filterKey,
      limit: limit,
      userId: uid,
    );
  }

  static List<FoodItem> _isolateSearchFoodsFiltered(
    String path,
    String query,
    String filterKey,
    int limit,
    String userId,
    Map<int, int> freqMap,
  ) {
    final isolateDb = sqlite3.open(path);
    try {
      isolateDb.execute('PRAGMA busy_timeout = 5000;');
      isolateDb.execute('PRAGMA query_only = ON;');
      final dao = FoodDao(
        isolateDb,
        dbPath: path,
        userId: userId,
        initialFreqMap: freqMap,
      );
      return dao.searchFoodsFiltered(
        query,
        filterKey: filterKey,
        limit: limit,
        userId: userId,
      );
    } finally {
      isolateDb.close();
    }
  }

  static List<FoodItem> _isolateSearchFoods(
    String path,
    String query,
    int limit,
    String userId,
    Map<int, int> freqMap,
  ) {
    final isolateDb = sqlite3.open(path);
    try {
      isolateDb.execute('PRAGMA busy_timeout = 5000;');
      isolateDb.execute('PRAGMA query_only = ON;');
      final dao = FoodDao(
        isolateDb,
        dbPath: path,
        userId: userId,
        initialFreqMap: freqMap,
      );
      return dao.searchFoods(query, limit: limit, userId: userId);
    } finally {
      isolateDb.close();
    }
  }

  Map<int, int> _loadUserFoodFrequencyMap(String uid) {
    final cached = _freqCacheByUser[uid];
    if (cached != null) return cached;
    CommonPreparedStatement? stmt;
    try {
      final prepared = _db.prepare(
        'SELECT food_id, COUNT(*) AS cnt FROM food_logs WHERE user_id = ? AND deleted_at IS NULL GROUP BY food_id;',
      );
      stmt = prepared;
      final map = <int, int>{};
      for (final row in prepared.select([uid])) {
        final fid = row['food_id'] as int?;
        final cnt = row['cnt'] as int?;
        if (fid != null && cnt != null && cnt > 0) {
          map[fid] = cnt;
        }
      }
      _freqCacheByUser[uid] = map;
      return map;
    } on SqliteException catch (e, st) {
      developer.log(
        'Failed to load food frequency cache',
        name: 'FoodDao',
        error: e,
        stackTrace: st,
      );
      return const {};
    } finally {
      stmt?.close();
    }
  }

  static const String _popularStaplesFtsQuery =
      '"masala chai" OR "filter coffee" OR "steamed white rice" OR roti OR '
      'chapati OR phulka OR "boiled egg" OR omelette OR idli OR dosa OR '
      '"dal tadka" OR "chicken breast" OR "chicken curry" OR paneer OR curd OR '
      'poha OR upma OR sambar OR banana OR oats OR "whey protein" OR paratha OR '
      'biryani OR khichdi OR rajma OR chole OR samosa OR vada OR milk OR apple OR '
      'almonds OR "peanut butter" OR bread';

  List<FoodItem> _loadEmptyBrowseCandidates({
    required String uid,
    required Map<int, int> freqMap,
    required int safeLimit,
    String filterKey = 'all',
    String? filterPredicate,
  }) {
    final byId = <int, FoodItem>{};
    final hasFilter =
        filterKey != 'all' &&
        filterPredicate != null &&
        filterPredicate.isNotEmpty;
    final predSuffix = hasFilter ? ' AND ($filterPredicate)' : '';

    // 1. User's top frequent foods (up to 60)
    if (freqMap.isNotEmpty) {
      final topIds = freqMap.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final ids = topIds.take(60).map((e) => e.key).toList();
      final placeholders = List.filled(ids.length, '?').join(',');
      final freqStmt = _db.prepare(
        'SELECT * FROM foods WHERE id IN ($placeholders) AND is_verified >= 0 AND (created_by_user_id IS NULL OR created_by_user_id = ?)$predSuffix;',
      );
      try {
        for (final row in freqStmt.select([...ids, uid])) {
          final item = _mapFoodRowShallow(row);
          byId[item.id] = item;
        }
      } finally {
        freqStmt.close();
      }
    }

    // 2. Curated popular Indian staples via bounded FTS5 query (up to 200)
    try {
      final ftsPred = hasFilter
          ? ' AND (${FoodSearchFilterSql.buildFilterPredicate(filterKey, 'f')})'
          : '';
      final ftsStmt = _db.prepare('''
        SELECT f.* FROM foods_fts fts
        JOIN foods f ON f.id = fts.rowid
        WHERE foods_fts MATCH ? AND f.is_verified >= 0
          AND (f.created_by_user_id IS NULL OR f.created_by_user_id = ?)$ftsPred
        ORDER BY bm25(foods_fts)
        LIMIT 200;
      ''');
      try {
        for (final row in ftsStmt.select([_popularStaplesFtsQuery, uid])) {
          final item = _mapFoodRowShallow(row);
          byId.putIfAbsent(item.id, () => item);
        }
      } finally {
        ftsStmt.close();
      }
    } on SqliteException catch (_) {
      // FTS table may be absent in minimal unit-test databases; fallback below handles it.
    }

    // 3. Bounded fallback ordered by verification status & catalog ID
    final fallbackLimit = math.max(200, safeLimit * 4);
    final stmt = _db.prepare(
      'SELECT * FROM foods WHERE is_verified >= 0 AND (created_by_user_id IS NULL OR created_by_user_id = ?)$predSuffix ORDER BY is_verified DESC, id ASC LIMIT ?;',
    );
    try {
      for (final row in stmt.select([uid, fallbackLimit])) {
        final item = _mapFoodRowShallow(row);
        byId.putIfAbsent(item.id, () => item);
      }
    } finally {
      stmt.close();
    }

    final ranked = FoodSearchRanker.rank(
      byId.values.toList(),
      '',
      frequencyMap: freqMap,
    );
    return _attachPortionUnitsBatch(ranked.take(safeLimit).toList());
  }

  /// Searches foods using SQLite FTS5 with operator escaping and rank ordering, falling back to LIKE.
  /// Ranks and slices candidates BEFORE batch-loading `portion_units` to avoid N+1 SQLite storms.
  List<FoodItem> searchFoods(String query, {int limit = 30, String? userId}) {
    final uid = userId ?? effectiveUserId;
    final safeLimit = limit < 1 ? 1 : limit;
    final freqMap = _loadUserFoodFrequencyMap(uid);
    final ftsQuery = sanitizeFts5Query(query);
    if (ftsQuery.isEmpty && query.trim().isEmpty) {
      return _loadEmptyBrowseCandidates(
        uid: uid,
        freqMap: freqMap,
        safeLimit: safeLimit,
      );
    }

    if (ftsQuery.isNotEmpty) {
      try {
        final candidateLimit = safeLimit < 120 ? 120 : safeLimit;
        final ftsStmt = _db.prepare('''
          SELECT f.* FROM foods f
          JOIN foods_fts fts ON f.id = fts.rowid
          WHERE foods_fts MATCH ? AND f.is_verified >= 0
            AND (f.created_by_user_id IS NULL OR f.created_by_user_id = ?)
          ORDER BY fts.rank, f.is_verified DESC, f.id ASC
          LIMIT ?;
        ''');
        try {
          final result = ftsStmt.select([ftsQuery, uid, candidateLimit]);
          if (result.isNotEmpty) {
            final ranked = FoodSearchRanker.rank(
              result.map(_mapFoodRowShallow).toList(),
              query,
              frequencyMap: freqMap,
            );
            return _attachPortionUnitsBatch(ranked.take(safeLimit).toList());
          }
        } finally {
          ftsStmt.close();
        }
      } on SqliteException catch (e, st) {
        developer.log(
          'FTS search failed; falling back to LIKE',
          name: 'FoodDao',
          error: e,
          stackTrace: st,
        );
      }
    }

    final rawTokens = query
        .replaceAll(RegExp(r'''['"*\(\)\-\+\:]'''), ' ')
        .trim();
    if (rawTokens.isEmpty) return const [];
    final escaped = rawTokens
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    final likePattern = '%$escaped%';
    final fallbackStmt = _db.prepare('''
      SELECT * FROM foods
      WHERE is_verified >= 0
        AND (created_by_user_id IS NULL OR created_by_user_id = ?)
        AND (name LIKE ? ESCAPE '\\' OR aliases LIKE ? ESCAPE '\\' OR category LIKE ? ESCAPE '\\')
      ORDER BY is_verified DESC, name ASC
      LIMIT ?;
    ''');
    try {
      final fallbackResult = fallbackStmt.select([
        uid,
        likePattern,
        likePattern,
        likePattern,
        safeLimit,
      ]);
      return _attachPortionUnitsBatch(
        fallbackResult.map(_mapFoodRowShallow).toList(),
      );
    } finally {
      fallbackStmt.close();
    }
  }

  /// Retrieves user-added custom foods (excluding bundled catalog entries),
  /// scoped to [userId] (or active tenant) while retaining legacy unowned rows (`NULL`).
  List<FoodItem> getCustomFoods({String? userId}) {
    final uid = userId ?? effectiveUserId;
    final stmt = _db.prepare('''
      SELECT * FROM foods
      WHERE (
        source NOT IN (
          'COOKED_GLOBAL',
          'COOKED_INDIAN',
          'ICMR-NIN IFCT 2017',
          'ICMR_NIN_USDA',
          'Recipe Estimate'
        ) OR id < 0
      )
      AND (created_by_user_id IS NULL OR created_by_user_id = ?)
      ORDER BY id ASC;
    ''');
    try {
      final rows = stmt.select([uid]).map(_mapFoodRowShallow).toList();
      return _attachPortionUnitsBatch(rows);
    } finally {
      stmt.close();
    }
  }

  /// Gets a specific food item by its ID with portion units, scoped to tenant for custom foods.
  FoodItem? getFoodById(int id, {String? userId}) {
    final uid = userId ?? effectiveUserId;
    final stmt = _db.prepare(
      'SELECT * FROM foods WHERE id = ? AND (id > 0 OR created_by_user_id IS NULL OR created_by_user_id = ?) LIMIT 1;',
    );
    try {
      final result = stmt.select([id, uid]);
      if (result.isEmpty) return null;
      return _mapFoodRow(result.first);
    } finally {
      stmt.close();
    }
  }

  /// Fetches portion units for a given food.
  List<PortionUnit> getPortionUnitsForFood(int foodId) {
    final stmt = _db.prepare('''
      SELECT * FROM portion_units WHERE food_id = ? ORDER BY is_default DESC, id ASC;
    ''');
    try {
      final result = stmt.select([foodId]);
      return result.map((row) {
        return PortionUnit(
          id: row['id'] as int,
          foodId: row['food_id'] as int,
          unitName: row['unit_name'] as String,
          gramWeight: (row['gram_weight'] as num).toDouble(),
          isDefault: (row['is_default'] as int) == 1,
        );
      }).toList();
    } finally {
      stmt.close();
    }
  }

  static const Set<String> _catalogSources = {
    'COOKED_GLOBAL',
    'COOKED_INDIAN',
    'ICMR-NIN IFCT 2017',
    'ICMR_NIN_USDA',
    'Recipe Estimate',
  };

  /// Inserts a FoodItem into the database and preserves dietary/allergen tags.
  ///
  /// Custom foods (`id < 0` or non-catalog source) record [created_by_user_id]
  /// for multi-tenant isolation during account switching and `clearUserData()`.
  void insertFood(FoodItem food, {String? userId, bool markDirty = true}) {
    final isCustom = food.id < 0 || !_catalogSources.contains(food.source);
    final ownerUid = isCustom ? (userId ?? effectiveUserId) : null;
    final stmt = _db.prepare('''
      INSERT INTO foods (
        id, uuid, name, category, region, calories, protein, carbs,
        fat, fiber, icon_svg, source, aliases, is_verified,
        diet_tags, allergen_tags, tags_verified, is_single_ingredient,
        created_by_user_id
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = excluded.name,
        category = excluded.category,
        region = excluded.region,
        calories = excluded.calories,
        protein = excluded.protein,
        carbs = excluded.carbs,
        fat = excluded.fat,
        fiber = excluded.fiber,
        icon_svg = excluded.icon_svg,
        source = excluded.source,
        aliases = excluded.aliases,
        is_verified = excluded.is_verified,
        diet_tags = excluded.diet_tags,
        allergen_tags = excluded.allergen_tags,
        tags_verified = excluded.tags_verified,
        is_single_ingredient = excluded.is_single_ingredient,
        created_by_user_id = COALESCE(excluded.created_by_user_id, foods.created_by_user_id)
      WHERE foods.created_by_user_id IS NULL
         OR foods.created_by_user_id = excluded.created_by_user_id;
    ''');
    try {
      stmt.execute([
        food.id,
        food.uuid,
        food.name,
        food.category,
        food.region,
        food.caloriesPer100g,
        food.proteinPer100g,
        food.carbsPer100g,
        food.fatPer100g,
        food.fiberPer100g,
        food.iconSvg,
        food.source,
        food.aliases,
        food.isVerified ? 1 : 0,
        food.dietTags,
        food.allergenTags,
        isCustom ? 0 : (food.tagsVerified == 1 ? 1 : 0),
        food.isSingleIngredient == 1 ? 1 : 0,
        ownerUid,
      ]);
    } finally {
      stmt.close();
    }
    if (isCustom && markDirty && ownerUid != null) {
      final docId = SyncEntityType.customFoodDocId(
        id: food.id,
        uuid: food.uuid,
      );
      SyncEntityType.clearPendingDelete(
        _db,
        userId: ownerUid,
        entityType: SyncEntityType.customFood,
        entityId: docId,
      );
      SyncEntityType.markDirty(
        _db,
        userId: ownerUid,
        entityType: SyncEntityType.customFood,
        entityId: docId,
      );
    }
  }

  /// Inserts a portion unit for a food item.
  void insertPortionUnit(PortionUnit unit) {
    if (unit.id <= 0) {
      final stmt = _db.prepare('''
        INSERT INTO portion_units (food_id, unit_name, gram_weight, is_default)
        VALUES (?, ?, ?, ?);
      ''');
      try {
        stmt.execute([
          unit.foodId,
          unit.unitName,
          unit.gramWeight,
          unit.isDefault ? 1 : 0,
        ]);
      } finally {
        stmt.close();
      }
      return;
    }

    final stmt = _db.prepare('''
      INSERT INTO portion_units (id, food_id, unit_name, gram_weight, is_default)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        food_id = excluded.food_id,
        unit_name = excluded.unit_name,
        gram_weight = excluded.gram_weight,
        is_default = excluded.is_default;
    ''');
    try {
      stmt.execute([
        unit.id,
        unit.foodId,
        unit.unitName,
        unit.gramWeight,
        unit.isDefault ? 1 : 0,
      ]);
    } finally {
      stmt.close();
    }
  }
}
