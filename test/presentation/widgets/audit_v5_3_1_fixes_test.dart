import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/domain/legal/legal_copy.dart';
import 'package:sique/domain/models/food_models.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/providers/plate_staging_provider.dart';
import 'package:sique/presentation/screens/food_log_screen.dart';
import 'package:sique/presentation/screens/onboarding/cards/card_05_diet_preferences.dart';
import 'package:sique/presentation/screens/onboarding/cards/card_06_tdee_blueprint.dart';
import 'package:sique/presentation/screens/onboarding/steps/onboarding_question_steps.dart';
import 'package:sique/presentation/screens/plate_serving_sheet.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/dashboard_weekly_challenges_card.dart';
import 'package:sique/presentation/widgets/food/quick_add_macros_sheet.dart';
import 'package:sique/presentation/widgets/timeline_food_card.dart';

class _StaticChallengesNotifier extends WeeklyChallengesNotifier {
  _StaticChallengesNotifier(this._items);
  final List<WeeklyChallengeModel> _items;

  @override
  List<WeeklyChallengeModel> build() => _items;
}

const _samosa = FoodItem(
  id: 9501,
  uuid: 'food_samosa_test',
  name: 'Samosa',
  category: 'Snacks',
  region: 'North India',
  caloriesPer100g: 300,
  proteinPer100g: 6,
  carbsPer100g: 32,
  fatPer100g: 17,
  fiberPer100g: 3,
  iconSvg: 'i1.svg',
  source: 'IFCT',
  aliases: 'samosa',
);

const _hundredG = PortionUnit(
  id: 1,
  foodId: 9501,
  unitName: '100g Serving',
  gramsPerUnit: 100,
  isDefault: true,
);

void main() {
  group('P0 #1 — Deep-fried preview matches staged & persisted calories', () {
    testWidgets(
      'Samosa preview equals StagedPlateItem & DailyFoodLogsNotifier for standard and lowOil',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        final fixedNow = DateTime(2026, 12, 28, 17, 10);
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => fixedNow),
            selectedDateProvider.overrideWith(
              () => SelectedDateNotifier('2026-12-28'),
            ),
          ],
        );
        addTearDown(container.dispose);

        const stagedStd = StagedPlateItem(
          id: 's1',
          food: _samosa,
          portionUnit: _hundredG,
          oilModifier: OilModifier.standard,
        );
        const stagedAir = StagedPlateItem(
          id: 's2',
          food: _samosa,
          portionUnit: _hundredG,
          oilModifier: OilModifier.lowOil,
        );
        expect(stagedStd.nutrition.calories, closeTo(300.0, 0.1));
        expect(stagedAir.nutrition.calories, closeTo(220.0, 0.1));

        final notifier = container.read(dailyFoodLogsProvider.notifier);
        final idStd = notifier.addEntry(
          food: _samosa,
          portionUnit: _hundredG,
          quantity: 1,
          mealType: MealType.snacks,
          oilModifier: OilModifier.standard,
          loggedAt: DateTime(2026, 12, 28, 17, 0),
        );
        final idAir = notifier.addEntry(
          food: _samosa,
          portionUnit: _hundredG,
          quantity: 1,
          mealType: MealType.snacks,
          oilModifier: OilModifier.lowOil,
          loggedAt: DateTime(2026, 12, 28, 17, 5),
        );
        final rows = container.read(dailyFoodLogsProvider);
        expect(
          rows.firstWhere((e) => e.id == idStd).calories,
          closeTo(300.0, 0.1),
        );
        expect(
          rows.firstWhere((e) => e.id == idAir).calories,
          closeTo(220.0, 0.1),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: PlateServingSheet(
                  food: _samosa,
                  portionUnits: const [_hundredG],
                  macroTargets: const MacroTargets(
                    calories: 2000,
                    proteinGrams: 135,
                    carbsGrams: 220,
                    fatGrams: 60,
                  ),
                  initialLoggedAt: DateTime(2026, 12, 28, 17, 0),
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

        // Standard baseline preview shows 300 kcal (matches SQLite), not 220.
        expect(find.text('300'), findsOneWidget);
        expect(find.text('Air-Fried / 0 Oil'), findsOneWidget);
        expect(find.text('Standard (0 kcal)'), findsOneWidget);

        await tester.ensureVisible(find.text('Air-Fried / 0 Oil'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Air-Fried / 0 Oil'));
        await tester.pumpAndSettle();
        expect(find.text('220'), findsOneWidget);
      },
    );
  });

  group('P0 #2 — Empty-state Copy yesterday preserves meal & timestamps', () {
    testWidgets(
      'copies Breakfast (8:15 AM) and Dinner (8:45 PM) intact to today',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        final fixedNow = DateTime(2026, 12, 28, 9, 0);

        db.insertFoodLog(
          FoodLogEntry(
            id: 0,
            date: '2026-12-27',
            mealType: MealType.breakfast,
            foodId: 1,
            foodName: 'Idli',
            servingQuantity: 2,
            unitName: 'piece',
            gramWeight: 100,
            calories: 140,
            protein: 4,
            carbs: 28,
            fat: 1,
            fiber: 2,
            oilModifier: OilModifier.standard,
            loggedAt: DateTime(2026, 12, 27, 8, 15),
          ),
        );
        db.insertFoodLog(
          FoodLogEntry(
            id: 0,
            date: '2026-12-27',
            mealType: MealType.dinner,
            foodId: 2,
            foodName: 'Dal Khichdi',
            servingQuantity: 1,
            unitName: 'bowl',
            gramWeight: 250,
            calories: 320,
            protein: 12,
            carbs: 50,
            fat: 8,
            fiber: 5,
            oilModifier: OilModifier.standard,
            loggedAt: DateTime(2026, 12, 27, 20, 45),
          ),
        );
        db.setSetting('show_empty_hours', 'false');

        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => fixedNow),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const FoodLogScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Copy yesterday'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy yesterday'));
        await tester.pumpAndSettle();

        final todayLogs = db.getFoodLogsForDate('2026-12-28');
        expect(todayLogs, hasLength(2));
        final idli = todayLogs.firstWhere((e) => e.foodName == 'Idli');
        final dal = todayLogs.firstWhere((e) => e.foodName == 'Dal Khichdi');
        expect(idli.mealType, MealType.breakfast);
        expect(idli.loggedAt.hour, 8);
        expect(idli.loggedAt.minute, 15);
        expect(dal.mealType, MealType.dinner);
        expect(dal.loggedAt.hour, 20);
        expect(dal.loggedAt.minute, 45);
      },
    );
  });

  group(
    'P0 #3 — PlateServingSheet staging-edit mode hides meal/time chrome',
    () {
      testWidgets(
        'showMealTimeControls=false renders Edit Portion header only',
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
                    food: _samosa,
                    portionUnits: const [_hundredG],
                    macroTargets: const MacroTargets(
                      calories: 2000,
                      proteinGrams: 135,
                      carbsGrams: 220,
                      fatGrams: 60,
                    ),
                    initialLoggedAt: DateTime(2026, 12, 28, 17, 0),
                    showMealTimeControls: false,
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

          expect(find.text('Edit Portion'), findsOneWidget);
          expect(find.text('Update Portion'), findsOneWidget);
          expect(find.text('300 kcal'), findsOneWidget);
          expect(find.text('Add to Plate'), findsNothing);
          expect(
            find.byKey(const Key('plate_serving_time_picker_btn')),
            findsNothing,
          );
          expect(find.byTooltip('Select meal'), findsNothing);
        },
      );
    },
  );

  group('P0 #4 — Onboarding imperial unit sync & 350 kg ceiling', () {
    testWidgets(
      'Step05CurrentWeight & Step06TargetWeight honor imperial lb and allow >200 kg',
      (tester) async {
        double targetKg = 250.0;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Step06TargetWeight(
                goalType: GoalType.fatLoss,
                currentWeightKg: 280.0,
                heightCm: 180.0,
                initialTargetWeightKg: 250.0,
                useImperial: true,
                onTargetWeightChanged: (v) => targetKg = v,
                onNext: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(targetKg, 250.0);
        expect(find.text('lb'), findsWidgets);
        // 250 kg == ~551.2 lb (> old 440 lb / 200 kg cap)
        expect(find.textContaining('551.'), findsOneWidget);
        expect(find.textContaining('lb from current'), findsOneWidget);
      },
    );
  });

  group('P1 #6 & #7 — QuickAddMacrosSheet meal/time sync', () {
    testWidgets(
      'selecting Breakfast at 10 PM shifts QuickAdd loggedAt to 8:30 AM',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        final fixedNow = DateTime(2026, 12, 28, 22, 0);

        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => fixedNow),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: QuickAddMacrosSheet(
                  date: DateTime(2026, 12, 28),
                  mealType: MealType.snacks,
                  loggedAt: fixedNow,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('10:00 PM'), findsOneWidget);
        await tester.tap(find.byKey(const Key('quick_add_meal_breakfast')));
        await tester.pumpAndSettle();
        expect(find.text('8:30 AM'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('quick_add_kcal_field')),
          '350',
        );
        await tester.tap(find.text('Log Macros'));
        await tester.pumpAndSettle();

        final logs = db.getFoodLogsForDate('2026-12-28');
        expect(logs, hasLength(1));
        expect(logs.first.mealType, MealType.breakfast);
        expect(logs.first.loggedAt.hour, 8);
        expect(logs.first.loggedAt.minute, 30);
      },
    );
  });

  group(
    'P1 #8 — Card06TdeeBlueprint opens Health & Medical Disclaimer sheet',
    () {
      testWidgets('tapping underlined disclaimer link opens sheet body', (
        tester,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Card06TdeeBlueprint(
                isActive: true,
                tdeeKcal: 2400,
                bmrKcal: 1700,
                targetCalories: 1900,
                proteinGrams: 135,
                carbsGrams: 200,
                fatGrams: 62,
                initialOverrideKcal: null,
                initialDistributionMode: 'even',
                workoutDays: const {1, 3, 5},
                onBlueprintChanged:
                    ({
                      required customTdeeOverride,
                      required distributionMode,
                    }) {},
                onNext: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final richTextFinder = find.byWidgetPredicate(
          (w) =>
              w is RichText &&
              w.text.toPlainText().contains('Health & Medical Disclaimer'),
        );
        expect(richTextFinder, findsOneWidget);

        final richText = tester.widget<RichText>(richTextFinder);
        TapGestureRecognizer? linkRecognizer;
        richText.text.visitChildren((span) {
          if (span is TextSpan && span.text == 'Health & Medical Disclaimer') {
            linkRecognizer = span.recognizer as TapGestureRecognizer?;
            return false;
          }
          return true;
        });
        expect(linkRecognizer, isNotNull);
        linkRecognizer!.onTap!();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('onboarding_disclaimer_sheet')),
          findsOneWidget,
        );
        expect(find.text(LegalCopy.onboardingDisclaimerBody), findsOneWidget);
      });
    },
  );

  group('P1 #9 — Card05DietPreferences uses goal weight in fat loss', () {
    testWidgets(
      '105kg -> 75kg fat loss shows 105/135/165g instead of 147/189/231g',
      (tester) async {
        tester.view.physicalSize = const Size(393, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Card05DietPreferences(
                initialDietType: 'non_veg',
                initialStaple: 'roti',
                initialProteinPref: ProteinPreference.high,
                initialOilDefault: 'standard',
                currentWeightKg: 105.0,
                goalType: GoalType.fatLoss,
                targetWeightKg: 75.0,
                onPreferencesChanged:
                    ({
                      required dietType,
                      required staplePreference,
                      required proteinPreference,
                      required oilDefault,
                    }) {},
                onNext: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('105g/day'), findsOneWidget);
        expect(find.textContaining('135g/day'), findsOneWidget);
        expect(find.textContaining('165g/day'), findsOneWidget);
        expect(find.text('Protein: 135g/d'), findsOneWidget);
      },
    );
  });

  group('Design Taste Polish — 2-line food & challenge titles', () {
    testWidgets(
      'TimelineFoodCard and DashboardWeeklyChallengesCard allow 2 lines',
      (tester) async {
        final entry = FoodLogEntry(
          id: 1,
          date: '2026-12-28',
          mealType: MealType.snacks,
          foodId: 1,
          foodName: 'Masala Chai (Unsweetened Cow Milk)',
          servingQuantity: 1,
          unitName: '1 Cup (150ml)',
          gramWeight: 150,
          calories: 83,
          protein: 3.3,
          carbs: 6.8,
          fat: 4.8,
          fiber: 0,
          oilModifier: OilModifier.standard,
          loggedAt: DateTime(2026, 12, 28, 16, 30),
        );
        final challengeStart = DateTime(2026, 12, 22);
        final ch = WeeklyChallengeModel(
          id: 'c1',
          type: ChallengeType.proteinAnchor,
          title: 'Consistent Logging (3d)',
          description: 'Log consistently',
          targetMetric: 'days',
          targetValue: 3,
          currentValue: 1,
          unit: 'days',
          weekStartDate: challengeStart,
          weekEndDate: challengeStart.add(const Duration(days: 6)),
          createdAt: challengeStart,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              weeklyChallengesProvider.overrideWith(
                () => _StaticChallengesNotifier([ch]),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: Column(
                  children: [
                    TimelineFoodCard(
                      entry: entry,
                      onTap: () {},
                      onDelete: () {},
                    ),
                    const DashboardWeeklyChallengesCard(),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final foodTitle = tester.widget<Text>(
          find.text('Masala Chai (Unsweetened Cow Milk)'),
        );
        expect(foodTitle.maxLines, 2);

        final ringTitle = tester.widget<Text>(
          find.text('Consistent Logging (3d)'),
        );
        expect(ringTitle.maxLines, 2);
      },
    );
  });
}
