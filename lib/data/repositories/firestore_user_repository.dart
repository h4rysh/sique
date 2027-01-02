import 'dart:developer' as developer;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/repositories/backup_export_repository.dart';
import 'package:sique/data/repositories/firestore_user_hydrator.dart';
import 'package:sique/data/utils/backup_codec.dart';
import 'package:sique/domain/models/body_measurement_entry.dart';
import 'package:sique/domain/models/food_models.dart';
import 'package:sique/domain/models/lifestyle_models.dart';
import 'package:sique/domain/models/macro_program.dart';
import 'package:sique/domain/models/recipe_models.dart';
import 'package:sique/domain/models/scale_weight_entry.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/domain/models/workout_session.dart';

export 'package:sique/data/repositories/firestore_user_hydrator.dart'
    show CloudUserSnapshot, FirestoreUserHydrator;

/// Cloud persistence contract for Sique user data under `users/{uid}/...`.
abstract class UserCloudRepository {
  Future<void> pushRootState({
    required String uid,
    required UserProfile? profile,
    required Map<String, String> settings,
    required WeeklyMacroProgram? activeProgram,
    required bool onboardingCompleted,
  });

  Future<void> pushDailyBucket({
    required String uid,
    required String dateStr,
    required List<FoodLogEntry> foodLogs,
    List<WaterLog> waterLogs = const [],
    required bool? dayComplete,
    required String? dayNote,
    required int? steps,
    required String? stepSource,
    required List<FastingSession> fastingSessions,
    List<WorkoutSession>? workouts,
  });

  Future<void> pushWeightLog({
    required String uid,
    required ScaleWeightEntry entry,
  });

  Future<void> deleteWeightLog({required String uid, required String dateStr});

  Future<void> pushBodyMeasurement({
    required String uid,
    required BodyMeasurementEntry entry,
  });

  Future<void> deleteBodyMeasurement({required String uid, required String id});

  Future<void> pushCheckIn({
    required String uid,
    required CoachingCheckIn checkIn,
  });

  Future<void> deleteCheckIn({required String uid, required String id});

  Future<void> pushWeeklyChallenge({
    required String uid,
    required WeeklyChallengeModel challenge,
  });

  Future<void> deleteWeeklyChallenge({required String uid, required String id});

  Future<void> pushCustomRecipe({
    required String uid,
    required CustomRecipe recipe,
  });

  Future<void> deleteCustomRecipe({required String uid, required String id});

  Future<void> pushCustomFood({
    required String uid,
    required FoodItem food,
    List<PortionUnit> portionUnits = const [],
  });

  Future<void> deleteCustomFood({required String uid, required String docId});

  Future<void> pushRepeatItem({
    required String uid,
    required RepeatItemRecord item,
  });

  Future<void> deleteRepeatItem({required String uid, required String id});

  Future<void> pushMicroGoal({
    required String uid,
    required int nutrientId,
    required double target,
  });

  Future<void> deleteMicroGoal({required String uid, required int nutrientId});

  Future<void> hydrateLocalCache({
    required String uid,
    required AppDatabase db,
  });

  Future<void> pushAllFromLocalCache({
    required String uid,
    required AppDatabase db,
  });

  Future<void> deleteAllUserData({required String uid});

  Future<void> clearLocalPersistence();
}

/// Production Cloud Firestore implementation of [UserCloudRepository].
class FirestoreUserRepository implements UserCloudRepository {
  FirestoreUserRepository({FirebaseFirestore? firestore})
    : _injectedFirestore = firestore;

  final FirebaseFirestore? _injectedFirestore;
  bool _persistenceConfigured = false;

  static const int _batchLimit = 450;
  static const int _pageSize = 500;
  static const Duration _opTimeout = Duration(seconds: 20);

  static const List<String> userSubcollections = [
    'daily_logs',
    'weight_logs',
    'body_measurements',
    'check_ins',
    'weekly_challenges',
    'custom_recipes',
    'custom_foods',
    'repeat_items',
    'micro_goals',
  ];

  FirebaseFirestore? get _firestore {
    if (_injectedFirestore != null) return _injectedFirestore;
    if (Firebase.apps.isEmpty) return null;
    try {
      final instance = FirebaseFirestore.instance;
      if (!_persistenceConfigured) {
        _persistenceConfigured = true;
        // Disable Firestore on-disk cache: SQLite is the app's offline cache,
        // so disabling disk persistence ensures signed-out/deleted users leave
        // zero health documents cached on disk.
        try {
          instance.settings = const Settings(persistenceEnabled: false);
        } catch (e, st) {
          // Firestore throws IllegalStateException if settings were already
          // locked earlier in the isolate; log and keep returning instance so
          // cloud sync stays operational.
          developer.log(
            'Firestore settings already locked; continuing with existing instance',
            name: 'FirestoreUserRepository',
            error: e,
            stackTrace: st,
          );
        }
      }
      return instance;
    } catch (e, st) {
      developer.log(
        'FirebaseFirestore unavailable while Firebase is initialized',
        name: 'FirestoreUserRepository',
        error: e,
        stackTrace: st,
      );
      throw StateError('FirebaseFirestore unavailable: $e');
    }
  }

  DocumentReference<Map<String, dynamic>> _userDoc(
    FirebaseFirestore fs,
    String uid,
  ) => fs.collection('users').doc(uid);

  /// Filters [settings] through [BackupExportRepository.isRestorableSettingKey]
  /// and serializes the root `users/{uid}` payload.
  static Map<String, dynamic> buildRootDocumentMap({
    required UserProfile? profile,
    required Map<String, String> settings,
    required WeeklyMacroProgram? activeProgram,
    required bool onboardingCompleted,
    Object? updatedAt,
  }) {
    final safeSettings = <String, String>{};
    settings.forEach((k, v) {
      if (k == 'active_coaching_program' || k == 'onboarding_completed') {
        return;
      }
      if (BackupExportRepository.isRestorableSettingKey(k)) {
        safeSettings[k] = v;
      }
    });
    return {
      if (profile != null) 'profile': BackupCodec.profileToMap(profile),
      'settings': safeSettings,
      if (activeProgram != null) 'activeProgram': activeProgram.toJson(),
      'onboardingCompleted': onboardingCompleted,
      'updatedAt': updatedAt ?? DateTime.now().toUtc().toIso8601String(),
    };
  }

  /// Returns a collision-free Firestore document ID for a custom food.
  /// Prefers [FoodItem.uuid] (sanitized) over local negative SQLite IDs.
  static String customFoodDocId(FoodItem food) =>
      SyncEntityType.customFoodDocId(id: food.id, uuid: food.uuid);

  /// Serializes a custom food for Firestore with anti-forgery flags forced off
  /// and bounded embedded [portionUnits].
  static Map<String, dynamic> buildCustomFoodMap(
    FoodItem food, {
    List<PortionUnit> portionUnits = const [],
  }) {
    final map = BackupCodec.foodToMap(food);
    map['isVerified'] = false;
    map['tags_verified'] = 0;
    map['portionUnits'] = portionUnits
        .take(20)
        .map(
          (u) => {
            'unitName': u.unitName.trim().length > 64
                ? u.unitName.trim().substring(0, 64)
                : u.unitName.trim(),
            'gramWeight': u.gramWeight,
            'isDefault': u.isDefault,
          },
        )
        .toList(growable: false);
    return map;
  }

  /// Serializes a single `users/{uid}/daily_logs/{YYYY-MM-DD}` bucket.
  static Map<String, dynamic> buildDailyBucketMap({
    required String dateStr,
    required List<FoodLogEntry> foodLogs,
    List<WaterLog> waterLogs = const [],
    required bool? dayComplete,
    required String? dayNote,
    required int? steps,
    required String? stepSource,
    required List<FastingSession> fastingSessions,
    List<WorkoutSession>? workouts,
    Object? updatedAt,
  }) {
    return {
      'date': dateStr,
      'foodLogs': foodLogs.map(BackupCodec.foodLogToMap).toList(),
      'waterLogs': waterLogs.map((w) => w.toMap()).toList(),
      'dayComplete': dayComplete,
      'dayNote': dayNote,
      'steps': steps,
      'stepSource': stepSource,
      'fastingSessions': fastingSessions
          .map(BackupCodec.fastingSessionToMap)
          .toList(),
      if (workouts != null) 'workouts': workouts.map((w) => w.toMap()).toList(),
      'updatedAt': updatedAt ?? DateTime.now().toUtc().toIso8601String(),
    };
  }

  @override
  Future<void> pushRootState({
    required String uid,
    required UserProfile? profile,
    required Map<String, String> settings,
    required WeeklyMacroProgram? activeProgram,
    required bool onboardingCompleted,
  }) async {
    final fs = _firestore;
    if (fs == null) return;
    final payload = buildRootDocumentMap(
      profile: profile,
      settings: settings,
      activeProgram: activeProgram,
      onboardingCompleted: onboardingCompleted,
      updatedAt: FieldValue.serverTimestamp(),
    );
    await _userDoc(
      fs,
      uid,
    ).set(payload, SetOptions(merge: true)).timeout(_opTimeout);
  }

  @override
  Future<void> pushDailyBucket({
    required String uid,
    required String dateStr,
    required List<FoodLogEntry> foodLogs,
    List<WaterLog> waterLogs = const [],
    required bool? dayComplete,
    required String? dayNote,
    required int? steps,
    required String? stepSource,
    required List<FastingSession> fastingSessions,
    List<WorkoutSession>? workouts,
  }) async {
    final fs = _firestore;
    if (fs == null) return;
    final payload = buildDailyBucketMap(
      dateStr: dateStr,
      foodLogs: foodLogs,
      waterLogs: waterLogs,
      dayComplete: dayComplete,
      dayNote: dayNote,
      steps: steps,
      stepSource: stepSource,
      fastingSessions: fastingSessions,
      workouts: workouts,
      updatedAt: FieldValue.serverTimestamp(),
    );
    await _userDoc(fs, uid)
        .collection('daily_logs')
        .doc(dateStr)
        .set(payload, SetOptions(merge: true))
        .timeout(_opTimeout);
  }

  @override
  Future<void> pushWeightLog({
    required String uid,
    required ScaleWeightEntry entry,
  }) async {
    final fs = _firestore;
    if (fs == null) return;
    final dateStr = BackupCodec.formatLocalDate(entry.date);
    final payload = {
      ...BackupCodec.weightToMap(entry),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    await _userDoc(fs, uid)
        .collection('weight_logs')
        .doc(dateStr)
        .set(payload, SetOptions(merge: true))
        .timeout(_opTimeout);
  }

  @override
  Future<void> deleteWeightLog({
    required String uid,
    required String dateStr,
  }) async {
    final fs = _firestore;
    if (fs == null) return;
    await _userDoc(
      fs,
      uid,
    ).collection('weight_logs').doc(dateStr).delete().timeout(_opTimeout);
  }

  @override
  Future<void> pushBodyMeasurement({
    required String uid,
    required BodyMeasurementEntry entry,
  }) async {
    final fs = _firestore;
    if (fs == null) return;
    await _userDoc(fs, uid)
        .collection('body_measurements')
        .doc(entry.id)
        .set({
          ...entry.toMap(),
          'user_id': uid,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true))
        .timeout(_opTimeout);
  }

  @override
  Future<void> deleteBodyMeasurement({
    required String uid,
    required String id,
  }) async {
    final fs = _firestore;
    if (fs == null) return;
    await _userDoc(
      fs,
      uid,
    ).collection('body_measurements').doc(id).delete().timeout(_opTimeout);
  }

  @override
  Future<void> pushCheckIn({
    required String uid,
    required CoachingCheckIn checkIn,
  }) async {
    final fs = _firestore;
    if (fs == null) return;
    await _userDoc(fs, uid)
        .collection('check_ins')
        .doc(checkIn.id)
        .set({
          ...checkIn.toJson(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true))
        .timeout(_opTimeout);
  }

  @override
  Future<void> deleteCheckIn({required String uid, required String id}) async {
    final fs = _firestore;
    if (fs == null || uid.isEmpty || id.isEmpty) return;
    await _userDoc(
      fs,
      uid,
    ).collection('check_ins').doc(id).delete().timeout(_opTimeout);
  }

  @override
  Future<void> pushWeeklyChallenge({
    required String uid,
    required WeeklyChallengeModel challenge,
  }) async {
    final fs = _firestore;
    if (fs == null) return;
    await _userDoc(fs, uid)
        .collection('weekly_challenges')
        .doc(challenge.id)
        .set({
          ...challenge.toMap(),
          'user_id': uid,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true))
        .timeout(_opTimeout);
  }

  @override
  Future<void> deleteWeeklyChallenge({
    required String uid,
    required String id,
  }) async {
    final fs = _firestore;
    if (fs == null || uid.isEmpty || id.isEmpty) return;
    await _userDoc(
      fs,
      uid,
    ).collection('weekly_challenges').doc(id).delete().timeout(_opTimeout);
  }

  @override
  Future<void> pushCustomRecipe({
    required String uid,
    required CustomRecipe recipe,
  }) async {
    final fs = _firestore;
    if (fs == null) return;
    await _userDoc(fs, uid)
        .collection('custom_recipes')
        .doc(recipe.id)
        .set({
          ...BackupCodec.recipeToMap(recipe),
          'user_id': uid,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true))
        .timeout(_opTimeout);
  }

  @override
  Future<void> deleteCustomRecipe({
    required String uid,
    required String id,
  }) async {
    final fs = _firestore;
    if (fs == null) return;
    await _userDoc(
      fs,
      uid,
    ).collection('custom_recipes').doc(id).delete().timeout(_opTimeout);
  }

  @override
  Future<void> pushCustomFood({
    required String uid,
    required FoodItem food,
    List<PortionUnit> portionUnits = const [],
  }) async {
    final fs = _firestore;
    if (fs == null) return;
    await _userDoc(fs, uid)
        .collection('custom_foods')
        .doc(customFoodDocId(food))
        .set({
          ...buildCustomFoodMap(food, portionUnits: portionUnits),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true))
        .timeout(_opTimeout);
  }

  @override
  Future<void> deleteCustomFood({
    required String uid,
    required String docId,
  }) async {
    final fs = _firestore;
    if (fs == null || uid.isEmpty || docId.isEmpty) return;
    await _userDoc(fs, uid)
        .collection('custom_foods')
        .doc(docId.replaceAll('/', '_'))
        .delete()
        .timeout(_opTimeout);
  }

  @override
  Future<void> pushRepeatItem({
    required String uid,
    required RepeatItemRecord item,
  }) async {
    final fs = _firestore;
    if (fs == null) return;
    await _userDoc(fs, uid)
        .collection('repeat_items')
        .doc(item.id)
        .set({
          ...BackupCodec.repeatItemToMap(item),
          'user_id': uid,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true))
        .timeout(_opTimeout);
  }

  @override
  Future<void> deleteRepeatItem({
    required String uid,
    required String id,
  }) async {
    final fs = _firestore;
    if (fs == null || uid.isEmpty || id.isEmpty) return;
    await _userDoc(
      fs,
      uid,
    ).collection('repeat_items').doc(id).delete().timeout(_opTimeout);
  }

  @override
  Future<void> pushMicroGoal({
    required String uid,
    required int nutrientId,
    required double target,
  }) async {
    final fs = _firestore;
    if (fs == null) return;
    await _userDoc(fs, uid)
        .collection('micro_goals')
        .doc('$nutrientId')
        .set({
          'nutrientId': nutrientId,
          'target': target,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true))
        .timeout(_opTimeout);
  }

  @override
  Future<void> deleteMicroGoal({
    required String uid,
    required int nutrientId,
  }) async {
    final fs = _firestore;
    if (fs == null || uid.isEmpty || nutrientId <= 0) return;
    await _userDoc(
      fs,
      uid,
    ).collection('micro_goals').doc('$nutrientId').delete().timeout(_opTimeout);
  }

  Future<List<Map<String, dynamic>>> _fetchCollectionPaged(
    CollectionReference<Map<String, dynamic>> col,
  ) async {
    final results = <Map<String, dynamic>>[];
    DocumentSnapshot<Map<String, dynamic>>? lastDoc;
    while (true) {
      Query<Map<String, dynamic>> query = col.limit(_pageSize);
      if (lastDoc != null) {
        query = query.startAfterDocument(lastDoc);
      }
      final snap = await query.get().timeout(_opTimeout);
      if (snap.docs.isEmpty) break;
      for (final d in snap.docs) {
        results.add(d.data());
      }
      if (snap.docs.length < _pageSize) break;
      lastDoc = snap.docs.last;
    }
    return results;
  }

  Future<void> _deleteCollectionPaged(
    FirebaseFirestore fs,
    CollectionReference<Map<String, dynamic>> col,
  ) async {
    while (true) {
      final snap = await col.limit(_batchLimit).get().timeout(_opTimeout);
      if (snap.docs.isEmpty) break;
      final batch = fs.batch();
      for (final d in snap.docs) {
        batch.delete(d.reference);
      }
      await batch.commit().timeout(_opTimeout);
      if (snap.docs.length < _batchLimit) break;
    }
  }

  @override
  Future<void> hydrateLocalCache({
    required String uid,
    required AppDatabase db,
  }) async {
    if (uid.isEmpty || uid == 'guest') return;
    final fs = _firestore;
    if (fs == null) return;

    final userRef = _userDoc(fs, uid);
    final rootSnapFuture = userRef.get().timeout(_opTimeout);
    final subFutures = userSubcollections
        .map((sub) => _fetchCollectionPaged(userRef.collection(sub)))
        .toList(growable: false);

    final rootSnap = await rootSnapFuture;
    final subLists = await Future.wait(subFutures);

    final snapshot = CloudUserSnapshot(
      rootData: rootSnap.exists ? rootSnap.data() : null,
      dailyLogs: subLists[0],
      weightLogs: subLists[1],
      bodyMeasurements: subLists[2],
      checkIns: subLists[3],
      weeklyChallenges: subLists[4],
      customRecipes: subLists[5],
      customFoods: subLists[6],
      repeatItems: subLists[7],
      microGoals: subLists[8],
    );

    if (snapshot.isEmpty) return;
    applyCloudSnapshotToDatabase(db, snapshot, userId: uid);
  }

  /// Atomically hydrates [db] from a fetched [CloudUserSnapshot].
  static void applyCloudSnapshotToDatabase(
    AppDatabase db,
    CloudUserSnapshot snapshot, {
    String? userId,
  }) => FirestoreUserHydrator.applyCloudSnapshotToDatabase(
    db,
    snapshot,
    userId: userId,
  );

  @override
  Future<void> pushAllFromLocalCache({
    required String uid,
    required AppDatabase db,
  }) async {
    final fs = _firestore;
    if (fs == null) return;

    final userRef = _userDoc(fs, uid);
    final writes =
        <
          ({
            DocumentReference<Map<String, dynamic>> ref,
            Map<String, dynamic> data,
          })
        >[];

    final settings = db.getAllSettings();
    writes.add((
      ref: userRef,
      data: buildRootDocumentMap(
        profile: db.getUserProfile(),
        settings: settings,
        activeProgram: db.getCoachingProgram(),
        onboardingCompleted: settings['onboarding_completed'] == 'true',
        updatedAt: FieldValue.serverTimestamp(),
      ),
    ));

    // Group daily bucket data by YYYY-MM-DD
    final foodsByDate = <String, List<FoodLogEntry>>{};
    for (final f in db.getAllFoodLogs()) {
      foodsByDate.putIfAbsent(f.date, () => []).add(f);
    }
    final waterByDate = <String, List<WaterLog>>{};
    for (final w in db.waterDao.getAllWaterLogs()) {
      waterByDate.putIfAbsent(w.date, () => []).add(w);
    }
    final completions = db.expenditureDao.getDayCompletions();
    final dayNotes = db.diaryToolsDao.getAllDayNotes();
    final stepsByDate = {
      for (final b in db.biometricsDao.getStepsRange(
        '0000-01-01',
        '9999-12-31',
      ))
        b.date: b,
    };
    final fastsByDate = <String, List<FastingSession>>{};
    for (final fast in db.fastingDao.getRecentFasts(limit: null)) {
      final d = BackupCodec.formatLocalDate(fast.startTime);
      fastsByDate.putIfAbsent(d, () => []).add(fast);
    }
    final workoutsByDate = <String, List<WorkoutSession>>{};
    for (final w in db.getAllWorkoutSessions()) {
      final d = BackupCodec.formatLocalDate(w.startTime);
      workoutsByDate.putIfAbsent(d, () => []).add(w);
    }

    final allDates = <String>{
      ...foodsByDate.keys,
      ...waterByDate.keys,
      ...completions.keys,
      ...dayNotes.keys,
      ...stepsByDate.keys,
      ...fastsByDate.keys,
      ...workoutsByDate.keys,
    };

    for (final dateStr in allDates) {
      final bio = stepsByDate[dateStr];
      writes.add((
        ref: userRef.collection('daily_logs').doc(dateStr),
        data: buildDailyBucketMap(
          dateStr: dateStr,
          foodLogs: foodsByDate[dateStr] ?? const [],
          waterLogs: waterByDate[dateStr] ?? const [],
          dayComplete: completions[dateStr],
          dayNote: dayNotes[dateStr],
          steps: bio?.steps,
          stepSource: bio?.stepSource,
          fastingSessions: fastsByDate[dateStr] ?? const [],
          workouts: workoutsByDate[dateStr] ?? const [],
          updatedAt: FieldValue.serverTimestamp(),
        ),
      ));
    }

    for (final w in db.getAllWeightLogs()) {
      final dateStr = BackupCodec.formatLocalDate(w.date);
      writes.add((
        ref: userRef.collection('weight_logs').doc(dateStr),
        data: {
          ...BackupCodec.weightToMap(w),
          'updatedAt': FieldValue.serverTimestamp(),
        },
      ));
    }

    for (final bm in db.bodyMeasurementsDao.getRecentMeasurements(
      limit: null,
    )) {
      writes.add((
        ref: userRef.collection('body_measurements').doc(bm.id),
        data: {
          ...bm.toMap(),
          'user_id': uid,
          'updatedAt': FieldValue.serverTimestamp(),
        },
      ));
    }

    for (final c in db.getCoachingCheckIns()) {
      writes.add((
        ref: userRef.collection('check_ins').doc(c.id),
        data: {...c.toJson(), 'updatedAt': FieldValue.serverTimestamp()},
      ));
    }

    final challenges = [
      ...db.challengesDao.getActiveChallenges(),
      ...db.challengesDao.getChallengeHistory(limit: null),
    ];
    for (final ch in challenges) {
      writes.add((
        ref: userRef.collection('weekly_challenges').doc(ch.id),
        data: {
          ...ch.toMap(),
          'user_id': uid,
          'updatedAt': FieldValue.serverTimestamp(),
        },
      ));
    }

    for (final rec in db.recipesDao.getAllRecipes()) {
      writes.add((
        ref: userRef.collection('custom_recipes').doc(rec.id),
        data: {
          ...BackupCodec.recipeToMap(rec),
          'user_id': uid,
          'updatedAt': FieldValue.serverTimestamp(),
        },
      ));
    }

    for (final cf in db.foodDao.getCustomFoods(userId: uid)) {
      final units = db.foodDao.getPortionUnitsForFood(cf.id);
      writes.add((
        ref: userRef.collection('custom_foods').doc(customFoodDocId(cf)),
        data: {
          ...buildCustomFoodMap(cf, portionUnits: units),
          'updatedAt': FieldValue.serverTimestamp(),
        },
      ));
    }

    for (final rep in db.diaryToolsDao.getAllRepeatItems()) {
      writes.add((
        ref: userRef.collection('repeat_items').doc(rep.id),
        data: {
          ...BackupCodec.repeatItemToMap(rep),
          'user_id': uid,
          'updatedAt': FieldValue.serverTimestamp(),
        },
      ));
    }

    db.diaryToolsDao.getCustomMicroGoals().forEach((nid, target) {
      writes.add((
        ref: userRef.collection('micro_goals').doc('$nid'),
        data: {
          'nutrientId': nid,
          'target': target,
          'updatedAt': FieldValue.serverTimestamp(),
        },
      ));
    });

    for (var i = 0; i < writes.length; i += _batchLimit) {
      final batch = fs.batch();
      final end = (i + _batchLimit < writes.length)
          ? i + _batchLimit
          : writes.length;
      for (var j = i; j < end; j++) {
        batch.set(writes[j].ref, writes[j].data, SetOptions(merge: true));
      }
      await batch.commit().timeout(_opTimeout);
    }
  }

  @override
  Future<void> deleteAllUserData({required String uid}) async {
    final fs = _firestore;
    if (fs == null) return;

    final userRef = _userDoc(fs, uid);
    for (final sub in userSubcollections) {
      await _deleteCollectionPaged(fs, userRef.collection(sub));
    }
    await userRef.delete().timeout(_opTimeout);
  }

  @override
  Future<void> clearLocalPersistence() async {
    // Disk persistence is disabled (SQLite is the sole local offline cache),
    // so there is no Firestore disk cache to purge and no need to terminate()
    // the shared FirebaseFirestore.instance.
    developer.log(
      'Firestore disk persistence disabled; local cache managed by SQLite',
      name: 'FirestoreUserRepository',
    );
  }
}

/// Safe no-op implementation used in headless tests when Firebase is uninitialized.
class NoopUserCloudRepository implements UserCloudRepository {
  const NoopUserCloudRepository();

  @override
  Future<void> clearLocalPersistence() async {}

  @override
  Future<void> deleteAllUserData({required String uid}) async {}

  @override
  Future<void> deleteBodyMeasurement({
    required String uid,
    required String id,
  }) async {}

  @override
  Future<void> deleteCustomRecipe({
    required String uid,
    required String id,
  }) async {}

  @override
  Future<void> deleteWeightLog({
    required String uid,
    required String dateStr,
  }) async {}

  @override
  Future<void> hydrateLocalCache({
    required String uid,
    required AppDatabase db,
  }) async {}

  @override
  Future<void> pushAllFromLocalCache({
    required String uid,
    required AppDatabase db,
  }) async {}

  @override
  Future<void> pushBodyMeasurement({
    required String uid,
    required BodyMeasurementEntry entry,
  }) async {}

  @override
  Future<void> pushCheckIn({
    required String uid,
    required CoachingCheckIn checkIn,
  }) async {}

  @override
  Future<void> deleteCheckIn({required String uid, required String id}) async {}

  @override
  Future<void> pushCustomFood({
    required String uid,
    required FoodItem food,
    List<PortionUnit> portionUnits = const [],
  }) async {}

  @override
  Future<void> deleteCustomFood({
    required String uid,
    required String docId,
  }) async {}

  @override
  Future<void> pushCustomRecipe({
    required String uid,
    required CustomRecipe recipe,
  }) async {}

  @override
  Future<void> pushDailyBucket({
    required String uid,
    required String dateStr,
    required List<FoodLogEntry> foodLogs,
    List<WaterLog> waterLogs = const [],
    required bool? dayComplete,
    required String? dayNote,
    required int? steps,
    required String? stepSource,
    required List<FastingSession> fastingSessions,
    List<WorkoutSession>? workouts,
  }) async {}

  @override
  Future<void> pushMicroGoal({
    required String uid,
    required int nutrientId,
    required double target,
  }) async {}

  @override
  Future<void> deleteMicroGoal({
    required String uid,
    required int nutrientId,
  }) async {}

  @override
  Future<void> pushRepeatItem({
    required String uid,
    required RepeatItemRecord item,
  }) async {}

  @override
  Future<void> deleteRepeatItem({
    required String uid,
    required String id,
  }) async {}

  @override
  Future<void> pushRootState({
    required String uid,
    required UserProfile? profile,
    required Map<String, String> settings,
    required WeeklyMacroProgram? activeProgram,
    required bool onboardingCompleted,
  }) async {}

  @override
  Future<void> pushWeeklyChallenge({
    required String uid,
    required WeeklyChallengeModel challenge,
  }) async {}

  @override
  Future<void> deleteWeeklyChallenge({
    required String uid,
    required String id,
  }) async {}

  @override
  Future<void> pushWeightLog({
    required String uid,
    required ScaleWeightEntry entry,
  }) async {}
}
