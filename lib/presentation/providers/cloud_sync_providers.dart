import 'dart:async';
import 'dart:developer' as developer;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/repositories/firestore_user_repository.dart';
import 'package:sique/data/services/crashlytics_telemetry.dart';
import 'package:sique/domain/models/body_measurement_entry.dart';
import 'package:sique/domain/models/food_models.dart';
import 'package:sique/domain/models/lifestyle_models.dart';
import 'package:sique/domain/models/macro_program.dart';
import 'package:sique/domain/models/recipe_models.dart';
import 'package:sique/domain/models/scale_weight_entry.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/presentation/providers/auth_providers.dart';
import 'package:sique/presentation/providers/core_providers.dart';
import 'package:sique/presentation/providers/user_provider_invalidation.dart';

/// Operational status for Cloud Firestore synchronization.
enum CloudSyncStatus { idle, syncing, synced, offline, error }

/// Immutable state for Cloud Firestore synchronization.
@immutable
class CloudSyncState {
  const CloudSyncState({
    this.status = CloudSyncStatus.idle,
    this.lastSyncedAt,
    this.errorMessage,
  });

  final CloudSyncStatus status;
  final DateTime? lastSyncedAt;
  final String? errorMessage;

  CloudSyncState copyWith({
    CloudSyncStatus? status,
    DateTime? lastSyncedAt,
    String? errorMessage,
    bool clearError = false,
  }) {
    return CloudSyncState(
      status: status ?? this.status,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CloudSyncState &&
          runtimeType == other.runtimeType &&
          status == other.status &&
          lastSyncedAt == other.lastSyncedAt &&
          errorMessage == other.errorMessage;

  @override
  int get hashCode => Object.hash(status, lastSyncedAt, errorMessage);
}

/// Provides [FirestoreUserRepository] when Firebase is initialized, or
/// [NoopUserCloudRepository] in headless unit/widget tests.
final userCloudRepositoryProvider = Provider<UserCloudRepository>((ref) {
  if (Firebase.apps.isEmpty) {
    return const NoopUserCloudRepository();
  }
  return FirestoreUserRepository();
});

/// Controller orchestrating Cloud Firestore hydration, manual sync, and
/// debounced write-through persistence for all user-scoped mutations.
class CloudSyncController extends Notifier<CloudSyncState> {
  late UserCloudRepository _cloudRepo;

  Timer? _rootDebounce;
  final Map<String, Timer> _dailyDebounces = {};
  final Map<String, Future<void>> _entityQueues = {};
  int _sessionEpoch = 0;
  Future<bool>? _activeSyncFuture;
  static const Duration _debounceDelay = Duration(milliseconds: 350);

  @override
  CloudSyncState build() {
    _cloudRepo = ref.watch(userCloudRepositoryProvider);
    ref.onDispose(() {
      _cancelPendingTimers();
      _entityQueues.clear();
    });
    return const CloudSyncState();
  }

  String? get _authenticatedUid {
    final auth = ref.read(authNotifierProvider);
    if (!auth.isAuthenticated ||
        auth.user.id.isEmpty ||
        auth.user.id == 'guest') {
      return null;
    }
    return auth.user.id;
  }

  void _cancelPendingTimers() {
    _rootDebounce?.cancel();
    _rootDebounce = null;
    for (final timer in _dailyDebounces.values) {
      timer.cancel();
    }
    _dailyDebounces.clear();
  }

  /// Resets sync state and cancels pending debounced writes (e.g. on sign-out).
  void resetState() {
    _sessionEpoch++;
    _activeSyncFuture = null;
    _cancelPendingTimers();
    _entityQueues.clear();
    if (ref.mounted) {
      state = const CloudSyncState();
    }
  }

  Future<void> _enqueueEntityWrite({
    required String uid,
    required String entityKey,
    required Future<void> Function(int epoch) op,
    bool verifyAuthState = true,
  }) {
    final epoch = _sessionEpoch;
    final namespacedKey = '$uid:$entityKey';
    final previous = _entityQueues[namespacedKey] ?? Future<void>.value();
    Future<void> run() async {
      if (!ref.mounted ||
          epoch != _sessionEpoch ||
          (verifyAuthState && _authenticatedUid != uid)) {
        return;
      }
      await op(epoch);
    }

    final current = previous.then((_) => run(), onError: (_) => run());
    _entityQueues[namespacedKey] = current;
    current.whenComplete(() {
      if (identical(_entityQueues[namespacedKey], current)) {
        _entityQueues.remove(namespacedKey);
      }
    });
    return current;
  }

  Future<void> _replayPendingDeletes(String uid, AppDatabase db) async {
    final pending = db.getPendingSyncDeletes(userId: uid);
    for (final row in pending) {
      await _enqueueEntityWrite(
        uid: uid,
        entityKey: '${row.entityType}:${row.entityId}',
        verifyAuthState: false,
        op: (_) async {
          final stillPending =
              db
                  .getPendingSyncDeleteMap(userId: uid)[row.entityType]
                  ?.contains(row.entityId) ??
              false;
          if (!stillPending) return;
          try {
            switch (row.entityType) {
              case 'weight_log':
                await _cloudRepo.deleteWeightLog(
                  uid: uid,
                  dateStr: row.entityId,
                );
              case 'body_measurement':
                await _cloudRepo.deleteBodyMeasurement(
                  uid: uid,
                  id: row.entityId,
                );
              case 'check_in':
                await _cloudRepo.deleteCheckIn(uid: uid, id: row.entityId);
              case 'weekly_challenge':
                await _cloudRepo.deleteWeeklyChallenge(
                  uid: uid,
                  id: row.entityId,
                );
              case 'custom_recipe':
                await _cloudRepo.deleteCustomRecipe(uid: uid, id: row.entityId);
              case 'custom_food':
                await _cloudRepo.deleteCustomFood(
                  uid: uid,
                  docId: row.entityId,
                );
              case 'repeat_item':
                await _cloudRepo.deleteRepeatItem(uid: uid, id: row.entityId);
              case 'micro_goal':
                final nid = int.tryParse(row.entityId);
                if (nid != null && nid > 0) {
                  await _cloudRepo.deleteMicroGoal(uid: uid, nutrientId: nid);
                }
              default:
                break;
            }
            db.clearPendingSyncDelete(
              entityType: row.entityType,
              entityId: row.entityId,
              userId: uid,
            );
          } on FirebaseException catch (e) {
            if (e.code == 'not-found') {
              db.clearPendingSyncDelete(
                entityType: row.entityType,
                entityId: row.entityId,
                userId: uid,
              );
            } else {
              developer.log(
                'Retaining pending delete ${row.entityType}/${row.entityId}: ${e.code}',
                name: 'CloudSyncController',
              );
            }
          } catch (e, st) {
            developer.log(
              'Retaining pending delete ${row.entityType}/${row.entityId}',
              name: 'CloudSyncController',
              error: e,
              stackTrace: st,
            );
          }
        },
      );
    }
  }

  /// Pushes local cache directly for [uid] without re-hydrating from cloud.
  /// Used right after guest-to-Google migration so migrated records upload
  /// immediately without double-fetching all 10 Firestore collections.
  Future<bool> pushLocalCacheForUser(String uid) async {
    if (uid.isEmpty || uid == 'guest') return false;
    final epoch = _sessionEpoch;
    try {
      final db = ref.read(databaseProvider);
      await _replayPendingDeletes(uid, db);
      if (!ref.mounted || epoch != _sessionEpoch) return false;
      final dirtyDaysSnapshot = db.getDirtyDayRevisions(userId: uid);
      final dirtyEntitiesSnapshot = db.getPendingDirtyEntityRevisions(
        userId: uid,
      );
      await _cloudRepo.pushAllFromLocalCache(uid: uid, db: db);
      if (!ref.mounted || epoch != _sessionEpoch) return false;
      db.clearDirtyDaysUpToSnapshot(dirtyDaysSnapshot, userId: uid);
      db.clearDirtyEntitiesUpToSnapshot(dirtyEntitiesSnapshot, userId: uid);
      _markSynced();
      return true;
    } catch (e, st) {
      if (!ref.mounted || epoch != _sessionEpoch) return false;
      _handleSyncError('pushLocalCacheForUser', e, st);
      return false;
    }
  }

  /// Hydrates local SQLite cache from Firestore on sign-in / session restore,
  /// then invalidates all user-scoped providers so UI reflects cloud state.
  Future<void> hydrateForSignIn(String uid) async {
    if (uid.isEmpty || uid == 'guest') return;
    final epoch = _sessionEpoch;
    if (ref.mounted) {
      state = state.copyWith(status: CloudSyncStatus.syncing, clearError: true);
    }
    try {
      final db = ref.read(databaseProvider);
      await _replayPendingDeletes(uid, db);
      if (!ref.mounted || epoch != _sessionEpoch) return;
      await _cloudRepo.hydrateLocalCache(uid: uid, db: db);
      if (!ref.mounted || epoch != _sessionEpoch) return;
      _invalidateHydratedProviders();
      if (ref.mounted) {
        state = state.copyWith(
          status: CloudSyncStatus.synced,
          lastSyncedAt: ref.read(clockProvider)(),
          clearError: true,
        );
      }
    } catch (e, st) {
      if (!ref.mounted || epoch != _sessionEpoch) return;
      _handleSyncError('hydrateForSignIn', e, st);
    }
  }

  /// Manually pushes local cache and hydrates remote changes for the active user.
  /// Coalesces concurrent calls via [_activeSyncFuture].
  Future<bool> syncNow() {
    final inFlight = _activeSyncFuture;
    if (inFlight != null) return inFlight;
    final future = _executeSyncNow();
    _activeSyncFuture = future;
    future.whenComplete(() {
      if (identical(_activeSyncFuture, future)) {
        _activeSyncFuture = null;
      }
    });
    return future;
  }

  Future<bool> _executeSyncNow() async {
    final uid = _authenticatedUid;
    if (uid == null) return false;
    _cancelPendingTimers();
    final epoch = _sessionEpoch;
    if (ref.mounted) {
      state = state.copyWith(status: CloudSyncStatus.syncing, clearError: true);
    }
    try {
      final inFlightQueues = _entityQueues.values.toList(growable: false);
      if (inFlightQueues.isNotEmpty) {
        await Future.wait(
          inFlightQueues.map((f) => f.catchError((Object _) {})),
        );
      }
      if (!ref.mounted || epoch != _sessionEpoch || _authenticatedUid != uid) {
        return false;
      }
      final db = ref.read(databaseProvider);
      // Replay queued offline deletes BEFORE pulling remote state so deleted
      // records cannot resurrect on multi-device sync.
      await _replayPendingDeletes(uid, db);
      if (!ref.mounted || epoch != _sessionEpoch || _authenticatedUid != uid) {
        return false;
      }
      await _cloudRepo.hydrateLocalCache(uid: uid, db: db);
      if (!ref.mounted || epoch != _sessionEpoch || _authenticatedUid != uid) {
        return false;
      }
      final dirtyDaysSnapshot = db.getDirtyDayRevisions(userId: uid);
      final dirtyEntitiesSnapshot = db.getPendingDirtyEntityRevisions(
        userId: uid,
      );
      await _cloudRepo.pushAllFromLocalCache(uid: uid, db: db);
      if (!ref.mounted || epoch != _sessionEpoch || _authenticatedUid != uid) {
        return false;
      }
      db.clearDirtyDaysUpToSnapshot(dirtyDaysSnapshot, userId: uid);
      db.clearDirtyEntitiesUpToSnapshot(dirtyEntitiesSnapshot, userId: uid);
      _invalidateHydratedProviders();
      if (ref.mounted) {
        state = state.copyWith(
          status: CloudSyncStatus.synced,
          lastSyncedAt: ref.read(clockProvider)(),
          clearError: true,
        );
      }
      return true;
    } catch (e, st) {
      if (!ref.mounted || epoch != _sessionEpoch) return false;
      _handleSyncError('syncNow', e, st);
      return false;
    }
  }

  /// Debounced write-through for root `users/{uid}` state (profile, settings, program).
  void syncRootState() {
    final uid = _authenticatedUid;
    if (uid == null) return;
    final epoch = _sessionEpoch;
    _rootDebounce?.cancel();
    _rootDebounce = Timer(_debounceDelay, () {
      unawaited(_pushRootNow(uid, epoch));
    });
  }

  Future<void> _pushRootNow(String uid, int epoch) {
    return _enqueueEntityWrite(
      uid: uid,
      entityKey: 'root',
      op: (_) => _executePushRoot(uid, epoch),
    );
  }

  Future<void> _executePushRoot(String uid, int epoch) async {
    if (!ref.mounted || epoch != _sessionEpoch || _authenticatedUid != uid) {
      return;
    }
    try {
      final db = ref.read(databaseProvider);
      final profile = db.getUserProfile();
      final settings = db.getAllSettings();
      final activeProgram = db.getCoachingProgram();
      final rootRevisions = db.getPendingDirtyEntityRevisions(userId: uid);
      await _cloudRepo.pushRootState(
        uid: uid,
        profile: profile,
        settings: settings,
        activeProgram: activeProgram,
        onboardingCompleted: settings['onboarding_completed'] == 'true',
      );
      if (ref.mounted && epoch == _sessionEpoch) {
        void clearRootKeyIfSnapshotted(String entityType) {
          final rev =
              rootRevisions[SyncEntityType.snapshotKey(
                entityType,
                SyncEntityType.rootSingletonId,
              )];
          if (rev != null) {
            db.clearDirtyEntityIfRevision(
              entityType,
              SyncEntityType.rootSingletonId,
              rev,
              userId: uid,
            );
          }
        }

        if (profile != null) {
          clearRootKeyIfSnapshotted(SyncEntityType.rootProfile);
        }
        clearRootKeyIfSnapshotted(SyncEntityType.rootSettings);
        clearRootKeyIfSnapshotted(SyncEntityType.rootOnboarding);
        if (activeProgram != null) {
          clearRootKeyIfSnapshotted(SyncEntityType.rootProgram);
        }
        _markSynced();
      }
    } catch (e, st) {
      if (!ref.mounted || epoch != _sessionEpoch) return;
      _handleSyncError('syncRootState', e, st);
    }
  }

  /// Debounced write-through for `users/{uid}/daily_logs/{dateStr}`.
  void syncDailyBucket(String dateStr) {
    final uid = _authenticatedUid;
    if (uid == null || dateStr.isEmpty) return;
    final epoch = _sessionEpoch;
    _dailyDebounces[dateStr]?.cancel();
    _dailyDebounces[dateStr] = Timer(_debounceDelay, () {
      _dailyDebounces.remove(dateStr);
      unawaited(_pushDailyBucketNow(uid, dateStr, epoch));
    });
  }

  Future<void> _pushDailyBucketNow(String uid, String dateStr, int epoch) {
    return _enqueueEntityWrite(
      uid: uid,
      entityKey: 'daily:$dateStr',
      op: (_) => _executePushDailyBucket(uid, dateStr, epoch),
    );
  }

  Future<void> _executePushDailyBucket(
    String uid,
    String dateStr,
    int epoch,
  ) async {
    if (!ref.mounted || epoch != _sessionEpoch || _authenticatedUid != uid) {
      return;
    }
    try {
      final db = ref.read(databaseProvider);
      final foodLogs = db.getFoodLogsForDate(dateStr);
      final parsedDate = DateTime.tryParse(dateStr);
      final waterLogs = parsedDate != null
          ? db.waterDao.getWaterEntriesForDate(parsedDate)
          : const <WaterLog>[];
      final dayComplete = db.expenditureDao.getDayCompletions(
        startDate: dateStr,
        endDate: dateStr,
      )[dateStr];
      final dayNote = db.diaryToolsDao.getDayNote(dateStr);
      final bioList = db.biometricsDao.getStepsRange(dateStr, dateStr);
      final bio = bioList.isNotEmpty ? bioList.first : null;
      final fasts = db.fastingDao.getFastsForDate(dateStr);
      final dirtyDaysSnap = db.getDirtyDayRevisions(userId: uid);
      final dirtyEntitySnap = db.getPendingDirtyEntityRevisions(userId: uid);
      final workoutsRev =
          dirtyEntitySnap[SyncEntityType.snapshotKey(
            SyncEntityType.dayWorkouts,
            dateStr,
          )];
      final workouts = workoutsRev != null
          ? db.workoutDao.getWorkoutSessionsInRange(
              DateTime.parse('${dateStr}T00:00:00'),
              DateTime.parse('${dateStr}T23:59:59.999'),
              userId: uid,
            )
          : null;
      // Only include `workouts` when locally dirty so merge:true never wipes
      // historical remote workout records when logging a meal or glass of water.
      await _cloudRepo.pushDailyBucket(
        uid: uid,
        dateStr: dateStr,
        foodLogs: foodLogs,
        waterLogs: waterLogs,
        dayComplete: dayComplete,
        dayNote: dayNote,
        steps: bio?.steps,
        stepSource: bio?.stepSource,
        fastingSessions: fasts,
        workouts: workouts,
      );
      if (ref.mounted && epoch == _sessionEpoch) {
        final dayRev = dirtyDaysSnap[dateStr];
        if (dayRev != null) {
          db.clearDirtyDay(dateStr, userId: uid, maxRevision: dayRev);
        }
        for (final fieldType in const [
          SyncEntityType.dayNote,
          SyncEntityType.daySteps,
          SyncEntityType.dayFasting,
          SyncEntityType.dayWorkouts,
        ]) {
          final rev =
              dirtyEntitySnap[SyncEntityType.snapshotKey(fieldType, dateStr)];
          if (rev != null) {
            db.clearDirtyEntityIfRevision(fieldType, dateStr, rev, userId: uid);
          }
        }
        _markSynced();
      }
    } catch (e, st) {
      if (!ref.mounted || epoch != _sessionEpoch) return;
      _handleSyncError('syncDailyBucket($dateStr)', e, st);
    }
  }

  void syncWeightLog(ScaleWeightEntry entry) {
    final uid = _authenticatedUid;
    if (uid == null) return;
    final dateStr =
        '${entry.date.year.toString().padLeft(4, '0')}-${entry.date.month.toString().padLeft(2, '0')}-${entry.date.day.toString().padLeft(2, '0')}';
    ref
        .read(databaseProvider)
        .clearPendingSyncDelete(
          entityType: SyncEntityType.weightLog,
          entityId: dateStr,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.weightLog}:$dateStr',
        op: (epoch) => _runWrite(
          'syncWeightLog',
          () => _cloudRepo.pushWeightLog(uid: uid, entry: entry),
          uid: uid,
          epoch: epoch,
          entityType: SyncEntityType.weightLog,
          entityId: dateStr,
        ),
      ),
    );
  }

  void deleteWeightLog(String dateStr) {
    final uid = _authenticatedUid;
    if (uid == null) return;
    ref
        .read(databaseProvider)
        .recordPendingSyncDelete(
          entityType: SyncEntityType.weightLog,
          entityId: dateStr,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.weightLog}:$dateStr',
        op: (epoch) => _runTrackedDelete(
          label: 'deleteWeightLog',
          uid: uid,
          entityType: SyncEntityType.weightLog,
          entityId: dateStr,
          epoch: epoch,
          action: () => _cloudRepo.deleteWeightLog(uid: uid, dateStr: dateStr),
        ),
      ),
    );
  }

  void syncBodyMeasurement(BodyMeasurementEntry entry) {
    final uid = _authenticatedUid;
    if (uid == null) return;
    ref
        .read(databaseProvider)
        .clearPendingSyncDelete(
          entityType: SyncEntityType.bodyMeasurement,
          entityId: entry.id,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.bodyMeasurement}:${entry.id}',
        op: (epoch) => _runWrite(
          'syncBodyMeasurement',
          () => _cloudRepo.pushBodyMeasurement(uid: uid, entry: entry),
          uid: uid,
          epoch: epoch,
          entityType: SyncEntityType.bodyMeasurement,
          entityId: entry.id,
        ),
      ),
    );
  }

  void deleteBodyMeasurement(String id) {
    final uid = _authenticatedUid;
    if (uid == null) return;
    ref
        .read(databaseProvider)
        .recordPendingSyncDelete(
          entityType: SyncEntityType.bodyMeasurement,
          entityId: id,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.bodyMeasurement}:$id',
        op: (epoch) => _runTrackedDelete(
          label: 'deleteBodyMeasurement',
          uid: uid,
          entityType: SyncEntityType.bodyMeasurement,
          entityId: id,
          epoch: epoch,
          action: () => _cloudRepo.deleteBodyMeasurement(uid: uid, id: id),
        ),
      ),
    );
  }

  void syncCheckIn(CoachingCheckIn checkIn) {
    final uid = _authenticatedUid;
    if (uid == null) return;
    ref
        .read(databaseProvider)
        .clearPendingSyncDelete(
          entityType: SyncEntityType.checkIn,
          entityId: checkIn.id,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.checkIn}:${checkIn.id}',
        op: (epoch) => _runWrite(
          'syncCheckIn',
          () => _cloudRepo.pushCheckIn(uid: uid, checkIn: checkIn),
          uid: uid,
          epoch: epoch,
          entityType: SyncEntityType.checkIn,
          entityId: checkIn.id,
        ),
      ),
    );
  }

  void deleteCheckIn(String id) {
    final uid = _authenticatedUid;
    if (uid == null || id.isEmpty) return;
    ref
        .read(databaseProvider)
        .recordPendingSyncDelete(
          entityType: SyncEntityType.checkIn,
          entityId: id,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.checkIn}:$id',
        op: (epoch) => _runTrackedDelete(
          label: 'deleteCheckIn',
          uid: uid,
          entityType: SyncEntityType.checkIn,
          entityId: id,
          epoch: epoch,
          action: () => _cloudRepo.deleteCheckIn(uid: uid, id: id),
        ),
      ),
    );
  }

  void syncWeeklyChallenge(WeeklyChallengeModel challenge) {
    final uid = _authenticatedUid;
    if (uid == null) return;
    ref
        .read(databaseProvider)
        .clearPendingSyncDelete(
          entityType: SyncEntityType.weeklyChallenge,
          entityId: challenge.id,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.weeklyChallenge}:${challenge.id}',
        op: (epoch) => _runWrite(
          'syncWeeklyChallenge',
          () => _cloudRepo.pushWeeklyChallenge(uid: uid, challenge: challenge),
          uid: uid,
          epoch: epoch,
          entityType: SyncEntityType.weeklyChallenge,
          entityId: challenge.id,
        ),
      ),
    );
  }

  void deleteWeeklyChallenge(String id) {
    final uid = _authenticatedUid;
    if (uid == null || id.isEmpty) return;
    ref
        .read(databaseProvider)
        .recordPendingSyncDelete(
          entityType: SyncEntityType.weeklyChallenge,
          entityId: id,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.weeklyChallenge}:$id',
        op: (epoch) => _runTrackedDelete(
          label: 'deleteWeeklyChallenge',
          uid: uid,
          entityType: SyncEntityType.weeklyChallenge,
          entityId: id,
          epoch: epoch,
          action: () => _cloudRepo.deleteWeeklyChallenge(uid: uid, id: id),
        ),
      ),
    );
  }

  void syncCustomRecipe(CustomRecipe recipe) {
    final uid = _authenticatedUid;
    if (uid == null) return;
    ref
        .read(databaseProvider)
        .clearPendingSyncDelete(
          entityType: SyncEntityType.customRecipe,
          entityId: recipe.id,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.customRecipe}:${recipe.id}',
        op: (epoch) => _runWrite(
          'syncCustomRecipe',
          () => _cloudRepo.pushCustomRecipe(uid: uid, recipe: recipe),
          uid: uid,
          epoch: epoch,
          entityType: SyncEntityType.customRecipe,
          entityId: recipe.id,
        ),
      ),
    );
  }

  void deleteCustomRecipe(String id) {
    final uid = _authenticatedUid;
    if (uid == null) return;
    ref
        .read(databaseProvider)
        .recordPendingSyncDelete(
          entityType: SyncEntityType.customRecipe,
          entityId: id,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.customRecipe}:$id',
        op: (epoch) => _runTrackedDelete(
          label: 'deleteCustomRecipe',
          uid: uid,
          entityType: SyncEntityType.customRecipe,
          entityId: id,
          epoch: epoch,
          action: () => _cloudRepo.deleteCustomRecipe(uid: uid, id: id),
        ),
      ),
    );
  }

  void syncCustomFood(FoodItem food) {
    final uid = _authenticatedUid;
    if (uid == null) return;
    final db = ref.read(databaseProvider);
    final docId = FirestoreUserRepository.customFoodDocId(food);
    final units = db.foodDao.getPortionUnitsForFood(food.id);
    db.clearPendingSyncDelete(
      entityType: SyncEntityType.customFood,
      entityId: docId,
      userId: uid,
    );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.customFood}:$docId',
        op: (epoch) => _runWrite(
          'syncCustomFood',
          () => _cloudRepo.pushCustomFood(
            uid: uid,
            food: food,
            portionUnits: units,
          ),
          uid: uid,
          epoch: epoch,
          entityType: SyncEntityType.customFood,
          entityId: docId,
        ),
      ),
    );
  }

  void deleteCustomFood(String docId) {
    final uid = _authenticatedUid;
    if (uid == null || docId.isEmpty) return;
    final normalized = docId.replaceAll('/', '_');
    ref
        .read(databaseProvider)
        .recordPendingSyncDelete(
          entityType: SyncEntityType.customFood,
          entityId: normalized,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.customFood}:$normalized',
        op: (epoch) => _runTrackedDelete(
          label: 'deleteCustomFood',
          uid: uid,
          entityType: SyncEntityType.customFood,
          entityId: normalized,
          epoch: epoch,
          action: () => _cloudRepo.deleteCustomFood(uid: uid, docId: docId),
        ),
      ),
    );
  }

  void syncRepeatItem(RepeatItemRecord item) {
    final uid = _authenticatedUid;
    if (uid == null) return;
    ref
        .read(databaseProvider)
        .clearPendingSyncDelete(
          entityType: SyncEntityType.repeatItem,
          entityId: item.id,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.repeatItem}:${item.id}',
        op: (epoch) => _runWrite(
          'syncRepeatItem',
          () => _cloudRepo.pushRepeatItem(uid: uid, item: item),
          uid: uid,
          epoch: epoch,
          entityType: SyncEntityType.repeatItem,
          entityId: item.id,
        ),
      ),
    );
  }

  void deleteRepeatItem(String id) {
    final uid = _authenticatedUid;
    if (uid == null || id.isEmpty) return;
    ref
        .read(databaseProvider)
        .recordPendingSyncDelete(
          entityType: SyncEntityType.repeatItem,
          entityId: id,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.repeatItem}:$id',
        op: (epoch) => _runTrackedDelete(
          label: 'deleteRepeatItem',
          uid: uid,
          entityType: SyncEntityType.repeatItem,
          entityId: id,
          epoch: epoch,
          action: () => _cloudRepo.deleteRepeatItem(uid: uid, id: id),
        ),
      ),
    );
  }

  void syncMicroGoal(int nutrientId, double target) {
    final uid = _authenticatedUid;
    if (uid == null) return;
    final idStr = '$nutrientId';
    ref
        .read(databaseProvider)
        .clearPendingSyncDelete(
          entityType: SyncEntityType.microGoal,
          entityId: idStr,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.microGoal}:$idStr',
        op: (epoch) => _runWrite(
          'syncMicroGoal',
          () => _cloudRepo.pushMicroGoal(
            uid: uid,
            nutrientId: nutrientId,
            target: target,
          ),
          uid: uid,
          epoch: epoch,
          entityType: SyncEntityType.microGoal,
          entityId: idStr,
        ),
      ),
    );
  }

  void deleteMicroGoal(int nutrientId) {
    final uid = _authenticatedUid;
    if (uid == null || nutrientId <= 0) return;
    final idStr = '$nutrientId';
    ref
        .read(databaseProvider)
        .recordPendingSyncDelete(
          entityType: SyncEntityType.microGoal,
          entityId: idStr,
          userId: uid,
        );
    unawaited(
      _enqueueEntityWrite(
        uid: uid,
        entityKey: '${SyncEntityType.microGoal}:$idStr',
        op: (epoch) => _runTrackedDelete(
          label: 'deleteMicroGoal',
          uid: uid,
          entityType: SyncEntityType.microGoal,
          entityId: idStr,
          epoch: epoch,
          action: () =>
              _cloudRepo.deleteMicroGoal(uid: uid, nutrientId: nutrientId),
        ),
      ),
    );
  }

  Future<void> _runTrackedDelete({
    required String label,
    required String uid,
    required String entityType,
    required String entityId,
    required Future<void> Function() action,
    int? epoch,
  }) async {
    final db = ref.read(databaseProvider);
    final stillPending =
        db
            .getPendingSyncDeleteMap(userId: uid)[entityType]
            ?.contains(entityId) ??
        false;
    if (!stillPending) return;
    final dirtyRev = db.getPendingDirtyEntityRevisions(
      userId: uid,
    )[SyncEntityType.snapshotKey(entityType, entityId)];
    final activeEpoch = epoch ?? _sessionEpoch;
    try {
      await action();
      final stillPendingAfter =
          db
              .getPendingSyncDeleteMap(userId: uid)[entityType]
              ?.contains(entityId) ??
          false;
      if (stillPendingAfter) {
        db.clearPendingSyncDelete(
          entityType: entityType,
          entityId: entityId,
          userId: uid,
        );
        if (dirtyRev != null) {
          db.clearDirtyEntityIfRevision(
            entityType,
            entityId,
            dirtyRev,
            userId: uid,
          );
        }
      }
      if (!ref.mounted || activeEpoch != _sessionEpoch) return;
      _markSynced();
    } on FirebaseException catch (e, st) {
      if (e.code == 'not-found') {
        final stillPendingAfter =
            db
                .getPendingSyncDeleteMap(userId: uid)[entityType]
                ?.contains(entityId) ??
            false;
        if (stillPendingAfter) {
          db.clearPendingSyncDelete(
            entityType: entityType,
            entityId: entityId,
            userId: uid,
          );
          if (dirtyRev != null) {
            db.clearDirtyEntityIfRevision(
              entityType,
              entityId,
              dirtyRev,
              userId: uid,
            );
          }
        }
        if (!ref.mounted || activeEpoch != _sessionEpoch) return;
        _markSynced();
        return;
      }
      if (!ref.mounted || activeEpoch != _sessionEpoch) return;
      _handleSyncError(label, e, st);
    } catch (e, st) {
      if (!ref.mounted || activeEpoch != _sessionEpoch) return;
      _handleSyncError(label, e, st);
    }
  }

  /// Pushes the entire local SQLite cache to Firestore (e.g. after backup restore).
  ///
  /// Chains behind any active `_activeSyncFuture` instead of dropping the push
  /// so post-restore local data is always uploaded.
  void syncAll() {
    final uid = _authenticatedUid;
    if (uid == null) return;
    _cancelPendingTimers();
    final epoch = _sessionEpoch;
    final prev = _activeSyncFuture;
    final Future<bool> next = (prev ?? Future<bool>.value(true)).then<bool>((
      _,
    ) {
      if (!ref.mounted || epoch != _sessionEpoch || _authenticatedUid != uid) {
        return Future<bool>.value(false);
      }
      return pushLocalCacheForUser(uid);
    });
    _activeSyncFuture = next;
    next.whenComplete(() {
      if (identical(_activeSyncFuture, next)) {
        _activeSyncFuture = null;
      }
    });
    unawaited(next);
  }

  Future<void> _runWrite(
    String label,
    Future<void> Function() action, {
    String? uid,
    int? epoch,
    String? entityType,
    String? entityId,
  }) async {
    final activeEpoch = epoch ?? _sessionEpoch;
    final activeUid = uid ?? _authenticatedUid;
    final db = ref.read(databaseProvider);
    final int? snapRev =
        (activeUid != null && entityType != null && entityId != null)
        ? db.getPendingDirtyEntityRevisions(
            userId: activeUid,
          )[SyncEntityType.snapshotKey(entityType, entityId)]
        : null;
    try {
      await action();
      if (!ref.mounted || activeEpoch != _sessionEpoch) return;
      if (activeUid != null &&
          entityType != null &&
          entityId != null &&
          snapRev != null) {
        db.clearDirtyEntityIfRevision(
          entityType,
          entityId,
          snapRev,
          userId: activeUid,
        );
      }
      _markSynced();
    } catch (e, st) {
      if (!ref.mounted || activeEpoch != _sessionEpoch) return;
      _handleSyncError(label, e, st);
    }
  }

  void _markSynced() {
    if (!ref.mounted) return;
    state = state.copyWith(
      status: CloudSyncStatus.synced,
      lastSyncedAt: ref.read(clockProvider)(),
      clearError: true,
    );
  }

  void _handleSyncError(String op, Object e, StackTrace st) {
    developer.log(
      'Cloud sync failed during $op',
      name: 'CloudSyncController',
      error: e,
      stackTrace: st,
    );
    if (!ref.mounted) return;
    if (e is FirebaseException &&
        (e.code == 'unavailable' || e.code == 'deadline-exceeded')) {
      state = state.copyWith(
        status: CloudSyncStatus.offline,
        errorMessage: 'Offline — saved on device. Syncs when you reconnect.',
      );
      return;
    }
    final code = e is FirebaseException ? e.code : e.runtimeType.toString();
    CrashlyticsTelemetry.recordNonFatal(
      e,
      st,
      reason: 'cloud_sync:$op',
      keys: {'sync_op': op, 'firebase_code': code},
    );
    final friendlyMessage =
        (e is FirebaseException &&
            (e.code == 'permission-denied' || e.code == 'unauthenticated'))
        ? 'Sign in again to resume cloud sync'
        : 'Cloud sync paused — will retry automatically';
    state = state.copyWith(
      status: CloudSyncStatus.error,
      errorMessage: friendlyMessage,
    );
  }

  void _invalidateHydratedProviders() => invalidateAllUserDataProviders(ref);
}

/// Riverpod provider for Cloud Firestore synchronization state & controller.
final cloudSyncStateProvider =
    NotifierProvider<CloudSyncController, CloudSyncState>(
      CloudSyncController.new,
    );
