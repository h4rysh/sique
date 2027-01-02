import 'dart:developer' as developer;

import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/repositories/backup_export_repository.dart';
import 'package:sique/data/services/crashlytics_telemetry.dart';
import 'package:sique/data/utils/backup_codec.dart';
import 'package:sique/domain/models/food_models.dart';
import 'package:sique/domain/models/macro_program.dart';
import 'package:sique/domain/models/workout_session.dart';

/// Snapshot container used to hydrate [AppDatabase] from Firestore documents.
class CloudUserSnapshot {
  const CloudUserSnapshot({
    this.rootData,
    this.dailyLogs = const [],
    this.weightLogs = const [],
    this.bodyMeasurements = const [],
    this.checkIns = const [],
    this.weeklyChallenges = const [],
    this.customRecipes = const [],
    this.customFoods = const [],
    this.repeatItems = const [],
    this.microGoals = const [],
  });

  final Map<String, dynamic>? rootData;
  final List<Map<String, dynamic>> dailyLogs;
  final List<Map<String, dynamic>> weightLogs;
  final List<Map<String, dynamic>> bodyMeasurements;
  final List<Map<String, dynamic>> checkIns;
  final List<Map<String, dynamic>> weeklyChallenges;
  final List<Map<String, dynamic>> customRecipes;
  final List<Map<String, dynamic>> customFoods;
  final List<Map<String, dynamic>> repeatItems;
  final List<Map<String, dynamic>> microGoals;

  bool get isEmpty =>
      rootData == null &&
      dailyLogs.isEmpty &&
      weightLogs.isEmpty &&
      bodyMeasurements.isEmpty &&
      checkIns.isEmpty &&
      weeklyChallenges.isEmpty &&
      customRecipes.isEmpty &&
      customFoods.isEmpty &&
      repeatItems.isEmpty &&
      microGoals.isEmpty;
}

/// Atomically hydrates [AppDatabase] from a fetched [CloudUserSnapshot].
class FirestoreUserHydrator {
  const FirestoreUserHydrator._();

  static String _fnv1aHex(String input) {
    var hash = 0x811c9dc5;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  /// Applies [snapshot] into [db] inside a single SQLite transaction.
  /// Enforces negative custom food IDs and [BackupExportRepository.isRestorableSettingKey].
  static void applyCloudSnapshotToDatabase(
    AppDatabase db,
    CloudUserSnapshot snapshot, {
    String? userId,
  }) {
    if (snapshot.isEmpty) return;
    final dbUid = userId ?? db.currentUserId;

    final pendingDeletes = db.getPendingSyncDeleteMap(userId: dbUid);
    final dirtyDays = db.getDirtyDays(userId: dbUid);
    final dirtyEntities = db.getPendingDirtyEntityMap(userId: dbUid);
    final skippedCounts = <String, int>{};
    void recordSkipped(String entityType) {
      skippedCounts[entityType] = (skippedCounts[entityType] ?? 0) + 1;
    }

    db.rawDb.execute('BEGIN TRANSACTION;');
    try {
      final remappedFoodIds = _hydrateCustomFoods(
        db,
        snapshot.customFoods,
        userId: dbUid,
        deletedCustomFoodIds:
            pendingDeletes[SyncEntityType.customFood] ?? const {},
        dirtyCustomFoodIds:
            dirtyEntities[SyncEntityType.customFood] ?? const {},
        onSkipped: () => recordSkipped(SyncEntityType.customFood),
      );
      _hydrateRootData(
        db,
        snapshot.rootData,
        dbUid,
        dirtyEntities: dirtyEntities,
        onSkipped: recordSkipped,
      );
      _hydrateDailyLogs(
        db,
        snapshot.dailyLogs,
        remappedFoodIds,
        dbUid,
        dirtyDays: dirtyDays,
        dirtyEntities: dirtyEntities,
        onSkipped: recordSkipped,
      );

      final deletedWeights =
          pendingDeletes[SyncEntityType.weightLog] ?? const {};
      final dirtyWeights = dirtyEntities[SyncEntityType.weightLog] ?? const {};
      for (final m in snapshot.weightLogs) {
        if (m['date'] is String) {
          try {
            final w = BackupCodec.weightFromMap(m);
            final dateStr = BackupCodec.formatLocalDate(w.date);
            if (deletedWeights.contains(dateStr) ||
                dirtyWeights.contains(dateStr)) {
              continue;
            }
            db.weightDao.insertWeightLog(
              dateStr,
              w.weightKg,
              w.note,
              userId: dbUid,
              source: w.source,
              markDirty: false,
            );
          } catch (e, st) {
            recordSkipped(SyncEntityType.weightLog);
            developer.log(
              'Skipping malformed cloud weight_log doc',
              name: 'FirestoreUserHydrator',
              error: e,
              stackTrace: st,
            );
          }
        }
      }

      final deletedBody =
          pendingDeletes[SyncEntityType.bodyMeasurement] ?? const {};
      final dirtyBody =
          dirtyEntities[SyncEntityType.bodyMeasurement] ?? const {};
      for (final m in snapshot.bodyMeasurements) {
        if (m['id'] is String && m['date'] is String) {
          final id = m['id'] as String;
          if (deletedBody.contains(id) || dirtyBody.contains(id)) continue;
          try {
            db.bodyMeasurementsDao.upsertMeasurement(
              BackupCodec.bodyMeasurementFromMap(m),
              userId: dbUid,
              markDirty: false,
            );
          } catch (e, st) {
            recordSkipped(SyncEntityType.bodyMeasurement);
            developer.log(
              'Skipping malformed cloud body_measurement doc',
              name: 'FirestoreUserHydrator',
              error: e,
              stackTrace: st,
            );
          }
        }
      }

      final deletedCheckIns =
          pendingDeletes[SyncEntityType.checkIn] ?? const {};
      final dirtyCheckIns = dirtyEntities[SyncEntityType.checkIn] ?? const {};
      for (final m in snapshot.checkIns) {
        if (m['id'] is String) {
          final id = m['id'] as String;
          if (deletedCheckIns.contains(id) || dirtyCheckIns.contains(id)) {
            continue;
          }
          try {
            db.insertCoachingCheckIn(
              CoachingCheckIn.fromJson(m),
              userId: dbUid,
              markDirty: false,
            );
          } catch (e, st) {
            recordSkipped(SyncEntityType.checkIn);
            developer.log(
              'Skipping malformed cloud check_in doc',
              name: 'FirestoreUserHydrator',
              error: e,
              stackTrace: st,
            );
          }
        }
      }

      final deletedChallenges =
          pendingDeletes[SyncEntityType.weeklyChallenge] ?? const {};
      final dirtyChallenges =
          dirtyEntities[SyncEntityType.weeklyChallenge] ?? const {};
      for (final m in snapshot.weeklyChallenges) {
        if (m['id'] is String) {
          final id = m['id'] as String;
          if (deletedChallenges.contains(id) || dirtyChallenges.contains(id)) {
            continue;
          }
          try {
            db.challengesDao.upsertChallenge(
              BackupCodec.challengeFromMap(m),
              userId: dbUid,
              markDirty: false,
            );
          } catch (e, st) {
            recordSkipped(SyncEntityType.weeklyChallenge);
            developer.log(
              'Skipping malformed cloud weekly_challenge doc',
              name: 'FirestoreUserHydrator',
              error: e,
              stackTrace: st,
            );
          }
        }
      }

      final deletedRecipes =
          pendingDeletes[SyncEntityType.customRecipe] ?? const {};
      final dirtyRecipes =
          dirtyEntities[SyncEntityType.customRecipe] ?? const {};
      for (final m in snapshot.customRecipes) {
        if (m['id'] is String && m['name'] is String) {
          final id = m['id'] as String;
          if (deletedRecipes.contains(id) || dirtyRecipes.contains(id)) {
            continue;
          }
          try {
            final recipe = BackupCodec.recipeFromMap(m);
            final remappedIngredients = recipe.ingredients
                .map(
                  (ing) => ing.copyWith(
                    foodId: remappedFoodIds[ing.foodId] ?? ing.foodId,
                  ),
                )
                .toList(growable: false);
            db.recipesDao.upsertRecipe(
              recipe.copyWith(ingredients: remappedIngredients),
              userId: dbUid,
              manageTransaction: false,
              markDirty: false,
            );
          } catch (e, st) {
            recordSkipped(SyncEntityType.customRecipe);
            developer.log(
              'Skipping malformed cloud custom_recipe doc',
              name: 'FirestoreUserHydrator',
              error: e,
              stackTrace: st,
            );
          }
        }
      }

      final deletedRepeatItems =
          pendingDeletes[SyncEntityType.repeatItem] ?? const {};
      final dirtyRepeatItems =
          dirtyEntities[SyncEntityType.repeatItem] ?? const {};
      for (final m in snapshot.repeatItems) {
        if (m['id'] is String && m['food_name'] is String) {
          final id = m['id'] as String;
          if (deletedRepeatItems.contains(id) ||
              dirtyRepeatItems.contains(id)) {
            continue;
          }
          try {
            final item = BackupCodec.repeatItemFromMap(m);
            final mappedFoodId = remappedFoodIds[item.foodId];
            db.diaryToolsDao.upsertRepeatItem(
              mappedFoodId != null ? item.copyWith(foodId: mappedFoodId) : item,
              userId: dbUid,
              markDirty: false,
            );
          } catch (e, st) {
            recordSkipped(SyncEntityType.repeatItem);
            developer.log(
              'Skipping malformed cloud repeat_item doc',
              name: 'FirestoreUserHydrator',
              error: e,
              stackTrace: st,
            );
          }
        }
      }

      final deletedMicroGoals =
          pendingDeletes[SyncEntityType.microGoal] ?? const {};
      final dirtyMicroGoals =
          dirtyEntities[SyncEntityType.microGoal] ?? const {};
      for (final m in snapshot.microGoals) {
        final nid = (m['nutrientId'] as num?)?.toInt();
        final target = (m['target'] as num?)?.toDouble();
        if (nid != null &&
            nid > 0 &&
            target != null &&
            target.isFinite &&
            target > 0 &&
            target <= 100000) {
          if (deletedMicroGoals.contains('$nid') ||
              dirtyMicroGoals.contains('$nid')) {
            continue;
          }
          db.diaryToolsDao.setCustomMicroGoal(
            nid,
            target,
            userId: dbUid,
            markDirty: false,
          );
        }
      }

      db.rawDb.execute('COMMIT;');
    } catch (_) {
      try {
        db.rawDb.execute('ROLLBACK;');
      } catch (rbErr, rbSt) {
        developer.log(
          'ROLLBACK failed during applyCloudSnapshotToDatabase',
          name: 'FirestoreUserHydrator',
          error: rbErr,
          stackTrace: rbSt,
        );
      }
      rethrow;
    }

    if (skippedCounts.isNotEmpty) {
      final totalSkipped = skippedCounts.values.fold<int>(0, (a, b) => a + b);
      CrashlyticsTelemetry.recordNonFatal(
        StateError('hydration_skipped_malformed_docs:$totalSkipped'),
        StackTrace.current,
        reason: 'Skipped malformed cloud documents during hydration',
        keys: {
          'total_skipped': totalSkipped,
          'counts': skippedCounts.entries
              .map((e) => '${e.key}=${e.value}')
              .join(','),
        },
      );
    }
  }

  static Map<int, int> _hydrateCustomFoods(
    AppDatabase db,
    List<Map<String, dynamic>> rawFoods, {
    required String userId,
    Set<String> deletedCustomFoodIds = const {},
    Set<String> dirtyCustomFoodIds = const {},
    void Function()? onSkipped,
  }) {
    const minSafeCustomId = -1000000000;
    // Scan ALL negative food IDs globally (foods.id is a shared PRIMARY KEY
    // across tenants) so hydrating Alice never collides with Bob's row at id = -2.
    final allCustomRows = db.rawDb.select(
      'SELECT id, uuid, created_by_user_id FROM foods WHERE id < 0;',
    );
    final existingIdByUuid = <String, int>{};
    final existingOwnerById = <int, String?>{};
    final existingUuidById = <int, String>{};
    var nextSafeNegativeId = -1;
    for (final row in allCustomRows) {
      final id = row['id'] as int;
      final uuid = row['uuid'] as String? ?? '';
      final owner = row['created_by_user_id'] as String?;
      existingOwnerById[id] = owner;
      existingUuidById[id] = uuid;
      if (uuid.isNotEmpty && (owner == null || owner == userId)) {
        existingIdByUuid[uuid] = id;
      }
      if (id >= minSafeCustomId && id <= nextSafeNegativeId) {
        nextSafeNegativeId = id - 1;
      }
    }

    final parsedEntries =
        <({FoodItem food, List<PortionUnit> units, bool hasPortionUnits})>[];
    for (final m in rawFoods) {
      if (m['id'] is num) {
        try {
          final cf = BackupCodec.foodFromMap(m);
          final candidateDocId = SyncEntityType.customFoodDocId(
            id: cf.id,
            uuid: cf.uuid,
          );
          if (deletedCustomFoodIds.contains(candidateDocId) ||
              deletedCustomFoodIds.contains('${cf.id}') ||
              dirtyCustomFoodIds.contains(candidateDocId) ||
              dirtyCustomFoodIds.contains('${cf.id}')) {
            continue;
          }
          final units = <PortionUnit>[];
          final rawUnits = m['portionUnits'];
          final hasPortionUnits = rawUnits is List;
          if (rawUnits is List) {
            for (final item in rawUnits.take(20)) {
              if (item is! Map) continue;
              final unitName = item['unitName'];
              final gramWeight = item['gramWeight'];
              if (unitName is String &&
                  unitName.trim().isNotEmpty &&
                  unitName.trim().length <= 64 &&
                  gramWeight is num &&
                  gramWeight.isFinite &&
                  gramWeight > 0 &&
                  gramWeight <= 50000) {
                units.add(
                  PortionUnit(
                    id: 0,
                    foodId: cf.id,
                    unitName: unitName.trim(),
                    gramWeight: gramWeight.toDouble(),
                    isDefault: item['isDefault'] == true,
                  ),
                );
              }
            }
          }
          parsedEntries.add((
            food: cf,
            units: units,
            hasPortionUnits: hasPortionUnits,
          ));
          if (cf.id < 0 &&
              cf.id >= minSafeCustomId &&
              cf.id <= nextSafeNegativeId) {
            nextSafeNegativeId = cf.id - 1;
          }
        } catch (e, st) {
          onSkipped?.call();
          developer.log(
            'Skipping malformed cloud custom_food doc',
            name: 'FirestoreUserHydrator',
            error: e,
            stackTrace: st,
          );
        }
      }
    }

    final remappedFoodIds = <int, int>{};
    final usedUuids = <String>{};
    for (final entry in parsedEntries) {
      try {
        final cf = entry.food;
        final trimmedUuid = cf.uuid.trim();
        final baseUuid = trimmedUuid.isNotEmpty
            ? (trimmedUuid.length > 200
                  ? trimmedUuid.substring(0, 200)
                  : trimmedUuid)
            : 'custom_cloud_${cf.id.abs()}';
        final scopedUuid =
            'custom_u_${_fnv1aHex(userId)}_${_fnv1aHex(baseUuid)}';
        final existingIdForUuid =
            existingIdByUuid[baseUuid] ?? existingIdByUuid[scopedUuid];
        final existingOwner = existingOwnerById[cf.id];
        final collidesWithOtherRow =
            existingUuidById.containsKey(cf.id) &&
            (existingUuidById[cf.id] != baseUuid &&
                    existingUuidById[cf.id] != scopedUuid ||
                (existingOwner != null && existingOwner != userId));
        final int assignedId;
        if (existingIdForUuid != null) {
          assignedId = existingIdForUuid;
        } else if (cf.id >= 0 ||
            cf.id < minSafeCustomId ||
            collidesWithOtherRow) {
          assignedId = nextSafeNegativeId--;
        } else {
          assignedId = cf.id;
        }
        if (assignedId != cf.id) {
          remappedFoodIds[cf.id] = assignedId;
        }
        String safeUuid = scopedUuid;
        final uuidLookup = db.rawDb.prepare(
          'SELECT id, created_by_user_id FROM foods WHERE uuid = ? LIMIT 1;',
        );
        try {
          bool isAvailable(String candidate) {
            if (usedUuids.contains(candidate)) return false;
            final rows = uuidLookup.select([candidate]);
            if (rows.isEmpty) return true;
            final rowId = (rows.first['id'] as num?)?.toInt();
            final rowOwner = rows.first['created_by_user_id'] as String?;
            return rowId == assignedId &&
                rowId != null &&
                rowId < 0 &&
                (rowOwner == null || rowOwner == userId);
          }

          if (isAvailable(baseUuid)) {
            safeUuid = baseUuid;
          } else if (isAvailable(scopedUuid)) {
            safeUuid = scopedUuid;
          } else {
            var n = 1;
            while (!isAvailable('${scopedUuid}_$n')) {
              n++;
            }
            safeUuid = '${scopedUuid}_$n';
          }
        } finally {
          uuidLookup.close();
        }
        usedUuids.add(safeUuid);
        existingIdByUuid[safeUuid] = assignedId;
        existingUuidById[assignedId] = safeUuid;
        existingOwnerById[assignedId] = userId;
        db.foodDao.insertFood(
          FoodItem(
            id: assignedId,
            uuid: safeUuid,
            name: cf.name,
            category: cf.category,
            region: cf.region,
            caloriesPer100g: cf.caloriesPer100g,
            proteinPer100g: cf.proteinPer100g,
            carbsPer100g: cf.carbsPer100g,
            fatPer100g: cf.fatPer100g,
            fiberPer100g: cf.fiberPer100g,
            iconSvg: cf.iconSvg,
            source: cf.source,
            aliases: cf.aliases,
            isVerified: false,
            dietTags: cf.dietTags,
            allergenTags: cf.allergenTags,
            tagsVerified: 0,
            isSingleIngredient: cf.isSingleIngredient == 1 ? 1 : 0,
          ),
          userId: userId,
          markDirty: false,
        );
        if (entry.hasPortionUnits) {
          final delStmt = db.rawDb.prepare(
            'DELETE FROM portion_units WHERE food_id = ?;',
          );
          try {
            delStmt.execute([assignedId]);
          } finally {
            delStmt.close();
          }
          for (final u in entry.units) {
            db.foodDao.insertPortionUnit(
              PortionUnit(
                id: 0,
                foodId: assignedId,
                unitName: u.unitName,
                gramWeight: u.gramWeight,
                isDefault: u.isDefault,
              ),
            );
          }
        }
      } catch (e, st) {
        onSkipped?.call();
        developer.log(
          'Skipping custom_food that failed SQLite hydration',
          name: 'FirestoreUserHydrator',
          error: e,
          stackTrace: st,
        );
      }
    }
    return remappedFoodIds;
  }

  static void _hydrateRootData(
    AppDatabase db,
    Map<String, dynamic>? rootData,
    String dbUid, {
    Map<String, Set<String>> dirtyEntities = const {},
    void Function(String entityType)? onSkipped,
  }) {
    if (rootData == null) return;
    bool isRootDirty(String entityType) =>
        dirtyEntities[entityType]?.contains(SyncEntityType.rootSingletonId) ==
        true;
    final dirtyDayNotes = dirtyEntities[SyncEntityType.dayNote] ?? const {};

    final rawProfile = rootData['profile'];
    if (rawProfile is Map<String, dynamic> &&
        !isRootDirty(SyncEntityType.rootProfile)) {
      try {
        db.profileDao.saveUserProfile(
          BackupCodec.profileFromMap(rawProfile),
          userId: dbUid,
          markDirty: false,
        );
      } catch (e, st) {
        onSkipped?.call(SyncEntityType.rootProfile);
        developer.log(
          'Skipping malformed cloud profile payload',
          name: 'FirestoreUserHydrator',
          error: e,
          stackTrace: st,
        );
      }
    }

    final rawSettings = rootData['settings'];
    if (rawSettings is Map) {
      final settingsDirty = isRootDirty(SyncEntityType.rootSettings);
      final dateRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');
      rawSettings.forEach((k, v) {
        if (k is! String || v is! String) return;
        if (k.startsWith('day_note:')) {
          final dateKey = k.substring('day_note:'.length).trim();
          if (dateRe.hasMatch(dateKey) &&
              v.trim().isNotEmpty &&
              !dirtyDayNotes.contains(dateKey)) {
            final safeNote = v.trim().length > 4000
                ? v.trim().substring(0, 4000)
                : v.trim();
            db.diaryToolsDao.saveDayNote(
              dateKey,
              safeNote,
              userId: dbUid,
              markDirty: false,
            );
          }
          return;
        }
        if (k == 'active_coaching_program' &&
            isRootDirty(SyncEntityType.rootProgram)) {
          return;
        }
        if (k == 'onboarding_completed' &&
            isRootDirty(SyncEntityType.rootOnboarding)) {
          return;
        }
        if (!settingsDirty &&
            v.length <= BackupCodec.maxSettingValueLength &&
            BackupExportRepository.isRestorableSettingKey(k)) {
          db.settingsDao.setSetting(k, v, userId: dbUid, markDirty: false);
        }
      });
    }

    final onboardingCompleted = rootData['onboardingCompleted'];
    if (onboardingCompleted is bool &&
        !isRootDirty(SyncEntityType.rootOnboarding)) {
      db.settingsDao.setSetting(
        'onboarding_completed',
        onboardingCompleted ? 'true' : 'false',
        userId: dbUid,
        markDirty: false,
      );
    }

    final rawProgram = rootData['activeProgram'];
    if (rawProgram is Map<String, dynamic> &&
        !isRootDirty(SyncEntityType.rootProgram)) {
      try {
        db.saveCoachingProgram(
          WeeklyMacroProgram.fromJson(rawProgram),
          userId: dbUid,
          markDirty: false,
        );
      } catch (e, st) {
        onSkipped?.call(SyncEntityType.rootProgram);
        developer.log(
          'Skipping malformed cloud activeProgram payload',
          name: 'FirestoreUserHydrator',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  static void _hydrateDailyLogs(
    AppDatabase db,
    List<Map<String, dynamic>> dailyLogs,
    Map<int, int> remappedFoodIds,
    String dbUid, {
    Set<String> dirtyDays = const {},
    Map<String, Set<String>> dirtyEntities = const {},
    void Function(String entityType)? onSkipped,
  }) {
    final dirtyNotes = dirtyEntities[SyncEntityType.dayNote] ?? const {};
    final dirtySteps = dirtyEntities[SyncEntityType.daySteps] ?? const {};
    final dirtyFasting = dirtyEntities[SyncEntityType.dayFasting] ?? const {};
    final dirtyWorkouts = dirtyEntities[SyncEntityType.dayWorkouts] ?? const {};
    final stepEntries = <({String date, int steps, String stepSource})>[];
    final workouts = <WorkoutSession>[];

    for (final bucket in dailyLogs) {
      final dateStr = bucket['date'] as String?;
      if (dateStr == null || dateStr.isEmpty) continue;

      final rawFoodLogs = bucket['foodLogs'];
      if (rawFoodLogs is List) {
        // Merge remote food logs by sync_uuid (falling back to legacy composite
        // key for pre-v10 cloud docs) and suppress locally deleted tombstones
        // so offline deletes never resurrect on pull-before-push hydration.
        final existing = db.foodDao.getFoodLogsForDate(dateStr, userId: dbUid);
        final deletedUuids = db.foodDao.getDeletedFoodLogSyncUuidsForDate(
          dateStr,
          userId: dbUid,
        );
        final existingByUuid = <String, FoodLogEntry>{
          for (final e in existing)
            if (e.syncUuid != null && e.syncUuid!.isNotEmpty) e.syncUuid!: e,
        };
        final existingLegacyKeys = <String>{
          for (final e in existing)
            '${e.foodId}|${e.loggedAt.toUtc().toIso8601String()}|${e.gramWeight.toStringAsFixed(2)}',
        };
        for (final item in rawFoodLogs) {
          if (item is Map<String, dynamic>) {
            final FoodLogEntry entry;
            try {
              entry = BackupCodec.foodLogFromMap(item);
            } catch (e, st) {
              developer.log(
                'Skipping malformed cloud food_log entry for $dateStr',
                name: 'FirestoreUserHydrator',
                error: e,
                stackTrace: st,
              );
              continue;
            }
            final remapped = remappedFoodIds[entry.foodId];
            final effectiveEntry = remapped != null
                ? entry.copyWith(foodId: remapped)
                : entry;
            final uuid = effectiveEntry.syncUuid;
            if (uuid != null && uuid.isNotEmpty) {
              if (deletedUuids.contains(uuid)) continue;
              final localMatch = existingByUuid[uuid];
              if (localMatch != null) {
                final remoteUpdated = effectiveEntry.updatedAt;
                final localUpdated = localMatch.updatedAt;
                if (remoteUpdated != null &&
                    (localUpdated == null ||
                        remoteUpdated.isAfter(localUpdated)) &&
                    localMatch.id != null) {
                  db.foodDao.restoreFoodLog(
                    effectiveEntry.copyWith(id: localMatch.id),
                    userId: dbUid,
                  );
                }
                continue;
              }
              existingByUuid[uuid] = effectiveEntry;
              db.foodDao.insertFoodLog(effectiveEntry, userId: dbUid);
              continue;
            }
            final key =
                '${effectiveEntry.foodId}|${effectiveEntry.loggedAt.toUtc().toIso8601String()}|${effectiveEntry.gramWeight.toStringAsFixed(2)}';
            if (existingLegacyKeys.add(key)) {
              db.foodDao.insertFoodLog(effectiveEntry, userId: dbUid);
            }
          }
        }
      }

      final rawWaterLogs = bucket['waterLogs'];
      if (rawWaterLogs is List) {
        final bucketDate = DateTime.tryParse(dateStr);
        if (bucketDate != null) {
          // Merge remote water logs by sync_uuid (falling back to (loggedAt, amountMl))
          // so offline taps survive pull-before-push hydration without duplication.
          final existingWater = db.waterDao.getWaterEntriesForDate(
            bucketDate,
            userId: dbUid,
          );
          final deletedWaterUuids = db.waterDao.getDeletedWaterSyncUuidsForDate(
            dateStr,
            userId: dbUid,
          );
          final existingUuids = <String>{
            for (final w in existingWater)
              if (w.syncUuid != null && w.syncUuid!.isNotEmpty) w.syncUuid!,
          };
          final existingKeys = <String>{
            for (final w in existingWater)
              '${w.loggedAt.toUtc().toIso8601String()}|${w.amountMl}',
          };
          for (final item in rawWaterLogs) {
            if (item is Map<String, dynamic>) {
              final amount = (item['amount_ml'] as num?)?.round();
              if (amount == null || amount <= 0 || amount > 10000) continue;
              final loggedAt =
                  DateTime.tryParse(item['logged_at']?.toString() ?? '') ??
                  bucketDate;
              final remoteUuid =
                  item['sync_uuid'] is String &&
                      (item['sync_uuid'] as String).isNotEmpty
                  ? item['sync_uuid'] as String
                  : null;
              final remoteUpdated = item['updated_at'] != null
                  ? DateTime.tryParse(item['updated_at'].toString())
                  : null;
              if (remoteUuid != null) {
                if (deletedWaterUuids.contains(remoteUuid)) continue;
                if (!existingUuids.add(remoteUuid)) continue;
                db.waterDao.logWater(
                  amount,
                  date: bucketDate,
                  loggedAt: loggedAt,
                  userId: dbUid,
                  syncUuid: remoteUuid,
                  updatedAt: remoteUpdated,
                );
                continue;
              }
              final key = '${loggedAt.toUtc().toIso8601String()}|$amount';
              if (existingKeys.add(key)) {
                db.waterDao.logWater(
                  amount,
                  date: bucketDate,
                  loggedAt: loggedAt,
                  userId: dbUid,
                );
              }
            }
          }
        }
      }

      final dayComplete = bucket['dayComplete'];
      if (dayComplete is bool && !dirtyDays.contains(dateStr)) {
        db.expenditureDao.setDayComplete(
          dateStr,
          dayComplete,
          userId: dbUid,
          markDirty: false,
        );
      }

      if (!dirtyNotes.contains(dateStr)) {
        final dayNote = bucket['dayNote'];
        if (dayNote is String) {
          db.diaryToolsDao.saveDayNote(
            dateStr,
            dayNote.trim(),
            userId: dbUid,
            markDirty: false,
          );
        } else if (bucket.containsKey('dayNote')) {
          db.diaryToolsDao.saveDayNote(
            dateStr,
            '',
            userId: dbUid,
            markDirty: false,
          );
        }
      }

      final steps = bucket['steps'];
      if (steps is num && !dirtySteps.contains(dateStr)) {
        stepEntries.add((
          date: dateStr,
          steps: steps.toInt(),
          stepSource: (bucket['stepSource'] as String?) ?? 'cloud',
        ));
      }

      final rawFasts = bucket['fastingSessions'];
      if (rawFasts is List && !dirtyFasting.contains(dateStr)) {
        for (final item in rawFasts) {
          if (item is Map<String, dynamic> && item['id'] is String) {
            try {
              db.fastingDao.upsertFastingSession(
                BackupCodec.fastingSessionFromMap(item),
                userId: dbUid,
                markDirty: false,
              );
            } catch (e, st) {
              onSkipped?.call(SyncEntityType.dayFasting);
              developer.log(
                'Skipping malformed cloud fasting session for $dateStr',
                name: 'FirestoreUserHydrator',
                error: e,
                stackTrace: st,
              );
            }
          }
        }
      }

      final rawWorkouts = bucket['workouts'];
      if (rawWorkouts is List && !dirtyWorkouts.contains(dateStr)) {
        for (final item in rawWorkouts) {
          if (item is Map<String, dynamic>) {
            try {
              workouts.add(WorkoutSession.fromMap(item));
            } catch (e, st) {
              onSkipped?.call(SyncEntityType.dayWorkouts);
              developer.log(
                'Skipping malformed cloud workout entry for $dateStr',
                name: 'FirestoreUserHydrator',
                error: e,
                stackTrace: st,
              );
            }
          }
        }
      }
    }

    if (stepEntries.isNotEmpty) {
      db.biometricsDao.upsertDailyStepsBatch(
        stepEntries,
        userId: dbUid,
        manageTransaction: false,
        markDirty: false,
      );
    }
    if (workouts.isNotEmpty) {
      db.workoutDao.insertWorkoutSessions(
        workouts,
        userId: dbUid,
        manageTransaction: false,
        markDirty: false,
      );
    }
  }
}
