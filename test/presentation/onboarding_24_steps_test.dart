import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/screens/onboarding/onboarding_flow_screen.dart';
import 'package:sqlite3/sqlite3.dart';
import '../mocks/fake_auth_repository.dart';

void main() {
  group('7-Card Honest Onboarding Flow & Clinical Guardrail Tests', () {
    late Database rawDb;
    late AppDatabase db;
    late FakeAuthRepository fakeAuth;

    setUp(() {
      rawDb = sqlite3.openInMemory();
      db = AppDatabase(rawDb);
      db.initUserTables();
      fakeAuth = FakeAuthRepository();
    });

    tearDown(() {
      db.close();
    });

    Widget createTestWidget(Widget child) {
      return ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          authRepositoryProvider.overrideWithValue(fakeAuth),
        ],
        child: MaterialApp(home: Scaffold(body: child)),
      );
    }

    testWidgets('4. Resume after restart: restores persisted onboarding_step', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(450, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Simulate earlier progress saved at step 3 (0-indexed => step 4)
      db.setSetting('onboarding_step', '3');

      await tester.pumpWidget(createTestWidget(const OnboardingFlowScreen()));
      await tester.pumpAndSettle();

      // Renders Step 4 of 12 directly (Height)
      expect(find.text('Step 4 of 12'), findsOneWidget);
      expect(find.textContaining('How tall are you?'), findsOneWidget);
    });
  });
}
