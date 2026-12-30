import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/domain/models/macro_program.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/dashboard_checkin_banner.dart';

WeeklyMacroProgram _program({
  required DateTime createdAt,
  required DateTime lastCheckInDate,
  ProgramMode mode = ProgramMode.coached,
}) => WeeklyMacroProgram(
  id: 'prog_test',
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
  createdAt: createdAt,
  lastCheckInDate: lastCheckInDate,
);

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.inMemory();
  });

  tearDown(() {
    db.close();
  });

  Widget wrap({
    required DateTime now,
    required Widget child,
    Brightness brightness = Brightness.dark,
  }) => ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => now),
    ],
    child: MaterialApp(
      theme: brightness == Brightness.dark
          ? AppTheme.darkTheme
          : AppTheme.lightTheme,
      home: Scaffold(body: child),
    ),
  );

  testWidgets('hides countdown pill on Day 0 for brand-new user', (
    tester,
  ) async {
    final now = DateTime(2026, 5, 20, 9);
    db.saveCoachingProgram(_program(createdAt: now, lastCheckInDate: now));

    await tester.pumpWidget(
      wrap(
        now: now,
        child: const Column(
          children: [DashboardCheckInHeaderPill(), DashboardCheckInBanner()],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('dashboard_checkin_header_pill')),
      findsNothing,
    );
    expect(find.byKey(const Key('dashboard_checkin_due_banner')), findsNothing);
  });

  testWidgets('shows countdown pill in header on non-due day after Day 0', (
    tester,
  ) async {
    final now = DateTime(2026, 5, 20, 9);
    db.saveCoachingProgram(
      _program(
        createdAt: now.subtract(const Duration(days: 10)),
        lastCheckInDate: now.subtract(const Duration(days: 4)),
      ),
    );

    await tester.pumpWidget(
      wrap(now: now, child: const DashboardCheckInHeaderPill()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Check-in in 3d'), findsOneWidget);
  });

  testWidgets(
    'shows due banner in Manual mode and hides completely when dismissed for today',
    (tester) async {
      final now = DateTime(2026, 5, 20, 9);
      db.saveCoachingProgram(
        _program(
          createdAt: now.subtract(const Duration(days: 14)),
          lastCheckInDate: now.subtract(const Duration(days: 7)),
          mode: ProgramMode.manual,
        ),
      );

      await tester.pumpWidget(
        wrap(
          now: now,
          child: const Column(
            children: [DashboardCheckInHeaderPill(), DashboardCheckInBanner()],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Weekly Check-In Ready'), findsOneWidget);
      expect(
        find.byKey(const Key('dashboard_checkin_header_pill')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('dashboard_checkin_dismiss_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Weekly Check-In Ready'), findsNothing);
      expect(
        find.byKey(const Key('dashboard_checkin_header_pill')),
        findsNothing,
      );
      expect(db.getSetting('checkin_banner_dismissed_date', ''), '2026-05-20');
    },
  );
}
