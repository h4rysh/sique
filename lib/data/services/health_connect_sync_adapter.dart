import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:health/health.dart';
import 'package:sique/domain/algorithms/weight_trend_v2.dart';
import 'package:sique/domain/models/workout_session.dart';
import 'package:sique/domain/services/health_sync_adapter.dart';

/// Production Health Connect sync adapter for Android.
///
/// Implements [HealthSyncAdapter] using `package:health` (Health Connect SDK).
/// Handles smart scale weight logs, daily steps, nutrition summaries, and
/// platform guardrails for headless CI/CD environments.
class HealthConnectSyncAdapter implements HealthSyncAdapter {
  HealthConnectSyncAdapter({
    Health? health,
    Health? healthPlugin,
    bool? isAndroidOverride,
  }) : _health = health ?? healthPlugin ?? Health(),
       _isAndroid = isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

  final Health _health;
  final bool _isAndroid;
  bool _isConfigured = false;

  static const List<HealthDataType> _syncedTypes = [
    HealthDataType.WEIGHT,
    HealthDataType.STEPS,
  ];

  static const List<HealthDataAccess> _readPermissions = [
    HealthDataAccess.READ,
    HealthDataAccess.READ,
  ];

  Future<void> _ensureConfigured() async {
    if (_isConfigured) return;
    try {
      await _health.configure();
      _isConfigured = true;
    } on MissingPluginException catch (e, st) {
      developer.log(
        'MissingPluginException during configure',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
    } on PlatformException catch (e, st) {
      developer.log(
        'PlatformException during configure',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
    } on Exception catch (e, st) {
      developer.log(
        'Exception during configure',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
    }
  }

  @override
  Future<bool> isAvailable() async {
    if (!_isAndroid) return false;

    try {
      await _ensureConfigured();
      final status = await _health.getHealthConnectSdkStatus();
      return status == HealthConnectSdkStatus.sdkAvailable;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e, st) {
      developer.log(
        'Health Connect availability check failed',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    } on Exception catch (e, st) {
      developer.log(
        'Health Connect availability check error',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  @override
  Future<bool> hasPermissions() async {
    if (!_isAndroid) return false;

    try {
      await _ensureConfigured();
      final hasPerm = await _health.hasPermissions(
        _syncedTypes,
        permissions: _readPermissions,
      );
      return hasPerm ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e, st) {
      developer.log(
        'Health Connect permission check failed',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    } on Exception catch (e, st) {
      developer.log(
        'Health Connect permission check error',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  @override
  Future<bool> requestPermissions() async {
    if (!_isAndroid) return false;

    try {
      await _ensureConfigured();
      final granted = await _health.requestAuthorization(
        _syncedTypes,
        permissions: _readPermissions,
      );
      return granted;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e, st) {
      developer.log(
        'Health Connect permission request failed',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    } on Exception catch (e, st) {
      developer.log(
        'Health Connect permission request error',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  @override
  Future<List<WorkoutSession>> fetchWorkouts({
    required DateTime startTime,
    required DateTime endTime,
  }) async {
    // Workout tracking has been removed from Sique; READ_EXERCISE is no longer
    // declared or requested to comply with Google Play Health Connect policy.
    return const [];
  }

  @override
  Future<List<ScaleWeightEntry>> fetchWeights({
    required DateTime startTime,
    required DateTime endTime,
  }) async {
    if (!_isAndroid) return const [];

    try {
      await _ensureConfigured();
      final dataPoints = await _health.getHealthDataFromTypes(
        types: const [HealthDataType.WEIGHT],
        startTime: startTime,
        endTime: endTime,
      );

      final weights = <ScaleWeightEntry>[];
      for (final point in dataPoints) {
        if (point.type != HealthDataType.WEIGHT) continue;
        final value = point.value;
        if (value is! NumericHealthValue) continue;

        final rawWeight = value.numericValue.toDouble();
        final double weightKg;
        switch (point.unit) {
          case HealthDataUnit.KILOGRAM:
            weightKg = rawWeight;
          case HealthDataUnit.POUND:
            weightKg = rawWeight * 0.45359237;
          case HealthDataUnit.GRAM:
            weightKg = rawWeight / 1000.0;
          case HealthDataUnit.OUNCE:
            weightKg = rawWeight * 0.0283495;
          default:
            developer.log(
              'Skipping Health Connect weight with unsupported unit: ${point.unit}',
              name: 'HealthConnectSyncAdapter',
            );
            continue;
        }
        if (!weightKg.isFinite || weightKg < 20.0 || weightKg > 350.0) continue;

        final note = point.sourceName.isNotEmpty
            ? point.sourceName
            : 'Health Connect';

        weights.add(
          ScaleWeightEntry(
            date: point.dateFrom,
            weightKg: weightKg,
            note: note,
            source: 'health_connect',
          ),
        );
      }
      return weights;
    } on MissingPluginException {
      return const [];
    } on PlatformException catch (e, st) {
      developer.log(
        'PlatformException in fetchWeights',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return const [];
    } on Exception catch (e, st) {
      developer.log(
        'Exception in fetchWeights',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return const [];
    }
  }

  @override
  Future<Map<String, ({int steps, String stepSource})>> fetchDailyStepsRange({
    required DateTime startTime,
    required DateTime endTime,
  }) async {
    if (!_isAndroid || endTime.isBefore(startTime)) return const {};

    try {
      await _ensureConfigured();
      final points = await _health.getHealthDataFromTypes(
        types: const [HealthDataType.STEPS],
        startTime: startTime,
        endTime: endTime,
      );

      final perDaySourceSteps = <String, Map<String, int>>{};
      final dates = <String, DateTime>{};

      for (final point in points) {
        if (point.type != HealthDataType.STEPS) continue;
        final value = point.value;
        if (value is! NumericHealthValue) continue;
        final count = value.numericValue.round();
        if (count <= 0) continue;

        final localFrom = point.dateFrom.toLocal();
        final dateKey = _formatDateKey(localFrom);
        dates.putIfAbsent(
          dateKey,
          () => DateTime(localFrom.year, localFrom.month, localFrom.day),
        );

        final source = point.sourceName.trim().isNotEmpty
            ? point.sourceName.trim()
            : (point.sourceId.trim().isNotEmpty
                  ? point.sourceId.trim()
                  : 'health_connect');

        final sourceMap = perDaySourceSteps.putIfAbsent(dateKey, () => {});
        sourceMap[source] = (sourceMap[source] ?? 0) + count;
      }

      if (dates.isEmpty) return const {};

      final result = <String, ({int steps, String stepSource})>{};
      var canUseTotalApi = true;
      final dateEntries = dates.entries.toList(growable: false);
      const batchSize = 6;

      for (var i = 0; i < dateEntries.length; i += batchSize) {
        final endIdx = (i + batchSize < dateEntries.length)
            ? i + batchSize
            : dateEntries.length;
        final chunk = dateEntries.sublist(i, endIdx);

        final aggregatedBatch = canUseTotalApi
            ? await Future.wait<int?>(
                chunk.map((entry) async {
                  final dayStart = entry.value;
                  final dayEnd = DateTime(
                    dayStart.year,
                    dayStart.month,
                    dayStart.day + 1,
                  );
                  try {
                    return await _health
                        .getTotalStepsInInterval(dayStart, dayEnd)
                        .then<int?>((v) => v)
                        .timeout(
                          const Duration(seconds: 3),
                          onTimeout: () => null,
                        );
                  } on MissingPluginException {
                    canUseTotalApi = false;
                    return null;
                  } on PlatformException {
                    canUseTotalApi = false;
                    return null;
                  }
                }),
              )
            : List<int?>.filled(chunk.length, null);

        for (var j = 0; j < chunk.length; j++) {
          final dateKey = chunk[j].key;
          final sourceMap = perDaySourceSteps[dateKey]!;

          var dominantSource = 'health_connect';
          var maxSourceSteps = 0;
          for (final sEntry in sourceMap.entries) {
            if (sEntry.value > maxSourceSteps) {
              maxSourceSteps = sEntry.value;
              dominantSource = sEntry.key;
            }
          }

          final aggregatedSteps = aggregatedBatch[j];
          final finalSteps = (aggregatedSteps != null && aggregatedSteps > 0)
              ? aggregatedSteps
              : maxSourceSteps;

          if (finalSteps > 0) {
            final safeSteps = finalSteps.clamp(1, 200000);
            final safeSource = dominantSource.length > 100
                ? dominantSource.substring(0, 100)
                : dominantSource;
            result[dateKey] = (steps: safeSteps, stepSource: safeSource);
          }
        }
      }

      return result;
    } on MissingPluginException {
      return const {};
    } on PlatformException catch (e, st) {
      developer.log(
        'PlatformException in fetchDailyStepsRange',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return const {};
    } on Exception catch (e, st) {
      developer.log(
        'Exception in fetchDailyStepsRange',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return const {};
    }
  }

  String _formatDateKey(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Requests Android Health Connect historical data read permission
  /// (`READ_HEALTH_DATA_HISTORY`) so trailing lookbacks beyond 30 days (e.g. 90d)
  /// can read historical workouts, weights, and steps.
  Future<bool> requestHistoryPermission() async {
    if (!_isAndroid) return false;
    try {
      await _ensureConfigured();
      final available = await _health.isHealthDataHistoryAvailable();
      if (!available) return false;
      final alreadyAuthorized = await _health.isHealthDataHistoryAuthorized();
      if (alreadyAuthorized) return true;
      return await _health.requestHealthDataHistoryAuthorization();
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e, st) {
      developer.log(
        'PlatformException in requestHistoryPermission',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    } on Exception catch (e, st) {
      developer.log(
        'Exception in requestHistoryPermission',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  /// Passively checks whether `WRITE_NUTRITION` permission is currently granted.
  Future<bool> hasNutritionWritePermission() async {
    if (!_isAndroid) return false;
    try {
      await _ensureConfigured();
      final hasPerm = await _health.hasPermissions(
        const [HealthDataType.NUTRITION],
        permissions: const [HealthDataAccess.WRITE],
      );
      return hasPerm ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e, st) {
      developer.log(
        'hasNutritionWritePermission failed',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    } on Exception catch (e, st) {
      developer.log(
        'hasNutritionWritePermission error',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  /// Interactively requests `WRITE_NUTRITION` permission.
  /// Called strictly from user-initiated settings toggles, never mid-sync.
  Future<bool> requestNutritionWritePermission() async {
    if (!_isAndroid) return false;
    try {
      await _ensureConfigured();
      final granted = await _health.requestAuthorization(
        const [HealthDataType.NUTRITION],
        permissions: const [HealthDataAccess.WRITE],
      );
      if (!granted) return false;
      return await hasNutritionWritePermission();
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e, st) {
      developer.log(
        'requestNutritionWritePermission failed',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    } on Exception catch (e, st) {
      developer.log(
        'requestNutritionWritePermission error',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  /// One-time pre-v5.8.0 cleanup deleting legacy `NUTRITION` records written
  /// without a `clientRecordId` across `[startTime, endTime)`. Returns `true`
  /// only when the platform delete succeeds without throwing.
  Future<bool> deleteLegacyNutritionRange({
    required DateTime startTime,
    required DateTime endTime,
  }) async {
    if (!_isAndroid || !endTime.isAfter(startTime)) return false;
    try {
      await _ensureConfigured();
      return await _health.delete(
        type: HealthDataType.NUTRITION,
        startTime: startTime,
        endTime: endTime,
      );
    } catch (e, st) {
      developer.log(
        'One-time legacy Health Connect nutrition range delete failed',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  /// Two-way Health Connect write-back: upserts daily logged meal macros to
  /// Health Connect `NUTRITION` using a deterministic `clientRecordId` and
  /// monotonic `clientRecordVersion`. When [calories] is `0`, deletes only the
  /// Sique-owned record via `deleteByClientRecordId`.
  Future<bool> writeNutritionSummary({
    required DateTime startTime,
    required DateTime endTime,
    required String mealName,
    required double calories,
    required double protein,
    required double carbs,
    required double fat,
    double fiber = 0.0,
    String? clientRecordId,
    double? clientRecordVersion,
    bool performLegacyDelete = false,
  }) async {
    if (!_isAndroid ||
        !endTime.isAfter(startTime) ||
        !calories.isFinite ||
        calories < 0 ||
        !protein.isFinite ||
        protein < 0 ||
        !carbs.isFinite ||
        carbs < 0 ||
        !fat.isFinite ||
        fat < 0 ||
        !fiber.isFinite ||
        fiber < 0) {
      return false;
    }
    try {
      await _ensureConfigured();
      final hasWritePerm = await _health.hasPermissions(
        const [HealthDataType.NUTRITION],
        permissions: const [HealthDataAccess.WRITE],
      );
      if (hasWritePerm != true) {
        return false;
      }

      final dateStr = _formatDateKey(startTime.toLocal());
      final resolvedClientId = clientRecordId ?? 'sique:nutrition:$dateStr';
      final resolvedVersion =
          clientRecordVersion ??
          DateTime.now().millisecondsSinceEpoch.toDouble();

      if (performLegacyDelete) {
        final dayStart = DateTime(
          startTime.year,
          startTime.month,
          startTime.day,
        );
        final dayEnd = DateTime(
          startTime.year,
          startTime.month,
          startTime.day + 1,
        );
        try {
          await _health.delete(
            type: HealthDataType.NUTRITION,
            startTime: dayStart,
            endTime: dayEnd,
          );
        } catch (e, st) {
          developer.log(
            'One-time legacy Health Connect nutrition delete failed; proceeding',
            name: 'HealthConnectSyncAdapter',
            error: e,
            stackTrace: st,
          );
        }
      }

      if (calories <= 0) {
        return await _health.deleteByClientRecordId(
          dataTypeKey: HealthDataType.NUTRITION,
          clientRecordId: resolvedClientId,
        );
      }

      return await _health.writeMeal(
        mealType: MealType.UNKNOWN,
        startTime: startTime,
        endTime: endTime,
        name: mealName,
        caloriesConsumed: calories.clamp(0.0, 15000.0),
        protein: protein.clamp(0.0, 1000.0),
        carbohydrates: carbs.clamp(0.0, 2000.0),
        fatTotal: fat.clamp(0.0, 1000.0),
        fiber: fiber.clamp(0.0, 500.0),
        clientRecordId: resolvedClientId,
        clientRecordVersion: resolvedVersion,
      );
    } catch (e, st) {
      developer.log(
        'writeNutritionSummary failed',
        name: 'HealthConnectSyncAdapter',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }
}
