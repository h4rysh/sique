import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/domain/models/food_models.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/presentation/providers/core_providers.dart';
import 'package:sique/presentation/providers/strategy_providers.dart';
import 'package:sique/presentation/screens/onboarding/steps/onboarding_step_scaffold.dart';
import 'package:sique/presentation/screens/onboarding/welcome_screen.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/date_carousel_ribbon.dart';
import 'package:sique/presentation/widgets/onboarding/wizard_input_tiles.dart';
import 'package:sique/presentation/widgets/sique_controls.dart';
import 'package:sique/presentation/widgets/sique_rolling_digits.dart';
import 'package:sique/presentation/widgets/strategy/goal_and_metabolic_hero_card.dart';
import 'package:sique/presentation/widgets/timeline_food_card.dart';
import 'package:sique/presentation/widgets/weight_trend_card.dart';

double _contrastRatio(Color fg, Color bg) {
  final l1 = fg.computeLuminance();
  final l2 = bg.computeLuminance();
  final hi = math.max(l1, l2);
  final lo = math.min(l1, l2);
  return (hi + 0.05) / (lo + 0.05);
}

Widget _wrap(
  Widget child, {
  Brightness brightness = Brightness.dark,
  double textScale = 1.0,
  bool disableAnimations = false,
}) {
  return MaterialApp(
    theme: brightness == Brightness.dark
        ? AppTheme.darkTheme
        : AppTheme.lightTheme,
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        textScaler: TextScaler.linear(textScale),
        disableAnimations: disableAnimations,
      ),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  group('Wave B1: WCAG AA contrast tokens', () {
    test('dark onAccent passes >= 4.5:1 on accent, success, and errorText', () {
      const dark = SiqueColors.dark;
      expect(dark.onAccent, const Color(0xFF000000));
      expect(_contrastRatio(dark.onAccent, dark.accent), greaterThan(4.5));
      expect(_contrastRatio(dark.onAccent, dark.success), greaterThan(4.5));
      expect(_contrastRatio(dark.onAccent, dark.errorText), greaterThan(4.5));
    });

    test('light and dark errorText pass >= 4.5:1 on elevated surfaces', () {
      const light = SiqueColors.light;
      const dark = SiqueColors.dark;
      expect(
        _contrastRatio(light.errorText, light.background),
        greaterThan(4.5),
      );
      expect(
        _contrastRatio(light.errorText, light.cardElevated),
        greaterThan(4.5),
      );
      expect(
        _contrastRatio(light.errorText, light.chipBackground),
        greaterThan(4.5),
      );
      expect(
        _contrastRatio(dark.errorText, dark.cardElevated),
        greaterThan(4.5),
      );
      expect(
        _contrastRatio(dark.errorText, dark.chipBackground),
        greaterThan(4.5),
      );
    });
  });

  group('Wave B2 & B3: 48dp targets and 2.0x text scaling', () {
    testWidgets('OnboardingUnitToggle and WizardUnitPill meet 48dp height', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OnboardingUnitToggle(
                firstLabel: 'kg',
                secondLabel: 'lb',
                isFirstSelected: true,
                onSelectFirst: () {},
                onSelectSecond: () {},
              ),
              const SizedBox(height: 16),
              WizardSmallChoiceChip(label: 'cm', selected: true, onTap: () {}),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.getSize(find.text('kg')).height, greaterThan(0));
      expect(
        tester.getSize(find.byType(OnboardingUnitToggle)).height,
        greaterThanOrEqualTo(48.0),
      );
      expect(
        tester.getSize(find.byType(WizardSmallChoiceChip)).height,
        greaterThanOrEqualTo(48.0),
      );
    });

    testWidgets('SiqueButton handles 2.0x text scaling without overflow', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          Padding(
            padding: const EdgeInsets.all(16),
            child: SiqueButton(
              label: 'Save & Continue Strategy',
              onPressed: () {},
            ),
          ),
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(SiqueButton)).height,
        greaterThanOrEqualTo(52.0),
      );
    });

    testWidgets('WelcomeScreen handles 2.0x text scaling without overflow', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(390, 844),
              textScaler: TextScaler.linear(2.0),
              disableAnimations: true,
            ),
            child: WelcomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('DateCarouselRibbon handles 2.0x text scaling cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          DateCarouselRibbon(
            selectedDate: DateTime(2026, 6, 15),
            onDateSelected: (_) {},
          ),
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('WeightTrendCard compact empty state handles 2.0x text scale', (
      tester,
    ) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: _wrap(
            SizedBox(
              width: 180,
              child: WeightTrendCard(
                compact: true,
                latestTrendPoint: null,
                onLogWeightTap: () {},
              ),
            ),
            textScale: 2.0,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('Wave B4: Opacity removal, reduced motion & O(1) schedule watch', () {
    testWidgets('SiqueRollingDigits renders without Opacity widgets', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const SiqueRollingDigits(
            text: '1,420',
            numericValue: 1420,
            style: TextStyle(),
          ),
        ),
      );
      await tester.pumpWidget(
        _wrap(
          const SiqueRollingDigits(
            text: '1,850',
            numericValue: 1850,
            style: TextStyle(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(Opacity), findsNothing);
    });

    testWidgets(
      'TimelineFoodCard fires onArrivalHighlightComplete under reduced motion',
      (tester) async {
        var completed = false;
        final entry = FoodLogEntry(
          id: 1,
          date: '2026-06-15',
          mealType: MealType.lunch,
          foodId: 1,
          foodName: 'Oats',
          servingQuantity: 1,
          unitName: 'bowl',
          gramWeight: 100,
          calories: 389,
          protein: 16.9,
          carbs: 66.3,
          fat: 6.9,
          fiber: 10.6,
          oilModifier: OilModifier.none,
          loggedAt: DateTime(2026, 6, 15, 12, 30),
        );
        await tester.pumpWidget(
          _wrap(
            TimelineFoodCard(
              entry: entry,
              isFreshArrival: true,
              onTap: () {},
              onDelete: () {},
              onArrivalHighlightComplete: () => completed = true,
            ),
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(completed, isTrue);
      },
    );

    testWidgets(
      'GoalAndMetabolicHeroCard does not trigger checkInRecommendationV2Provider',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        db.saveUserProfile(
          const UserProfile(
            id: 'default_user',
            name: 'Test',
            currentWeightKg: 75.0,
            targetWeightKg: 70.0,
            heightCm: 175.0,
            age: 30,
            isMale: true,
            goalType: GoalType.fatLoss,
            programMode: ProgramMode.coached,
            weeklyRateOfChangePct: -0.5,
            proteinPreference: ProteinPreference.high,
            calorieFloor: 1400.0,
            baselineExpenditureKcal: 2400.0,
          ),
        );
        var v2Evaluated = false;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              checkInRecommendationV2Provider.overrideWith((ref) {
                v2Evaluated = true;
                throw StateError('Should not evaluate V2 recommendation');
              }),
            ],
            child: _wrap(
              const SingleChildScrollView(child: GoalAndMetabolicHeroCard()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(v2Evaluated, isFalse);
      },
    );
  });
}
