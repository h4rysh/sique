import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/presentation/screens/onboarding/cards/card_04_activity_training.dart';
import 'package:sique/presentation/screens/onboarding/cards/card_05_diet_preferences.dart';
import 'package:sique/presentation/screens/onboarding/cards/card_06_tdee_blueprint.dart';
import 'package:sique/presentation/screens/onboarding/steps/onboarding_question_steps.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/onboarding/welcome_metabolic_hero.dart';
import 'package:sique/presentation/widgets/sique_tonal_card.dart';
import 'package:sique/presentation/widgets/sique_weight_ruler.dart';
import 'package:sique/presentation/widgets/weight_trend_card.dart';

void main() {
  group('Onboarding UI Polish & Spatial Motion', () {
    testWidgets(
      'SiqueTonalCard preserves crisp dark-ink gradient for Light Mode primary CTAs',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => SiqueTonalCard(
                  backgroundColor: context.sc.buttonBackground,
                  onTap: () {},
                  child: const Text('Continue'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final containers = tester.widgetList<Container>(find.byType(Container));
        final ctaContainer = containers.firstWhere((c) {
          final dec = c.decoration;
          return dec is BoxDecoration && dec.gradient is LinearGradient;
        });
        final gradient =
            (ctaContainer.decoration as BoxDecoration).gradient!
                as LinearGradient;
        expect(gradient.colors.last.computeLuminance(), lessThan(0.1));
      },
    );

    testWidgets(
      'WelcomeMetabolicHero switches pillars smoothly and stays test-safe',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(body: WelcomeMetabolicHero()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('ADAPTIVE TARGETS'), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('Show ADHERENCE-NEUTRAL'));
        await tester.pumpAndSettle();
        expect(find.text('ADHERENCE-NEUTRAL'), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('Show CALORIE SHIFTING'));
        await tester.pumpAndSettle();
        expect(find.text('CALORIE SHIFTING'), findsOneWidget);
      },
    );

    testWidgets('Step09DietStaples opens oil & allergies sheet cleanly', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      String? selectedOil;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Step09DietStaples(
              initialDietType: 'non_veg',
              initialStaple: 'balanced',
              initialOilDefault: 'standard',
              initialAllergies: const {},
              onChanged:
                  ({
                    required dietType,
                    required staplePreference,
                    required oilDefault,
                    required allergies,
                  }) {
                    selectedOil = oilDefault;
                  },
              onNext: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('onboarding_oil_allergies_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Cooking oil & allergies'), findsOneWidget);

      await tester.tap(find.text('Light (1 tsp)'));
      await tester.pumpAndSettle();
      expect(selectedOil, equals('low'));
    });

    testWidgets(
      'Card04ActivityTraining renders 0..7 in a 4x2 grid with >=48dp touch targets',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Card04ActivityTraining(
                initialActivity: 'moderate',
                initialWorkoutDays: const {1, 3, 5},
                onActivityTrainingChanged:
                    ({required dailyActivity, required workoutDays}) {},
                onNext: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final r0 = tester.getRect(find.text('0'));
        final r3 = tester.getRect(find.text('3'));
        final r4 = tester.getRect(find.text('4'));
        final r7 = tester.getRect(find.text('7'));

        expect(r0.center.dy, closeTo(r3.center.dy, 2.0));
        expect(r4.center.dy, closeTo(r7.center.dy, 2.0));
        expect(r4.center.dy, greaterThan(r0.center.dy + 20.0));

        final pill4 = tester.getSize(
          find.bySemanticsLabel('4 training days per week'),
        );
        expect(pill4.height, greaterThanOrEqualTo(48.0));
      },
    );

    testWidgets(
      'Card05DietPreferences normalizes standard -> non_veg, shows semantic food icons, and forwards origin',
      (tester) async {
        Offset? capturedOrigin;
        String? emittedDiet;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Card05DietPreferences(
                initialDietType: 'standard',
                initialStaple: 'balanced',
                initialProteinPref: ProteinPreference.high,
                initialOilDefault: 'standard',
                onPreferencesChanged:
                    ({
                      required dietType,
                      required staplePreference,
                      required proteinPreference,
                      required oilDefault,
                    }) {
                      emittedDiet = dietType;
                    },
                onNext: () {},
                onNextWithOrigin: (origin) => capturedOrigin = origin,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.egg_alt_rounded), findsWidgets);
        expect(find.byIcon(Icons.bakery_dining_rounded), findsOneWidget);
        expect(find.byIcon(Icons.rice_bowl_rounded), findsOneWidget);

        final nonVegSemantics = tester.getSemantics(
          find.bySemanticsLabel('Non-Veg'),
        );
        expect(
          nonVegSemantics.flagsCollection.isSelected,
          equals(Tristate.isTrue),
        );

        await tester.tap(
          find.byKey(const Key('onboarding_card_5_continue_btn')),
        );
        await tester.pumpAndSettle();

        expect(emittedDiet, equals('non_veg'));
        expect(capturedOrigin, isNotNull);
      },
    );

    testWidgets(
      'SiqueWeightRuler syncs initial scroll offset accurately after mount',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: SiqueWeightRuler(
                value: 70.0,
                minValue: 30.0,
                maxValue: 200.0,
                unitLabel: 'kg',
                onChanged: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable),
        );
        expect(scrollable.position.pixels, closeTo(4800.0, 1.0));
      },
    );

    testWidgets(
      'Card06TdeeBlueprint renders pure typographic editorial layout under normal and reduced motion',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        for (final disableAnimations in [false, true]) {
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(disableAnimations: disableAnimations),
              child: MaterialApp(
                theme: AppTheme.darkTheme,
                home: Scaffold(
                  body: Card06TdeeBlueprint(
                    isActive: true,
                    tdeeKcal: 2663,
                    bmrKcal: 1709,
                    targetCalories: 2251,
                    proteinGrams: 150,
                    carbsGrams: 255,
                    fatGrams: 70,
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
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Your daily target'), findsOneWidget);
          expect(find.text('150g'), findsOneWidget);
          expect(find.text('255g'), findsOneWidget);
          expect(find.text('70g'), findsOneWidget);
          expect(
            find.byKey(const Key('blueprint_fine_tune_btn')),
            findsOneWidget,
          );
        }
      },
    );

    testWidgets(
      'WeightTrendCard compact empty state stays clean without redundant labels',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: WeightTrendCard(
                compact: true,
                latestTrendPoint: null,
                onLogWeightTap: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('–'), findsOneWidget);
        expect(find.text('kg'), findsOneWidget);
        expect(find.text('Tap to log'), findsOneWidget);
        expect(find.text('No entries yet'), findsNothing);
      },
    );
  });
}
