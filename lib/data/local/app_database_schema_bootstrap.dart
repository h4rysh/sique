part of 'app_database.dart';

extension _AppDatabaseSchemaBootstrap on AppDatabase {
  bool _migrateDefaultUserDataToImpl(String targetUserId) {
    if (targetUserId.isEmpty ||
        targetUserId == 'default_user' ||
        targetUserId == 'guest') {
      return false;
    }

    const tenantTables = <String>[
      'food_logs',
      'weight_logs',
      'user_profile',
      'expenditure_history',
      'workout_sessions',
      'coaching_check_ins',
      'day_completions',
      'body_measurements',
      'weekly_challenges',
      'water_logs',
      'fasting_sessions',
      'custom_recipes',
      'repeat_items',
      'day_notes',
      'micro_goals',
      'daily_biometrics',
      'pending_sync_deletes',
      'pending_dirty_days',
      'pending_dirty_entities',
    ];

    final db = _db;
    final hasTargetProfile = db.select(
      'SELECT 1 FROM user_profile WHERE user_id = ? LIMIT 1;',
      [targetUserId],
    ).isNotEmpty;
    final hasTargetOnboarding = db.select(
      'SELECT 1 FROM app_settings WHERE key = ? LIMIT 1;',
      ['$targetUserId:onboarding_completed'],
    ).isNotEmpty;
    if (hasTargetProfile || hasTargetOnboarding) return false;

    var hasDefaultData = false;
    for (final table in tenantTables) {
      final exists = db.select(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name = ?;",
        [table],
      ).isNotEmpty;
      if (!exists) continue;
      final row = db.select('SELECT 1 FROM $table WHERE user_id = ? LIMIT 1;', [
        'default_user',
      ]);
      if (row.isNotEmpty) {
        hasDefaultData = true;
        break;
      }
    }
    final hasFoodsTable = db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type='table' AND name = 'foods';",
        )
        .isNotEmpty;
    if (!hasDefaultData && hasFoodsTable) {
      hasDefaultData = db.select(
        'SELECT 1 FROM foods WHERE created_by_user_id = ? LIMIT 1;',
        ['default_user'],
      ).isNotEmpty;
    }
    final defaultSettings = db.select(
      "SELECT key, value FROM app_settings WHERE key LIKE 'default_user:%';",
    );
    if (!hasDefaultData && defaultSettings.isEmpty) return false;

    db.execute('BEGIN TRANSACTION;');
    try {
      for (final table in tenantTables) {
        final exists = db.select(
          "SELECT 1 FROM sqlite_master WHERE type='table' AND name = ?;",
          [table],
        ).isNotEmpty;
        if (!exists) continue;
        if (table == 'pending_dirty_entities') {
          final mergeStmt = db.prepare('''
            INSERT INTO pending_dirty_entities (user_id, entity_type, entity_id, revision, updated_at)
            SELECT ?, entity_type, entity_id, revision, updated_at
            FROM pending_dirty_entities WHERE user_id = ?
            ON CONFLICT (user_id, entity_type, entity_id)
            DO UPDATE SET
              revision = MAX(pending_dirty_entities.revision, excluded.revision) + 1,
              updated_at = excluded.updated_at;
          ''');
          final cleanupStmt = db.prepare(
            'DELETE FROM pending_dirty_entities WHERE user_id = ?;',
          );
          try {
            mergeStmt.execute([targetUserId, 'default_user']);
            cleanupStmt.execute(['default_user']);
          } finally {
            mergeStmt.close();
            cleanupStmt.close();
          }
          continue;
        }
        if (table == 'pending_dirty_days') {
          final mergeStmt = db.prepare('''
            INSERT INTO pending_dirty_days (user_id, date, revision, updated_at)
            SELECT ?, date, revision, updated_at
            FROM pending_dirty_days WHERE user_id = ?
            ON CONFLICT (user_id, date)
            DO UPDATE SET
              revision = MAX(pending_dirty_days.revision, excluded.revision) + 1,
              updated_at = excluded.updated_at;
          ''');
          final cleanupStmt = db.prepare(
            'DELETE FROM pending_dirty_days WHERE user_id = ?;',
          );
          try {
            mergeStmt.execute([targetUserId, 'default_user']);
            cleanupStmt.execute(['default_user']);
          } finally {
            mergeStmt.close();
            cleanupStmt.close();
          }
          continue;
        }
        final stmt = db.prepare(
          'UPDATE OR IGNORE $table SET user_id = ? WHERE user_id = ?;',
        );
        try {
          stmt.execute([targetUserId, 'default_user']);
        } finally {
          stmt.close();
        }
      }
      if (hasFoodsTable) {
        final migrateFoodsStmt = db.prepare(
          'UPDATE foods SET created_by_user_id = ? WHERE created_by_user_id = ?;',
        );
        try {
          migrateFoodsStmt.execute([targetUserId, 'default_user']);
        } finally {
          migrateFoodsStmt.close();
        }
      }
      final copySettingStmt = db.prepare('''
        INSERT OR IGNORE INTO app_settings (key, value)
        VALUES (?, ?);
      ''');
      try {
        for (final row in defaultSettings) {
          final key = row['key'] as String;
          final rawKey = key.substring('default_user:'.length);
          final value = row['value'] as String;
          copySettingStmt.execute(['$targetUserId:$rawKey', value]);
        }
      } finally {
        copySettingStmt.close();
      }
      if (defaultSettings.isNotEmpty) {
        db.execute(
          "DELETE FROM app_settings WHERE key LIKE 'default_user:%' AND key NOT LIKE '%seed%' AND key NOT LIKE '%catalog%';",
        );
      }
      db.execute('COMMIT;');
      return true;
    } catch (e, st) {
      try {
        db.execute('ROLLBACK;');
      } catch (_) {}
      developer.log(
        'migrateDefaultUserDataTo failed for $targetUserId',
        name: 'AppDatabase',
        error: e,
        stackTrace: st,
      );
      rethrow;
    }
  }

  void _initializeFtsAndTriggers() => initializeFtsAndTriggers(_db);

  void _initializeIndexes() => initializeIndexes(_db);

  void _ensureMultiTenancySupport() => ensureMultiTenancySupport(_db);

  Set<String> _getTableColumns(String tableName) =>
      _getTableColumnsForDb(_db, tableName);

  // ==========================================
  // Food & Portion Forwarding Methods
  // ==========================================
}

Set<String> _getTableColumnsForDb(Database db, String tableName) {
  final rows = db.select("PRAGMA table_info('$tableName');");
  return rows.map((r) => (r['name'] as String).toLowerCase()).toSet();
}

/// Creates indexes on secondary lookup keys including `portion_units(food_id)` (ISS-8-07).
void initializeIndexes(Database db) {
  try {
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_portion_units_food_id ON portion_units(food_id);',
    );
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_food_logs_user_date ON food_logs(user_id, date, logged_at);',
    );
  } catch (e, st) {
    developer.log(
      'Failed to create indexes in initializeIndexes',
      name: 'AppDatabase',
      error: e,
      stackTrace: st,
    );
  }
}

/// Ensures multi-tenancy `user_id` column and indices exist across user entity tables (ISS-6-03, AUD-12).
void ensureMultiTenancySupport(Database db) {
  const tables = [
    'food_logs',
    'weight_logs',
    'workout_sessions',
    'expenditure_history',
    'day_completions',
    'coaching_check_ins',
    'user_profile',
  ];

  for (final table in tables) {
    try {
      final tableCheck = db.select(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='$table';",
      );
      if (tableCheck.isEmpty) continue;

      final cols = _getTableColumnsForDb(db, table);
      if (!cols.contains('user_id')) {
        db.execute(
          "ALTER TABLE $table ADD COLUMN user_id TEXT NOT NULL DEFAULT 'default_user';",
        );
      }
      db.execute(
        'CREATE INDEX IF NOT EXISTS idx_${table}_user_id ON $table(user_id);',
      );
    } catch (e, st) {
      developer.log(
        'Multi-tenancy setup note for table $table',
        name: 'AppDatabase',
        error: e,
        stackTrace: st,
      );
    }
  }
}

/// Configures FTS5 full text search with Porter stemmer and synchronization
/// triggers on [db] (ISS-3-02, ISS-8-06). Top-level so background catalog-sync
/// isolates can initialize FTS before rebuilding.
void initializeFtsAndTriggers(Database db) {
  try {
    final foodsTableCheck = db.select(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='foods';",
    );
    if (foodsTableCheck.isEmpty) return;

    final ftsCheck = db.select(
      "SELECT sql FROM sqlite_master WHERE type='table' AND name='foods_fts';",
    );

    final hasFts = ftsCheck.isNotEmpty;
    final ftsSql = hasFts ? (ftsCheck.first['sql'] as String? ?? '') : '';
    final hasPorter = ftsSql.toLowerCase().contains('porter');

    if (!hasFts || !hasPorter) {
      if (hasFts) {
        db.execute('DROP TABLE IF EXISTS foods_fts;');
      }
      db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS foods_fts USING fts5(
          name, aliases, category, content='foods', content_rowid='id', tokenize='porter unicode61'
        );
      ''');
      try {
        db.execute("INSERT INTO foods_fts(foods_fts) VALUES('rebuild');");
      } catch (e, st) {
        developer.log(
          'foods_fts rebuild note',
          name: 'AppDatabase',
          error: e,
          stackTrace: st,
        );
      }
    }

    // Always drop & recreate triggers when FTS table is rebuilt or an older
    // 4-column (`region`) trigger is still registered from a pre-v6 asset DB.
    final triggerCheck = db.select(
      "SELECT sql FROM sqlite_master WHERE type='trigger' AND name='foods_ai';",
    );
    final triggerSql = triggerCheck.isNotEmpty
        ? (triggerCheck.first['sql'] as String? ?? '')
        : '';
    final triggerStale =
        triggerSql.contains('region') ||
        !triggerSql.contains('new.aliases') ||
        !hasFts ||
        !hasPorter;

    if (triggerStale) {
      db.execute('DROP TRIGGER IF EXISTS foods_ai;');
      db.execute('DROP TRIGGER IF EXISTS foods_ad;');
      db.execute('DROP TRIGGER IF EXISTS foods_au;');
    }

    // Triggers to automatically synchronize foods_fts on all mutations (ISS-3-02, ISS-8-06)
    db.execute('''
      CREATE TRIGGER IF NOT EXISTS foods_ai AFTER INSERT ON foods BEGIN
        INSERT INTO foods_fts(rowid, name, aliases, category) VALUES (new.id, new.name, new.aliases, new.category);
      END;
    ''');
    db.execute('''
      CREATE TRIGGER IF NOT EXISTS foods_ad AFTER DELETE ON foods BEGIN
        INSERT INTO foods_fts(foods_fts, rowid, name, aliases, category) VALUES('delete', old.id, old.name, old.aliases, old.category);
      END;
    ''');
    db.execute('''
      CREATE TRIGGER IF NOT EXISTS foods_au AFTER UPDATE ON foods BEGIN
        INSERT INTO foods_fts(foods_fts, rowid, name, aliases, category) VALUES('delete', old.id, old.name, old.aliases, old.category);
        INSERT INTO foods_fts(rowid, name, aliases, category) VALUES (new.id, new.name, new.aliases, new.category);
      END;
    ''');
  } catch (e, st) {
    developer.log(
      'FTS5 Porter stemmer triggers initialization note',
      name: 'AppDatabase',
      error: e,
      stackTrace: st,
    );
  }
}
