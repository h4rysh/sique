import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/domain/models/food_models.dart';
import 'package:sique/domain/models/macro_program.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/screens/onboarding/cards/card_07_save_strategy.dart';
import 'package:sique/presentation/screens/plate_serving_sheet.dart';
import 'package:sique/presentation/screens/weight_log_modal.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/date_carousel_ribbon.dart';
import 'package:sique/presentation/widgets/indian_serving_controls.dart';
import 'package:sique/presentation/widgets/plate_metric_dials.dart';
import 'package:sique/presentation/widgets/strategy/seven_day_distribution_chart.dart';
import 'package:sique/presentation/widgets/strategy/strategy_preferences_sheet.dart';
import 'package:sique/presentation/widgets/weekly_challenge_card.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.inMemory();
    db.setUserId('u_qa');
    db.saveUserProfile(
      const UserProfile(
        id: 'u_qa',
        name: 'QA User',
        age: 26,
        isMale: true,
        heightCm: 178,
        currentWeightKg: 75,
        targetWeightKg: 70,
        goalType: GoalType.fatLoss,
        weeklyRateOfChangePct: -0.5,
        programMode: ProgramMode.coached,
        proteinPreference: ProteinPreference.moderate,
        baselineExpenditureKcal: 2400,
        calorieFloor: 1500,
        dietType: 'standard',
      ),
    );
  });

  tearDown(() {
    db.close();
  });

  Widget wrap(Widget child, {double textScale = 1.0}) {
    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 25, 12, 0)),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(390, 844),
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
  }

  testWidgets('DateCarouselRibbon never stacks overlapping header dates', (
    tester,
  ) async {
    final now = DateTime(2026, 12, 25);
    var selected = now;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return DateCarouselRibbon(
                selectedDate: selected,
                now: now,
                onDateSelected: (day) => setState(() => selected = day),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Today'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('day_2026_12_26')));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Today'), findsNothing);
    expect(find.text('Tomorrow'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('day_2026_12_24')));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Tomorrow'), findsNothing);
    expect(find.text('Yesterday'), findsOneWidget);
  });

  testWidgets(
    'WeeklyChallengesDeckCard renders completed count and 2-line ring titles',
    (tester) async {
      final start = DateTime(2026, 12, 21);
      final challenges = [
        WeeklyChallengeModel(
          id: 'c1',
          title: 'Consistent Logging Habit',
          description: 'Log every day',
          type: ChallengeType.scaleCadence,
          targetMetric: 'days',
          targetValue: 3,
          currentValue: 0,
          unit: 'days',
          weekStartDate: start,
          weekEndDate: start.add(const Duration(days: 6)),
          createdAt: start,
        ),
        WeeklyChallengeModel(
          id: 'c2',
          title: 'Balanced Breakfasts',
          description: 'Hit breakfast macros',
          type: ChallengeType.proteinAnchor,
          targetMetric: 'days',
          targetValue: 4,
          currentValue: 4,
          unit: 'days',
          status: ChallengeStatus.completed,
          weekStartDate: start,
          weekEndDate: start.add(const Duration(days: 6)),
          createdAt: start,
        ),
        WeeklyChallengeModel(
          id: 'c3',
          title: '3 Balanced Meals Day',
          description: 'Three solid meals',
          type: ChallengeType.fiberBuilder,
          targetMetric: 'days',
          targetValue: 1,
          currentValue: 0,
          unit: 'days',
          weekStartDate: start,
          weekEndDate: start.add(const Duration(days: 6)),
          createdAt: start,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => DateTime(2026, 12, 25, 12)),
            weeklyChallengesProvider.overrideWith(
              () => _StaticWeeklyChallengesNotifier(challenges),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(
              body: SingleChildScrollView(child: WeeklyChallengesSection()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 / 3 complete'), findsOneWidget);
      expect(find.textContaining('/ 8 days'), findsNothing);

      final ringTitle = tester.widget<Text>(
        find.text('Consistent Logging Habit').first,
      );
      expect(ringTitle.maxLines, 2);
    },
  );

  testWidgets(
    'PlateServingSheet pins top bar, removes IndianServingChips, shows 2x2 oil grid',
    (tester) async {
      const food = FoodItem(
        id: 1,
        uuid: 'food_qa_1',
        name: 'Chicken Breast (Chopped / Diced)',
        category: 'Protein',
        region: 'Global',
        caloriesPer100g: 114,
        proteinPer100g: 22.5,
        carbsPer100g: 0,
        fatPer100g: 2.6,
        fiberPer100g: 0,
        iconSvg: 'i1.svg',
        source: 'IFCT',
        aliases: 'chicken',
      );
      const units = [
        PortionUnit(
          id: 1,
          foodId: 1,
          unitName: 'Small Bowl',
          gramsPerUnit: 80,
          isDefault: true,
        ),
        PortionUnit(
          id: 2,
          foodId: 1,
          unitName: 'Medium Katori',
          gramsPerUnit: 150,
          isDefault: false,
        ),
        PortionUnit(
          id: 3,
          foodId: 1,
          unitName: 'Grams',
          gramsPerUnit: 1,
          isDefault: false,
        ),
      ];

      for (final scale in [1.0, 1.5, 2.0]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(390, 844),
                  textScaler: TextScaler.linear(scale),
                ),
                child: Scaffold(
                  body: PlateServingSheet(
                    food: food,
                    portionUnits: units,
                    macroTargets: const MacroTargets(
                      calories: 2000,
                      proteinGrams: 150,
                      carbsGrams: 200,
                      fatGrams: 65,
                    ),
                    initialLoggedAt: DateTime(2026, 12, 25, 13, 0),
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
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(IndianServingChips), findsNothing);
        expect(find.byType(PlateOilModifierSelector), findsOneWidget);
        expect(find.text('None (0 kcal)'), findsOneWidget);
        expect(find.text('Light (+40 kcal)'), findsOneWidget);
        expect(find.text('Home (+120 kcal)'), findsOneWidget);
        expect(find.text('Rich (+240 kcal)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Card07SaveStrategy uses pure Swiss layout with no donut/filler',
    (tester) async {
      final program = WeeklyMacroProgram(
        id: 'p_qa',
        style: MacroProgramStyle.balanced,
        mode: ProgramMode.coached,
        allocationType: DayAllocationType.even,
        workoutDays: const {1, 3, 5},
        dailyAverageCalories: 1950,
        days: List.generate(
          7,
          (i) => DayMacroTarget(
            dayOfWeek: i + 1,
            dayName: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][i],
            calories: 1950,
            proteinGrams: 150,
            carbsGrams: 195,
            fatGrams: 60,
            isWorkoutDay: i.isEven,
          ),
        ),
        createdAt: DateTime(2026, 12, 21),
        lastCheckInDate: DateTime(2026, 12, 21),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => DateTime(2026, 12, 25, 9)),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Card07SaveStrategy(program: program, onFinish: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Program Ready'), findsOneWidget);
      expect(find.text('1950'), findsOneWidget);
      expect(find.textContaining('No food guilt'), findsNothing);
      expect(find.text('DAILY BASELINE TARGET'), findsNothing);
      expect(
        find.byKey(const Key('onboarding_health_connect_toggle')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('step_24_continue_btn')), findsOneWidget);
    },
  );

  testWidgets(
    'WeightLogModal removes nested border and toggles Fasted/Post-meal exclusively',
    (tester) async {
      await tester.pumpWidget(wrap(const WeightLogModal()));
      await tester.pumpAndSettle();

      final numericField = tester.widget<TextField>(
        find.byType(TextField).first,
      );
      expect(numericField.decoration?.filled, isFalse);
      expect(numericField.decoration?.enabledBorder, InputBorder.none);
      expect(numericField.decoration?.focusedBorder, InputBorder.none);

      await tester.tap(find.text('Fasted'));
      await tester.pumpAndSettle();
      final noteAfterFasted = tester.widget<TextField>(
        find.byType(TextField).last,
      );
      expect(noteAfterFasted.controller?.text, contains('Fasted'));

      await tester.tap(find.text('Post-meal'));
      await tester.pumpAndSettle();
      final noteAfterPostMeal = tester.widget<TextField>(
        find.byType(TextField).last,
      );
      expect(noteAfterPostMeal.controller?.text, contains('Post-meal'));
      expect(noteAfterPostMeal.controller?.text, isNot(contains('Fasted')));
    },
  );

  testWidgets(
    'StrategyPreferencesSection normalizes standard dietType to Non-Veg chip',
    (tester) async {
      expect(
        StrategyPreferencesSection.normalizeDietSlug('standard'),
        'non_veg',
      );
      expect(
        StrategyPreferencesSection.normalizeDietSlug('balanced'),
        'non_veg',
      );
      expect(
        StrategyPreferencesSection.normalizeDietSlug('vegetarian'),
        'pure_veg',
      );

      await tester.pumpWidget(wrap(const StrategyPreferencesSection()));
      await tester.pumpAndSettle();

      final semantics = tester.widget<Semantics>(
        find
            .ancestor(
              of: find.byKey(const Key('strategy_diet_chip_non_veg')),
              matching: find.byType(Semantics),
            )
            .first,
      );
      expect(semantics.properties.selected, isTrue);
    },
  );

  testWidgets(
    'SevenDayDistributionChart does not fill unlogged selected bar with solid accent',
    (tester) async {
      await tester.pumpWidget(wrap(const SevenDayDistributionChart()));
      await tester.pumpAndSettle();

      final containers = tester
          .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .toList();
      final solidAccentFills = containers.where((c) {
        final dec = c.decoration;
        return dec is BoxDecoration &&
            dec.color == AppTheme.darkTheme.extension<SiqueColors>()!.accent;
      });
      expect(solidAccentFills, isEmpty);
    },
  );
}

class _StaticWeeklyChallengesNotifier extends WeeklyChallengesNotifier {
  _StaticWeeklyChallengesNotifier(this._items);
  final List<WeeklyChallengeModel> _items;

  @override
  List<WeeklyChallengeModel> build() => _items;
}
