import 'package:meta/meta.dart';

/// Persisted daily biometric record (currently daily step count and pedometer source).
///
/// Active workout energy (`active_kcal`) is intentionally excluded from this table
/// and computed on read from `workout_sessions`.
@immutable
class DailyBiometricsEntry {
  const DailyBiometricsEntry({
    required this.date,
    this.userId = 'default_user',
    this.steps,
    this.stepSource,
    required this.updatedAt,
  });

  final String date; // YYYY-MM-DD
  final String userId;
  final int? steps;
  final String? stepSource;
  final DateTime updatedAt;

  factory DailyBiometricsEntry.fromRow(Map<String, Object?> row) {
    return DailyBiometricsEntry(
      date: row['date'] as String,
      userId: row['user_id'] as String? ?? 'default_user',
      steps: (row['steps'] as num?)?.toInt(),
      stepSource: row['step_source'] as String?,
      updatedAt:
          DateTime.tryParse(row['updated_at'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  Map<String, dynamic> toMap() => {
    'user_id': userId,
    'date': date,
    'steps': steps,
    'step_source': stepSource,
    'updated_at': updatedAt.toIso8601String(),
  };

  factory DailyBiometricsEntry.fromMap(Map<String, dynamic> map) {
    return DailyBiometricsEntry(
      date: map['date'] as String,
      userId: map['user_id'] as String? ?? 'default_user',
      steps: (map['steps'] as num?)?.toInt(),
      stepSource: map['step_source'] as String?,
      updatedAt:
          DateTime.tryParse(map['updated_at'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DailyBiometricsEntry &&
          runtimeType == other.runtimeType &&
          date == other.date &&
          userId == other.userId &&
          steps == other.steps &&
          stepSource == other.stepSource &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(date, userId, steps, stepSource, updatedAt);
}
