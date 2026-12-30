import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/local/coaching_data_aggregator.dart';
import 'package:sique/domain/algorithms/challenge_generation_service.dart';
import 'package:sique/domain/algorithms/weekly_checkin_engine.dart';
import 'package:sique/domain/models/expenditure_models.dart';
import 'package:sique/domain/models/macro_program.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/presentation/providers/challenge_slot_replacer.dart';

WeeklyChallengeModel _sampleChallenge({
  required String id,
  required String title,
  String? templateId,
  bool isWildcard = false,
}) {
  final start = DateTime(2026, 5, 20);
  return WeeklyChallengeModel(
    id: id,
    userId: 'default_user',
    type: ChallengeType.proteinAnchor,
    title: title,
    description: 'Sample challenge description',
    targetMetric: 'protein_days',
    targetValue: 3,
    currentValue: 0,
    unit: 'days',
    status: ChallengeStatus.active,
    weekStartDate: start,
    weekEndDate: start.add(const Duration(days: 7)),
    createdAt: start,
    templateId: templateId ?? id,
    isWildcard: isWildcard,
  );
}

UserProfile _baseProfile(DateTime now) => const UserProfile(
  id: 'p1',
  name: 'Test',
  goalType: GoalType.fatLoss,
  currentWeightKg: 75,
  targetWeightKg: 70,
  weeklyRateOfChangePct: 0.5,
  heightCm: 175,
  age: 30,
  isMale: true,
  dietType: 'standard',
  proteinPreference: ProteinPreference.high,
  calorieFloor: 1500,
  baselineExpenditureKcal: 2600,
  programMode: ProgramMode.coached,
);

WeeklyMacroProgram _baseProgram(DateTime lastCheckIn) => WeeklyMacroProgram(
  id: 'prog_1',
  style: MacroProgramStyle.balanced,
  mode: ProgramMode.coached,
  allocationType: DayAllocationType.even,
  workoutDays: const {1, 3, 5},
  dailyAverageCalories: 2100,
  days: List.generate(
    7,
    (i) => DayMacroTarget(
      dayOfWeek: i + 1,
      dayName: 'Day ${i + 1}',
      calories: 2100,
      proteinGrams: 140,
      carbsGrams: 220,
      fatGrams: 70,
      isWorkoutDay: const {1, 3, 5}.contains(i + 1),
    ),
  ),
  createdAt: lastCheckIn,
  lastCheckInDate: lastCheckIn,
);

ExpenditureState _baseExpenditure(DateTime date) => ExpenditureState(
  date: date,
  expenditureKcal: 2600,
  confidence: 0.7,
  variance: 1000,
  weightVariance: 0.25,
  crossCovariance: 0.0,
  trendWeightKg: 75.0,
  isPaused: false,
  unloggedDaysInWindow: 0,
);

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.inMemory();
  });

  tearDown(() {
    db.close();
  });

  group('ChallengeGenerationService.generateAdaptiveChallengePoolV2', () {
    test(
      'returns >3 sorted candidates with signalGroup matching shared helper',
      () {
        final weekStart = DateTime(2026, 5, 20);
        final pool = ChallengeGenerationService.generateAdaptiveChallengePoolV2(
          weekStart: weekStart,
          userId: 'u_pool',
          proteinTargetG: 140,
          dailyCalorieTargetKcal: 2100,
          goalType: GoalType.fatLoss,
          dietType: 'vegetarian',
        );

        expect(pool.gapCandidates.length, greaterThan(2));
        for (final entry in pool.gapCandidates) {
          expect(entry.signalGroup, isNotEmpty);
          expect(entry.challenge.isWildcard, isFalse);
        }
        for (final entry in pool.wildcardCandidates) {
          expect(entry.signalGroup, isNotEmpty);
          expect(entry.challenge.isWildcard, isTrue);
        }

        final top3 = ChallengeGenerationService.generateAdaptiveChallengesV2(
          weekStart: weekStart,
          userId: 'u_pool',
          proteinTargetG: 140,
          dailyCalorieTargetKcal: 2100,
          goalType: GoalType.fatLoss,
          dietType: 'vegetarian',
          limit: 3,
        );
        expect(top3.length, equals(3));
      },
    );
  });

  group('ChallengeSlotReplacer.ensureUniqueChallengeId', () {
    test('deduplicates against both SQLite and inMemoryUsedIds', () {
      final now = DateTime(2026, 5, 20, 9);
      final existing = _sampleChallenge(id: 'chk_dup_1', title: 'Existing');
      db.challengesDao.upsertChallenge(existing);

      final dbDeduplicated = ChallengeSlotReplacer.ensureUniqueChallengeId(
        db,
        'default_user',
        'chk_dup_1',
        now,
      );
      expect(dbDeduplicated, isNot(equals('chk_dup_1')));

      final memDeduplicated = ChallengeSlotReplacer.ensureUniqueChallengeId(
        db,
        'default_user',
        'chk_mem_1',
        now,
        inMemoryUsedIds: const {'chk_mem_1'},
      );
      expect(memDeduplicated, isNot(equals('chk_mem_1')));
    });
  });

  group('WeeklyCheckInEngine UTC DST-safe cadence', () {
    test('treats 7 calendar days across DST transition as due', () {
      final lastCheckIn = DateTime(2026, 3, 7, 1, 0);
      final currentDate = DateTime(2026, 3, 14, 1, 0);
      final snapshot = CoachingDataAggregator(
        db,
      ).aggregate(userId: 'default_user', asOfDate: currentDate);

      final rec = WeeklyCheckInEngine.evaluateWeeklyCheckInV2(
        snapshot: snapshot,
        currentProgram: _baseProgram(lastCheckIn),
        expenditureState: _baseExpenditure(currentDate),
        profile: _baseProfile(lastCheckIn),
        currentDate: currentDate,
      );

      expect(rec.isDue, isTrue);
      expect(rec.daysUntilNextCheckIn, equals(0));
    });
  });

  group('CheckInRecommendationV2.withProposedChallenges', () {
    test('replaces proposedChallenges and preserves serialized IDs', () {
      final lastCheckIn = DateTime(2026, 5, 13);
      final now = DateTime(2026, 5, 20);
      final snapshot = CoachingDataAggregator(
        db,
      ).aggregate(userId: 'default_user', asOfDate: now);

      final baseRec = WeeklyCheckInEngine.evaluateWeeklyCheckInV2(
        snapshot: snapshot,
        currentProgram: _baseProgram(lastCheckIn),
        expenditureState: _baseExpenditure(now),
        profile: _baseProfile(lastCheckIn),
        proposedChallenges: [_sampleChallenge(id: 'c_old', title: 'Old')],
        currentDate: now,
      );

      final swapped = baseRec.withProposedChallenges([
        _sampleChallenge(id: 'c_new', title: 'Swapped'),
      ]);
      expect(swapped.proposedChallenges.map((c) => c.id), equals(['c_new']));
      expect(swapped.toAppliedModificationsJson(), contains('c_new'));
      expect(swapped.toAppliedModificationsJson(), isNot(contains('c_old')));
    });
  });
}
