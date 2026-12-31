import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/domain/models/food_models.dart';
import 'package:sique/presentation/providers/core_providers.dart';
import 'package:sique/presentation/screens/onboarding/steps/onboarding_question_steps.dart';
import 'package:sique/presentation/screens/onboarding/steps/onboarding_step_scaffold.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/food/day_note_banner.dart';
import 'package:sique/presentation/widgets/food/quick_add_macros_sheet.dart';

Widget _wrap360(Widget child, {double textScale = 2.0}) {
  return MaterialApp(
    theme: AppTheme.darkTheme,
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(360, 800),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  group('Wave 3 — 360dp / 2.0x text scaling & 48dp hit targets', () {
    testWidgets(
      'DayNoteAndRepeatsBanner renders without overflow and exposes >=48dp Repeat/Day note targets',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: _wrap360(
              DayNoteAndRepeatsBanner(date: DateTime(2026, 12, 27)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final repeatSize = tester.getSize(
          find
              .ancestor(
                of: find.text('Repeat'),
                matching: find.byType(ConstrainedBox),
              )
              .at(1),
        );
        expect(repeatSize.width, greaterThanOrEqualTo(48));
        expect(repeatSize.height, greaterThanOrEqualTo(48));

        final dayNoteSize = tester.getSize(
          find
              .ancestor(
                of: find.text('Day note'),
                matching: find.byType(ConstrainedBox),
              )
              .at(1),
        );
        expect(dayNoteSize.width, greaterThanOrEqualTo(48));
        expect(dayNoteSize.height, greaterThanOrEqualTo(48));
      },
    );

    testWidgets(
      'QuickAddMacrosSheet header wraps cleanly at 360dp / 2.0x with >=48dp time picker',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: _wrap360(
              QuickAddMacrosSheet(
                date: DateTime(2026, 12, 27),
                mealType: MealType.lunch,
                loggedAt: DateTime(2026, 12, 27, 13, 0),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final timeBtnSize = tester.getSize(
          find.byKey(const Key('quick_add_time_picker_btn')),
        );
        expect(timeBtnSize.width, greaterThanOrEqualTo(48));
        expect(timeBtnSize.height, greaterThanOrEqualTo(48));
      },
    );

    testWidgets(
      'Step08ActivityTraining wraps header & 7-day chips cleanly at 360dp / 2.0x',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _wrap360(
            Step08ActivityTraining(
              initialActivity: 'moderate',
              initialWorkoutDays: const {1, 3, 5},
              onActivityTrainingChanged:
                  ({required dailyActivity, required workoutDays}) {},
              onNext: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Training days / week'), findsOneWidget);
        expect(find.text('Mon'), findsOneWidget);
        final monSize = tester.getSize(
          find
              .ancestor(
                of: find.text('Mon'),
                matching: find.byType(ConstrainedBox),
              )
              .at(1),
        );
        expect(monSize.width, greaterThanOrEqualTo(48));
        expect(monSize.height, greaterThanOrEqualTo(48));
      },
    );

    testWidgets(
      'Step09DietStaples collapses to 1 column at 360dp / 2.0x without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _wrap360(
            Step09DietStaples(
              initialDietType: 'pure_veg',
              initialStaple: 'rice',
              initialOilDefault: 'standard',
              initialAllergies: const {},
              onChanged:
                  ({
                    required dietType,
                    required staplePreference,
                    required oilDefault,
                    required allergies,
                  }) {},
              onNext: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Eggetarian'), findsOneWidget);
      },
    );

    testWidgets(
      'OnboardingChoiceTile selected checkmark uses Colors.black on dark accent (#FF375F) for WCAG AA',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: OnboardingChoiceTile(
                title: 'High Protein',
                isSelected: true,
                onTap: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final icon = tester.widget<Icon>(find.byIcon(Icons.check_rounded));
        expect(icon.color, equals(Colors.black));
      },
    );

    testWidgets(
      'OnboardingChoiceTile selected checkmark uses Colors.white on light accent (#C4163C) for WCAG AA',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: OnboardingChoiceTile(
                title: 'High Protein',
                isSelected: true,
                onTap: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final icon = tester.widget<Icon>(find.byIcon(Icons.check_rounded));
        expect(icon.color, equals(Colors.white));
      },
    );
  });
}
