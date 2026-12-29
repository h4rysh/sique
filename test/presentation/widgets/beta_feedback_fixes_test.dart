import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/domain/models/food_models.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/providers/plate_staging_provider.dart';
import 'package:sique/presentation/screens/onboarding/steps/onboarding_question_steps.dart';
import 'package:sique/presentation/screens/plate_serving_sheet.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/dashboard_weekly_challenges_card.dart';
import 'package:sique/presentation/widgets/food/staging_plate_sheet.dart';
import 'package:sique/presentation/widgets/timeline_food_card.dart';
import 'package:sique/presentation/widgets/timeline_hour_slot.dart';
import 'package:sique/presentation/widgets/weekly_challenge_card.dart';

class _StaticChallengesNotifier extends WeeklyChallengesNotifier {
  _StaticChallengesNotifier(this._items);
  final List<WeeklyChallengeModel> _items;

  @override
  List<WeeklyChallengeModel> build() => _items;
}

class _CapturingFoodLogsNotifier extends DailyFoodLogsNotifier {
  final List<FoodLogEntry> addedEntries = [];

  @override
  List<FoodLogEntry> build() => const [];

  @override
  List<int> addEntriesBatch(List<FoodLogEntry> entries) {
    addedEntries.addAll(entries);
    return List.generate(entries.length, (i) => i + 1);
  }
}

WeeklyChallengeModel _challenge({
  required String id,
  required String title,
  required double current,
  required double target,
  ChallengeType type = ChallengeType.proteinAnchor,
  bool isWildcard = false,
}) {
  final start = DateTime(2026, 12, 22);
  return WeeklyChallengeModel(
    id: id,
    type: type,
    title: title,
    description: 'Test challenge description',
    targetMetric: 'days',
    targetValue: target,
    currentValue: current,
    unit: 'days',
    weekStartDate: start,
    weekEndDate: start.add(const Duration(days: 6)),
    createdAt: start,
    isWildcard: isWildcard,
  );
}

const _sampleFood = FoodItem(
  id: 1,
  uuid: 'food_beta_1',
  name: 'Egg Curry (2 Boiled Eggs)',
  category: 'Protein',
  region: 'Pan-India',
  caloriesPer100g: 160,
  proteinPer100g: 11,
  carbsPer100g: 5,
  fatPer100g: 10,
  fiberPer100g: 1,
  iconSvg: 'i1.svg',
  source: 'IFCT',
  aliases: 'egg curry',
);

const _sampleUnit = PortionUnit(
  id: 1,
  foodId: 1,
  unitName: '1 Katori (180g)',
  gramsPerUnit: 180,
  isDefault: true,
);

void main() {
  group(
    'Track 2 — Fat-loss protein reference weight & 1.4/1.8/2.2 presets',
    () {
      test(
        'resolveProteinReferenceWeightKg uses targetWeightKg in fat loss',
        () {
          expect(
            UserProfile.resolveProteinReferenceWeightKg(
              goalType: GoalType.fatLoss,
              currentWeightKg: 105,
              targetWeightKg: 75,
            ),
            75,
          );
          expect(
            UserProfile.resolveProteinReferenceWeightKg(
              goalType: GoalType.muscleGain,
              currentWeightKg: 70,
              targetWeightKg: 80,
            ),
            70,
          );
          expect(
            UserProfile.resolveProteinReferenceWeightKg(
              goalType: GoalType.maintenance,
              currentWeightKg: 70,
              targetWeightKg: 65,
            ),
            70,
          );
        },
      );

      test('fat loss 105kg -> 75kg produces 105/135/165g daily protein', () {
        const baseProfile = UserProfile(
          id: 'u1',
          name: 'Tester',
          currentWeightKg: 105,
          targetWeightKg: 75,
          heightCm: 175,
          age: 28,
          isMale: true,
          goalType: GoalType.fatLoss,
          programMode: ProgramMode.coached,
          weeklyRateOfChangePct: -0.5,
          proteinPreference: ProteinPreference.moderate,
          calorieFloor: 1500,
          baselineExpenditureKcal: 2600,
        );

        expect(
          baseProfile.calculateTargetMacros(2600).proteinGrams,
          closeTo(105, 0.1),
        );
        expect(
          baseProfile
              .copyWith(proteinPreference: ProteinPreference.high)
              .calculateTargetMacros(2600)
              .proteinGrams,
          closeTo(135, 0.1),
        );
        expect(
          baseProfile
              .copyWith(proteinPreference: ProteinPreference.extraHigh)
              .calculateTargetMacros(2600)
              .proteinGrams,
          closeTo(165, 0.1),
        );
      });

      testWidgets(
        'Step10Protein shows goal-weight grams and explanation during fat loss',
        (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: Step10Protein(
                  currentWeightKg: 105,
                  goalType: GoalType.fatLoss,
                  targetWeightKg: 75,
                  proteinPreference: ProteinPreference.high,
                  onProteinSelected: (_) {},
                  onRevealBlueprint: (_) {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.textContaining('105g/day'), findsOneWidget);
          expect(find.textContaining('135g/day'), findsOneWidget);
          expect(find.textContaining('165g/day'), findsOneWidget);
          expect(
            find.textContaining('Calculated for your 75 kg goal weight'),
            findsOneWidget,
          );
        },
      );
    },
  );

  group('Track 3 — Retroactive meal & time selection + timeline polish', () {
    testWidgets(
      'StagingPlateSheet meal pill shifts time to 8:30 AM and commits meal',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        final logsNotifier = _CapturingFoodLogsNotifier();

        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            dailyFoodLogsProvider.overrideWith(() => logsNotifier),
          ],
        );
        addTearDown(container.dispose);
        container
            .read(plateStagingProvider.notifier)
            .addItem(_sampleFood, unit: _sampleUnit, quantity: 1.0);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: StagingPlateSheet(
                  mealType: MealType.dinner,
                  loggedAt: DateTime(2026, 12, 28, 21, 15),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('9:15 PM'), findsOneWidget);

        await tester.tap(find.byKey(const Key('staging_meal_pill_breakfast')));
        await tester.pumpAndSettle();
        expect(find.text('8:30 AM'), findsOneWidget);

        await tester.tap(find.textContaining('Log 1 Item'));
        await tester.pumpAndSettle();

        expect(logsNotifier.addedEntries, hasLength(1));
        expect(logsNotifier.addedEntries.first.mealType, MealType.breakfast);
        expect(logsNotifier.addedEntries.first.loggedAt.hour, 8);
        expect(logsNotifier.addedEntries.first.loggedAt.minute, 30);
      },
    );

    testWidgets(
      'PlateServingSheet exposes tappable time pill and updates custom time',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: PlateServingSheet(
                  food: _sampleFood,
                  portionUnits: const [_sampleUnit],
                  macroTargets: const MacroTargets(
                    calories: 2000,
                    proteinGrams: 135,
                    carbsGrams: 220,
                    fatGrams: 60,
                  ),
                  initialLoggedAt: DateTime(2026, 12, 28, 20, 0),
                  initialMealType: MealType.dinner,
                  onDetailedConfirm:
                      ({
                        required food,
                        required unit,
                        required quantity,
                        required oilModifier,
                        required mealType,
                        required loggedAt,
                      }) {},
                  onLogConfirmed:
                      ({
                        required unit,
                        required quantity,
                        required oilModifier,
                        required loggedAt,
                      }) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('plate_serving_time_picker_btn')),
          findsOneWidget,
        );
        expect(find.text('8:00 PM'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('plate_serving_time_picker_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(TimePickerDialog), findsOneWidget);

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        // Change meal via header selector — custom time (8:00 PM) stays locked.
        await tester.tap(find.text('Dinner'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Breakfast'));
        await tester.pumpAndSettle();
        expect(find.text('8:00 PM'), findsOneWidget);
      },
    );

    testWidgets(
      'TimelineHourSlot shows meal badge and TimelineFoodCard shows full title + meal metadata',
      (tester) async {
        final entry = FoodLogEntry(
          id: 1,
          date: '2026-12-28',
          mealType: MealType.breakfast,
          foodId: 1,
          foodName: 'Egg Curry (2 Boiled Eggs)',
          servingQuantity: 1,
          unitName: '1 Katori (180g)',
          gramWeight: 180,
          calories: 390,
          protein: 19.4,
          carbs: 9.8,
          fat: 30.6,
          fiber: 1.5,
          oilModifier: OilModifier.standard,
          loggedAt: DateTime(2026, 12, 28, 8, 30),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Column(
                children: [
                  TimelineHourSlot(
                    hour: 8,
                    entries: [entry],
                    isCollapsed: false,
                    onAddTap: () {},
                    onEntryTap: (_) {},
                    onEntryDelete: (_) {},
                  ),
                  TimelineFoodCard(entry: entry, onTap: () {}, onDelete: () {}),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Breakfast'), findsOneWidget);
        // Standalone TimelineFoodCard shows meal metadata; grouped TimelineHourSlot
        // omits duplicate meal prefix when all entries share the slot header badge.
        expect(find.textContaining('Breakfast · 8:30 AM'), findsOneWidget);
        expect(
          find.textContaining('8:30 AM · 1 Katori (180g)'),
          findsNWidgets(2),
        );
        expect(find.text('Egg Curry (2 Boiled Eggs)'), findsNWidgets(2));
      },
    );
  });

  group('Track 4 & 5 — Dashboard Challenges card & footer polish', () {
    testWidgets(
      'DashboardWeeklyChallengesCard displays 3 mini rings and invokes onTap',
      (tester) async {
        var tapped = false;
        final challenges = [
          _challenge(
            id: 'c1',
            title: 'Consistent Logging',
            current: 2,
            target: 5,
          ),
          _challenge(id: 'c2', title: 'Protein Anchor', current: 3, target: 3),
          _challenge(
            id: 'c3',
            title: 'Fiber Builder',
            current: 1,
            target: 4,
            type: ChallengeType.fiberBuilder,
            isWildcard: true,
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              weeklyChallengesProvider.overrideWith(
                () => _StaticChallengesNotifier(challenges),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: DashboardWeeklyChallengesCard(onTap: () => tapped = true),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Weekly Challenges'), findsOneWidget);
        expect(find.text('1 / 3'), findsOneWidget);
        expect(find.text('2/5'), findsOneWidget);
        expect(find.text('3/3'), findsOneWidget);
        expect(find.text('1/4'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('dashboard_weekly_challenges_card')),
        );
        await tester.pump();
        expect(tapped, isTrue);
      },
    );

    testWidgets(
      'DashboardWeeklyChallengesCard hides cleanly when no challenges exist',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              weeklyChallengesProvider.overrideWith(
                () => _StaticChallengesNotifier(const []),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const Scaffold(body: DashboardWeeklyChallengesCard()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Weekly Challenges'), findsNothing);
      },
    );

    testWidgets(
      'WeeklyChallengesSection renders 2-line footer with progress and hints',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        final challenges = [
          _challenge(
            id: 'c1',
            title: '3 Balanced Meals Day',
            current: 0,
            target: 1,
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              weeklyChallengesProvider.overrideWith(
                () => _StaticChallengesNotifier(challenges),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const Scaffold(body: WeeklyChallengesSection()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('0 of 1 days · Tap for food hints'), findsOneWidget);
      },
    );
  });
}
