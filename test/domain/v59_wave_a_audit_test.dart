import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/local/coaching_data_aggregator.dart';
import 'package:sique/data/repositories/firestore_user_repository.dart';
import 'package:sique/data/utils/backup_codec.dart';
import 'package:sique/domain/algorithms/coaching_engine.dart';
import 'package:sique/domain/algorithms/expenditure_kalman_v5.dart';
import 'package:sique/domain/algorithms/goal_eta_calculator.dart';
import 'package:sique/domain/algorithms/macro_allocation_service.dart';
import 'package:sique/domain/algorithms/weekly_checkin_helpers.dart';
import 'package:sique/domain/algorithms/weekly_program_builder.dart';
import 'package:sique/domain/models/body_measurement_entry.dart';
import 'package:sique/domain/models/food_models.dart';
import 'package:sique/domain/models/lifestyle_models.dart';
import 'package:sique/domain/models/macro_program.dart';
import 'package:sique/domain/models/scale_weight_entry.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/domain/services/nutrition_label_ocr_parser.dart';
import 'package:sique/presentation/providers/expenditure_sync_service.dart';

void main() {
  late AppDatabase db;

  const baseProfile = UserProfile(
    id: 'default_user',
    name: 'Test User',
    currentWeightKg: 75.0,
    targetWeightKg: 70.0,
    heightCm: 175.0,
    age: 30,
    isMale: true,
    goalType: GoalType.fatLoss,
    programMode: ProgramMode.coached,
    weeklyRateOfChangePct: -0.75,
    proteinPreference: ProteinPreference.high,
    calorieFloor: 1400.0,
    baselineExpenditureKcal: 2500.0,
  );

  setUp(() {
    db = AppDatabase.inMemory();
  });

  tearDown(() {
    db.close();
  });

  group('Wave A1: Kalman V5 unlogged-gap pause', () {
    test(
      'past unlogged gaps trigger pause without persisting unlogged days',
      () {
        db.saveUserProfile(baseProfile);
        final today = DateTime(2026, 6, 15);
        final weights = [
          ScaleWeightEntry(weightKg: 75.0, date: DateTime(2026, 6, 8, 7, 0)),
          ScaleWeightEntry(weightKg: 74.8, date: DateTime(2026, 6, 14, 7, 0)),
        ];

        final result = ExpenditureSyncService.compute(
          db: db,
          profile: baseProfile,
          weights: weights,
          dayCompletions: const {},
          now: today,
        );
        expect(result.state.isPaused, isTrue);
        expect(result.summary.unloggedDays, greaterThan(2));
        expect(result.completedRecords, isEmpty);
      },
    );
  });

  group('Wave A3: root_program/root_onboarding & SettingsDao allowlist', () {
    test('buildRootDocumentMap excludes root singleton keys from settings', () {
      final doc = FirestoreUserRepository.buildRootDocumentMap(
        profile: baseProfile,
        settings: const {
          'unit_system': 'metric',
          'onboarding_completed': 'true',
          'active_coaching_program': '{"style":"balanced"}',
        },
        activeProgram: null,
        onboardingCompleted: true,
      );
      final settings = doc['settings'] as Map<String, String>;
      expect(settings['unit_system'], 'metric');
      expect(settings.containsKey('onboarding_completed'), isFalse);
      expect(settings.containsKey('active_coaching_program'), isFalse);
      expect(doc['onboardingCompleted'], isTrue);
    });

    test('hydrator preserves dirty root_onboarding and root_program', () {
      db.settingsDao.setSetting(
        'onboarding_completed',
        'true',
        markDirty: true,
      );
      final localProgram = CoachingEngine.buildWeeklyProgram(
        profile: baseProfile,
        expenditureKcal: 2500.0,
        style: MacroProgramStyle.balanced,
        allocationType: DayAllocationType.even,
        workoutDays: const {1, 3, 5},
        programStartDate: DateTime(2026, 6, 1),
        lastCheckInDate: DateTime(2026, 6, 1),
      );
      db.saveCoachingProgram(localProgram);

      final cloudProgram = localProgram.copyWith(dailyAverageCalories: 1999.0);
      FirestoreUserHydrator.applyCloudSnapshotToDatabase(
        db,
        CloudUserSnapshot(
          rootData: {
            'settings': {
              'onboarding_completed': 'false',
              'unit_system': 'metric',
            },
            'onboardingCompleted': false,
            'activeProgram': cloudProgram.toJson(),
          },
        ),
      );

      expect(db.getSetting('onboarding_completed', 'false'), 'true');
      expect(
        db.getCoachingProgram()?.dailyAverageCalories,
        localProgram.dailyAverageCalories,
      );
    });

    test('SettingsDao only marks restorable settings keys dirty', () {
      db.settingsDao.setSetting('local_ephemeral_flag', '1', markDirty: true);
      var dirty = db.getPendingDirtyEntityRevisions();
      expect(
        dirty.containsKey(
          SyncEntityType.snapshotKey(
            SyncEntityType.rootSettings,
            SyncEntityType.rootSingletonId,
          ),
        ),
        isFalse,
      );

      db.settingsDao.setSetting('unit_system', 'imperial', markDirty: true);
      dirty = db.getPendingDirtyEntityRevisions();
      expect(
        dirty.containsKey(
          SyncEntityType.snapshotKey(
            SyncEntityType.rootSettings,
            SyncEntityType.rootSingletonId,
          ),
        ),
        isTrue,
      );
    });
  });

  group('Wave A4: BodyMeasurementsDao canonical ID unification', () {
    test('upserting same date with new id preserves original row id', () {
      final date = DateTime(2026, 6, 10);
      final first = db.bodyMeasurementsDao.upsertMeasurement(
        BodyMeasurementEntry(
          id: 'bm_original',
          date: date,
          waistCm: 84.0,
          loggedAt: date,
        ),
      );
      expect(first.id, 'bm_original');

      final second = db.bodyMeasurementsDao.upsertMeasurement(
        BodyMeasurementEntry(
          id: 'bm_duplicate',
          date: date,
          waistCm: 82.5,
          loggedAt: date,
        ),
      );
      expect(second.id, 'bm_original');
      expect(second.waistCm, 82.5);

      final dirty = db.getPendingDirtyEntityRevisions();
      expect(
        dirty.containsKey(
          SyncEntityType.snapshotKey(
            SyncEntityType.bodyMeasurement,
            'bm_original',
          ),
        ),
        isTrue,
      );
      expect(
        dirty.containsKey(
          SyncEntityType.snapshotKey(
            SyncEntityType.bodyMeasurement,
            'bm_duplicate',
          ),
        ),
        isFalse,
      );
    });
  });

  group(
    'Wave A5: UUID collision, BackupCodec bounds, Weight/Fasting dirty',
    () {
      test('hydrating custom foods with colliding uuid succeeds safely', () {
        const existing = FoodItem(
          id: -1,
          uuid: 'dup-uuid-123',
          name: 'Existing Custom Food',
          category: 'Custom',
          region: 'Global',
          aliases: '',
          caloriesPer100g: 200,
          proteinPer100g: 10,
          carbsPer100g: 20,
          fatPer100g: 8,
          fiberPer100g: 2,
          source: 'custom',
          iconSvg: '',
        );
        db.insertFood(existing);

        const incoming = FoodItem(
          id: -2,
          uuid: 'dup-uuid-123',
          name: 'Incoming Custom Food',
          category: 'Custom',
          region: 'Global',
          aliases: '',
          caloriesPer100g: 250,
          proteinPer100g: 12,
          carbsPer100g: 25,
          fatPer100g: 9,
          fiberPer100g: 3,
          source: 'custom',
          iconSvg: '',
        );

        expect(
          () => FirestoreUserHydrator.applyCloudSnapshotToDatabase(
            db,
            CloudUserSnapshot(customFoods: [BackupCodec.foodToMap(incoming)]),
          ),
          returnsNormally,
        );
      });

      test(
        'BackupCodec rejects invalid ISO dates and clamps out-of-range steps',
        () {
          final payload = jsonEncode({
            'app': BackupCodec.appSignature,
            'schemaVersion': BackupCodec.currentSchemaVersion,
            'exportedAt': '2026-06-10T00:00:00.000Z',
            'dailyBiometrics': [
              {'date': '2026-99-99', 'steps': 5000},
              {'date': '2026-06-10', 'steps': 999999, 'step_source': 'x' * 200},
            ],
          });
          final parsed = BackupCodec.decodeAndValidate(payload);
          expect(parsed.dailyBiometrics, hasLength(1));
          expect(parsed.dailyBiometrics.first.date, '2026-06-10');
          expect(parsed.dailyBiometrics.first.steps, 200000);
          expect(parsed.dailyBiometrics.first.stepSource?.length, 100);
        },
      );

      test(
        'WeightDao marks root_profile dirty only when markDirty is true',
        () {
          db.profileDao.saveUserProfile(baseProfile, markDirty: false);
          db.weightDao.insertWeightLog(
            '2026-06-11',
            74.0,
            null,
            markDirty: false,
          );
          var dirty = db.getPendingDirtyEntityRevisions();
          expect(
            dirty.containsKey(
              SyncEntityType.snapshotKey(
                SyncEntityType.rootProfile,
                SyncEntityType.rootSingletonId,
              ),
            ),
            isFalse,
          );

          db.insertWeightLog('2026-06-12', 73.5, null);
          dirty = db.getPendingDirtyEntityRevisions();
          expect(
            dirty.containsKey(
              SyncEntityType.snapshotKey(
                SyncEntityType.rootProfile,
                SyncEntityType.rootSingletonId,
              ),
            ),
            isTrue,
          );
        },
      );

      test('FastingDao.startFast marks concluded active fast date dirty', () {
        final start1 = DateTime(2026, 6, 10, 20, 0);
        db.fastingDao.startFast(
          FastingSession(
            id: 'fast_1',
            protocol: FastingProtocol.f16_8,
            startTime: start1,
            targetEndTime: start1.add(const Duration(hours: 16)),
            state: 'active',
          ),
        );
        db.rawDb.execute('DELETE FROM pending_dirty_entities;');
        db.rawDb.execute('DELETE FROM pending_dirty_days;');

        final start2 = DateTime(2026, 6, 12, 20, 0);
        final concluded = db.fastingDao.startFast(
          FastingSession(
            id: 'fast_2',
            protocol: FastingProtocol.f16_8,
            startTime: start2,
            targetEndTime: start2.add(const Duration(hours: 16)),
            state: 'active',
          ),
        );
        expect(concluded, contains('2026-06-10'));

        final dirtyEntities = db.getPendingDirtyEntityRevisions();
        expect(
          dirtyEntities.containsKey(
            SyncEntityType.snapshotKey(SyncEntityType.dayFasting, '2026-06-10'),
          ),
          isTrue,
        );
      });
    },
  );

  group('Wave A6: Coaching & macro math invariants', () {
    test(
      'rebalanceRemainingWeek preserves dailyAverageCalories as baseline',
      () {
        final program = CoachingEngine.buildWeeklyProgram(
          profile: baseProfile,
          expenditureKcal: 2500.0,
          style: MacroProgramStyle.balanced,
          allocationType: DayAllocationType.even,
          workoutDays: const {1, 3, 5},
          customDailyAverage: 2000.0,
        );
        final rebalanced = WeeklyProgramBuilder.rebalanceRemainingWeek(
          currentProgram: program,
          profile: baseProfile,
          consumedCaloriesSoFar: 4500.0,
          completedDaysCount: 2,
          baselineDailyCalories: 2000.0,
        );
        expect(rebalanced.dailyAverageCalories, 2000.0);
        for (var i = 2; i < 7; i++) {
          expect(rebalanced.days[i].calories, closeTo(1900.0, 2.0));
        }
      },
    );

    test('Keto + Collaborative carbShareOverride does not collapse carbs', () {
      final macros = MacroAllocationService.computeDayMacros(
        calories: 2000.0,
        weightKg: 75.0,
        style: MacroProgramStyle.keto,
        proteinPref: ProteinPreference.high,
        carbShareOverride: 0.40,
      );
      expect(macros.carbsGrams, greaterThan(100));
    });

    test(
      'rapid-loss softening relaxes +150 ramp and never drops below currentAvg',
      () {
        db.saveUserProfile(baseProfile);
        final program = CoachingEngine.buildWeeklyProgram(
          profile: baseProfile,
          expenditureKcal: 2500.0,
          style: MacroProgramStyle.balanced,
          allocationType: DayAllocationType.even,
          workoutDays: const {1, 3, 5},
          programStartDate: DateTime(2026, 5, 1),
          lastCheckInDate: DateTime(2026, 6, 1),
          customDailyAverage: 1881.0,
        );
        final snapshot = CoachingDataAggregator(
          db,
        ).aggregate(userId: db.currentUserId, asOfDate: DateTime(2026, 6, 8));

        // When expenditure supports it, softening relaxes the +150 ramp cap.
        final relaxed = WeeklyCheckInHelpers.evaluateProteinAndRateProtection(
          profile: baseProfile,
          currentProgram: program,
          snapshot: snapshot,
          expenditureKcal: 2500.0,
          isCoached: true,
          inAny14dCooldown: false,
          isRapidFatLoss: true,
          lossVelocity14dPct: -1.25,
        );
        expect(relaxed.deficitSoftened, isTrue);
        expect(relaxed.softenedCalories, 2088.0);

        // When expenditure dropped, softening never lowers calories below currentAvg.
        final highCurrentProgram = program.copyWith(
          dailyAverageCalories: 2100.0,
        );
        final floored = WeeklyCheckInHelpers.evaluateProteinAndRateProtection(
          profile: baseProfile,
          currentProgram: highCurrentProgram,
          snapshot: snapshot,
          expenditureKcal: 2200.0,
          isCoached: true,
          inAny14dCooldown: false,
          isRapidFatLoss: true,
          lossVelocity14dPct: -1.30,
        );
        expect(floored.softenedCalories, greaterThanOrEqualTo(2100.0));
      },
    );

    test(
      're-hydrating colliding custom food updates in place without duplicating',
      () {
        db.foodDao.insertFood(
          const FoodItem(
            id: -1,
            uuid: 'shared-dup-uuid',
            name: 'Bob Food',
            category: 'Custom',
            region: 'Global',
            aliases: '',
            caloriesPer100g: 150,
            proteinPer100g: 5,
            carbsPer100g: 15,
            fatPer100g: 6,
            fiberPer100g: 1,
            source: 'custom',
            iconSvg: '',
          ),
          userId: 'bob',
        );
        final aliceFood = BackupCodec.foodToMap(
          const FoodItem(
            id: -2,
            uuid: 'shared-dup-uuid',
            name: 'Alice Food',
            category: 'Custom',
            region: 'Global',
            aliases: '',
            caloriesPer100g: 250,
            proteinPer100g: 12,
            carbsPer100g: 25,
            fatPer100g: 9,
            fiberPer100g: 3,
            source: 'custom',
            iconSvg: '',
          ),
        );
        final snap = CloudUserSnapshot(customFoods: [aliceFood]);
        FirestoreUserHydrator.applyCloudSnapshotToDatabase(
          db,
          snap,
          userId: 'alice',
        );
        FirestoreUserHydrator.applyCloudSnapshotToDatabase(
          db,
          snap,
          userId: 'alice',
        );
        final rows = db.rawDb.select(
          "SELECT id, name FROM foods WHERE created_by_user_id = 'alice';",
        );
        expect(rows, hasLength(1));
        expect(rows.first['name'], 'Alice Food');
      },
    );

    test('GoalEtaCalculator.compute marks non-recomp stall cleanly', () {
      final projection = GoalEtaCalculator.compute(
        now: DateTime(2026, 6, 8),
        trendWeightKg: 75.0,
        goalWeightKg: 70.0,
        goalType: 'fatLoss',
        targetRatePctPerWeek: -0.5,
        observedVelocityKgPerWeek: 0.0,
        expenditureKcal: 2500.0,
        expenditureVariance: 10000.0,
        isSilentRecomp: false,
      );
      expect(projection.isRecompMode, isFalse);
      expect(projection.headlineLabel, 'Trend paused — track intake');
    });

    test('GoalEtaProjection shows non-recomp stall headline', () {
      const projection = GoalEtaProjection(
        isRecompMode: false,
        atGoal: false,
        expectedWeeks: null,
        velocityKgPerWeek: 0.0,
      );
      expect(projection.headlineLabel, isNotEmpty);
    });
  });

  group('Wave A7: NutritionLabelOcrParser dual-column & units', () {
    test('extracts per-100g column when label is Per Serve | Per 100g', () {
      const rawText = '''
Nutrition Information
Per Serve | Per 100g
Energy (kcal) 120 400
Protein (g) 3.0 10.0
Total Carbohydrate (g) 18.0 60.0
Total Fat (g) 4.0 13.3
Sodium (mg) 150 500
''';
      final result = NutritionLabelOcrParser.parse(rawText);
      expect(result, isNotNull);
      expect(result!.caloriesPer100g, closeTo(400.0, 1.0));
      expect(result.proteinPer100g, closeTo(10.0, 0.5));
      expect(result.carbsPer100g, closeTo(60.0, 0.5));
      expect(result.fatPer100g, closeTo(13.3, 0.5));
    });

    test('converts Energy (kJ) and Sodium (g) on exact matched lines', () {
      const rawText = '''
Nutrition Facts Per 100g
Energy (kJ) 1674
Protein (g) 8.0
Carbohydrate (g) 50.0
Fat (g) 10.0
Sodium (g) 0.5
''';
      final result = NutritionLabelOcrParser.parse(rawText);
      expect(result, isNotNull);
      expect(result!.caloriesPer100g, closeTo(400.0, 2.0));
      expect(result.sodiumMgPer100g, closeTo(500.0, 2.0));
    });

    test('ignores %DV backtracking and prevents single-line bleed', () {
      final p = NutritionLabelOcrParser.parse(
        'Calories 200 Protein 12% Total Fat 9g',
      );
      expect(p, isNotNull);
      expect(p!.proteinPer100g, 0.0);
      expect(p.fatPer100g, closeTo(9.0, 0.1));

      final s = NutritionLabelOcrParser.parse(
        'Calories 200 Sodium 5% Total Carb 25g',
      );
      expect(s, isNotNull);
      expect(s!.sodiumMgPer100g, isNull);
      expect(s.carbsPer100g, closeTo(25.0, 0.1));
    });
  });
}
