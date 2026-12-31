import 'dart:developer' as developer;

import 'package:sique/data/local/sync_entity_types.dart';
import 'package:sique/domain/models/daily_biometrics_entry.dart';
import 'package:sqlite3/common.dart';

export 'package:sique/domain/models/daily_biometrics_entry.dart';

/// Data Access Object managing `daily_biometrics` with multi-tenant `user_id` isolation.
class BiometricsDao {
  BiometricsDao(this._db, {this.userId = 'default_user', this._userIdProvider});

  final CommonDatabase _db;
  String userId;
  String Function()? _userIdProvider;

  set userIdProvider(String Function()? provider) => _userIdProvider = provider;

  /// Active tenant user id for multi-tenant data scoping.
  String get effectiveUserId =>
      _userIdProvider != null ? _userIdProvider!() : userId;

  /// Inserts or updates daily steps and pedometer source for `(user_id, date)`.
  void upsertDailySteps(
    String date,
    int? steps, {
    String? stepSource = 'health_connect',
    String? userId,
    bool markDirty = true,
  }) {
    final uid = userId ?? effectiveUserId;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final stmt = _db.prepare('''
      INSERT INTO daily_biometrics (user_id, date, steps, step_source, updated_at)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(user_id, date) DO UPDATE SET
        steps = excluded.steps,
        step_source = excluded.step_source,
        updated_at = excluded.updated_at;
    ''');
    try {
      stmt.execute([uid, date, steps, stepSource, nowIso]);
    } finally {
      stmt.close();
    }
    if (markDirty) {
      SyncEntityType.markDirty(
        _db,
        userId: uid,
        entityType: SyncEntityType.daySteps,
        entityId: date,
      );
    }
  }

  /// Atomically upserts multiple daily step entries scoped to `user_id`.
  void upsertDailyStepsBatch(
    List<({String date, int? steps, String? stepSource})> entries, {
    String? userId,
    bool manageTransaction = true,
    bool markDirty = true,
  }) {
    if (entries.isEmpty) return;
    final uid = userId ?? effectiveUserId;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    if (manageTransaction) {
      _db.execute('BEGIN TRANSACTION;');
    }
    try {
      final stmt = _db.prepare('''
        INSERT INTO daily_biometrics (user_id, date, steps, step_source, updated_at)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(user_id, date) DO UPDATE SET
          steps = excluded.steps,
          step_source = excluded.step_source,
          updated_at = excluded.updated_at;
      ''');
      try {
        for (final entry in entries) {
          stmt.execute([
            uid,
            entry.date,
            entry.steps,
            entry.stepSource,
            nowIso,
          ]);
          if (markDirty) {
            SyncEntityType.markDirty(
              _db,
              userId: uid,
              entityType: SyncEntityType.daySteps,
              entityId: entry.date,
            );
          }
        }
      } finally {
        stmt.close();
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
            'ROLLBACK failed in BiometricsDao',
            name: 'BiometricsDao',
            error: rbErr,
            stackTrace: rbSt,
          );
        }
      }
      rethrow;
    }
  }

  /// Retrieves the daily biometrics entry for [date], or `null` if none exists.
  DailyBiometricsEntry? getDailySteps(String date, {String? userId}) {
    final uid = userId ?? effectiveUserId;
    final stmt = _db.prepare('''
      SELECT user_id, date, steps, step_source, updated_at
      FROM daily_biometrics
      WHERE user_id = ? AND date = ?
      LIMIT 1;
    ''');
    try {
      final rows = stmt.select([uid, date]);
      if (rows.isEmpty) return null;
      return DailyBiometricsEntry.fromRow(rows.first);
    } finally {
      stmt.close();
    }
  }

  /// Retrieves daily biometric entries within `[startDate, endDate]` ordered chronologically.
  List<DailyBiometricsEntry> getStepsRange(
    String startDate,
    String endDate, {
    String? userId,
  }) {
    final uid = userId ?? effectiveUserId;
    final stmt = _db.prepare('''
      SELECT user_id, date, steps, step_source, updated_at
      FROM daily_biometrics
      WHERE user_id = ? AND date >= ? AND date <= ?
      ORDER BY date ASC;
    ''');
    try {
      final rows = stmt.select([uid, startDate, endDate]);
      return rows.map(DailyBiometricsEntry.fromRow).toList();
    } finally {
      stmt.close();
    }
  }

  /// Returns distinct non-null `step_source` identifiers for the tenant,
  /// optionally constrained to `[startDate, endDate]`.
  List<String> getDistinctStepSources({
    String? startDate,
    String? endDate,
    String? userId,
  }) {
    final uid = userId ?? effectiveUserId;
    final where = <String>[
      'user_id = ?',
      'step_source IS NOT NULL',
      if (startDate != null) 'date >= ?',
      if (endDate != null) 'date <= ?',
    ];
    final args = <Object?>[
      uid,
      if (startDate != null) startDate,
      if (endDate != null) endDate,
    ];
    final stmt = _db.prepare('''
      SELECT DISTINCT step_source
      FROM daily_biometrics
      WHERE ${where.join(' AND ')}
      ORDER BY step_source ASC;
    ''');
    try {
      final rows = stmt.select(args);
      return rows
          .map((r) => r['step_source'] as String)
          .where((s) => s.isNotEmpty)
          .toList();
    } finally {
      stmt.close();
    }
  }

  /// Deletes all `daily_biometrics` rows belonging to the tenant.
  void deleteUserData({String? userId}) {
    final uid = userId ?? effectiveUserId;
    final stmt = _db.prepare('DELETE FROM daily_biometrics WHERE user_id = ?;');
    try {
      stmt.execute([uid]);
    } finally {
      stmt.close();
    }
  }
}
