import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/local/coaching_data_aggregator.dart';
import 'package:sique/domain/algorithms/weekly_checkin_engine.dart';
import 'package:sique/domain/models/check_in_v2_models.dart';
import 'package:sique/domain/models/expenditure_models.dart';
import 'package:sique/domain/models/macro_program.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/screens/strategy/checkin_ritual_screen.dart';
import 'package:sique/presentation/theme/app_theme.dart';

CheckInRecommendationV2 _buildDueRec({
  required AppDatabase db,
  required DateTime now,
  ProgramMode mode = ProgramMode.coached,
  List<WeeklyChallengeModel> challenges = const [],
}) {
  final lastCheckIn = now.subtract(const Duration(days: 7));
  final profile = UserProfile(
    id: 'p1',
    name: 'Test',
    goalType: GoalType.fatLoss,
    currentWeightKg: 75,
    targetWeightKg: 70,
    weeklyRateOfChangePct: 0.5,
    heightCm: 175,
    age: 30,
    isMale: true,
    dietType: 'vegetarian',
    proteinPreference: ProteinPreference.high,
    calorieFloor: 1500,
    baselineExpenditureKcal: 2600,
    programMode: mode,
  );
  final program = WeeklyMacroProgram(
    id: 'prog_1',
    style: MacroProgramStyle.balanced,
    mode: mode,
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
  final expenditure = ExpenditureState(
    date: now,
    expenditureKcal: 2600,
    confidence: 0.7,
    variance: 1000,
    weightVariance: 0.25,
    crossCovariance: 0.0,
    trendWeightKg: 75.0,
    isPaused: false,
    unloggedDaysInWindow: 0,
  );
  final snapshot = CoachingDataAggregator(
    db,
  ).aggregate(userId: 'default_user', asOfDate: now);
  return WeeklyCheckInEngine.evaluateWeeklyCheckInV2(
    snapshot: snapshot,
    currentProgram: program,
    expenditureState: expenditure,
    profile: profile,
    proposedChallenges: challenges,
    currentDate: now,
  );
}

void main() {
  late AppDatabase db;
  final fixedNow = DateTime(2026, 5, 20, 9);

  setUp(() {
    db = AppDatabase.inMemory();
  });

  tearDown(() {
    db.close();
  });

  testWidgets(
    '2-step flow supports Swap, Back to Step 1 preserving swap, and Keep Current Program note',
    (tester) async {
      final rec = _buildDueRec(
        db: db,
        now: fixedNow,
        challenges: db.generateAdaptiveChallengesV2(
          weekStart: DateTime(2026, 5, 20),
          userId: 'default_user',
          proteinTargetG: 140,
          dailyCalorieTargetKcal: 2100,
          goalType: GoalType.fatLoss,
          dietType: 'vegetarian',
          limit: 3,
        ),
      );
      final initialSlot0Title = rec.proposedChallenges.first.title;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => fixedNow),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: CheckinRitualScreen(recommendationV2: rec),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Step 1 of 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('checkin_continue_step2_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Step 2 of 2'), findsOneWidget);
      expect(
        find.text('Keeps your current targets · starts selected challenges'),
        findsOneWidget,
      );

      final swapBtn = find.byKey(const Key('checkin_swap_slot_0'));
      expect(swapBtn, findsOneWidget);
      await tester.tap(swapBtn);
      await tester.pumpAndSettle();

      // Going back to Step 1 and returning to Step 2 preserves swapped slot.
      await tester.tap(find.byKey(const Key('checkin_ritual_back_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Step 1 of 2'), findsOneWidget);

      await tester.tap(find.byKey(const Key('checkin_continue_step2_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 2'), findsOneWidget);
      expect(find.text(initialSlot0Title), findsNothing);
    },
  );

  testWidgets(
    'swapping a slot, tapping Keep Current Program, and reverting removes swapped ID',
    (tester) async {
      final rec = _buildDueRec(
        db: db,
        now: fixedNow,
        challenges: db.generateAdaptiveChallengesV2(
          weekStart: DateTime(2026, 5, 20),
          userId: 'default_user',
          proteinTargetG: 140,
          dailyCalorieTargetKcal: 2100,
          goalType: GoalType.fatLoss,
          dietType: 'vegetarian',
          limit: 3,
        ),
      );
      final initialSlot0Id = rec.proposedChallenges.first.id;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => fixedNow),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: CheckinRitualScreen(recommendationV2: rec),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('checkin_continue_step2_btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('checkin_swap_slot_0')));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(CheckinRitualScreen)),
      );
      await tester.tap(find.byKey(const Key('checkin_keep_current_btn')));
      await tester.pumpAndSettle();

      final activeAfterKeep = db.challengesDao.getActiveChallenges(
        userId: 'default_user',
      );
      expect(activeAfterKeep.map((c) => c.id), isNot(contains(initialSlot0Id)));
      final swappedId = activeAfterKeep.first.id;

      final reverted = container
          .read(weeklyMacroProgramProvider.notifier)
          .revertLastCheckIn();
      expect(reverted, isTrue);

      final activeAfterRevert = db.challengesDao.getActiveChallenges(
        userId: 'default_user',
      );
      expect(activeAfterRevert.map((c) => c.id), isNot(contains(swappedId)));
    },
  );

  testWidgets(
    'aborts commit when currentUserId changes while CheckinRitualScreen is open',
    (tester) async {
      final rec = _buildDueRec(
        db: db,
        now: fixedNow,
        challenges: db.generateAdaptiveChallengesV2(
          weekStart: DateTime(2026, 5, 20),
          userId: 'default_user',
          proteinTargetG: 140,
          dailyCalorieTargetKcal: 2100,
          goalType: GoalType.fatLoss,
          dietType: 'vegetarian',
          limit: 3,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => fixedNow),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: CheckinRitualScreen(recommendationV2: rec),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('checkin_continue_step2_btn')));
      await tester.pumpAndSettle();

      // Switch tenant while screen is open.
      db.setUserId('other_user');

      await tester.tap(find.byKey(const Key('checkin_accept_btn')));
      await tester.pumpAndSettle();

      expect(
        db.challengesDao.getActiveChallenges(userId: 'other_user'),
        isEmpty,
      );
    },
  );
}
