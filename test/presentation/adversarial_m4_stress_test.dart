import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/domain/models/user_account.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/screens/auth/delete_account_dialog.dart';
import 'package:sique/presentation/screens/weight_log_modal.dart';
import 'package:sique/presentation/widgets/sique_empty_state.dart';

import '../mocks/fake_auth_repository.dart';

void main() {
  group('Adversarial M4 Stress Suite: Form Ergonomics, State Widgets & Hygiene', () {
    late AppDatabase db;
    late FakeAuthRepository fakeAuth;

    setUp(() {
      db = AppDatabase.inMemory();
      fakeAuth = FakeAuthRepository();
    });

    tearDown(() {
      db.close();
    });

    Widget wrap(Widget child, {List<Override> overrides = const []}) {
      return ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          authRepositoryProvider.overrideWithValue(fakeAuth),
          ...overrides,
        ],
        child: MaterialApp(home: Scaffold(body: child)),
      );
    }

    testWidgets(
      'Adversarial: WeightLogModal rejects non-numeric input strings and handles invalid chars',
      (tester) async {
        await tester.pumpWidget(wrap(const WeightLogModal()));
        await tester.pumpAndSettle();

        final textFields = find.byType(TextField);
        expect(textFields, findsNWidgets(2));
        final weightField = textFields.first;

        // 1. Enter pure malicious characters, emojis, and symbols
        await tester.enterText(weightField, 'abc!@#\$-xyz🥑');
        await tester.pumpAndSettle();

        final TextField widget1 = tester.widget(weightField);
        final text1 = widget1.controller?.text ?? '';
        expect(text1, isEmpty);

        final saveBtn1 = tester.widget<ElevatedButton>(
          find.byType(ElevatedButton),
        );
        expect(saveBtn1.onPressed, isNull);

        // 2. Enter valid decimal followed by malicious trailing symbols, emojis, negative signs
        await tester.enterText(weightField, '72.5abc!@#\$-xyz🥑');
        await tester.pumpAndSettle();

        final TextField widget2 = tester.widget(weightField);
        final text2 = widget2.controller?.text ?? '';
        expect(text2, equals('72.5'));
        expect(double.tryParse(text2), equals(72.5));

        final saveBtn2 = tester.widget<ElevatedButton>(
          find.byType(ElevatedButton),
        );
        expect(saveBtn2.onPressed, isNotNull);

        // 3. Prevent multiple decimal points (e.g. 72.5.8)
        await tester.enterText(weightField, '72.5.8.9');
        await tester.pumpAndSettle();
        final TextField widget3 = tester.widget(weightField);
        final text3 = widget3.controller?.text ?? '';
        expect(text3, equals('72.5'));
      },
    );

    testWidgets(
      'Adversarial: DeleteAccountDialog renders confirmation controls for Google users',
      (tester) async {
        final testUser = UserAccount(
          id: 'u1',
          googleUserId: 'g1',
          displayName: 'Test User',
          authProvider: AuthProviderType.google,
          email: 'user@example.com',
          createdAt: DateTime(2026, 12, 12),
          updatedAt: DateTime(2026, 12, 12),
        );
        await tester.pumpWidget(wrap(DeleteAccountDialog(user: testUser)));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('delete_account_confirm_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('delete_account_cancel_btn')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Adversarial: SiqueEmptyState edge-case long message wraps cleanly',
      (tester) async {
        await tester.pumpWidget(
          wrap(
            const SiqueEmptyState(
              icon: Icons.search_off_rounded,
              title: 'Extreme Title Length For Empty State Testing',
              message:
                  'Very long descriptive body explaining why there are no results to stress wrap boundaries in small dialogs.',
              actionLabel: 'Click Me',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Extreme Title Length For Empty State Testing'),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.search_off_rounded), findsOneWidget);
      },
    );

    testWidgets(
      'Adversarial: Zero and extreme numeric value guards in WeightLogModal',
      (tester) async {
        await tester.pumpWidget(wrap(const WeightLogModal()));
        await tester.pumpAndSettle();

        final textFields = find.byType(TextField);
        final weightField = textFields.first;

        await tester.enterText(weightField, '0');
        await tester.pumpAndSettle();
        var saveBtn = tester.widget<ElevatedButton>(
          find.byType(ElevatedButton),
        );
        expect(saveBtn.onPressed, isNull);

        await tester.enterText(weightField, '0.0');
        await tester.pumpAndSettle();
        saveBtn = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
        expect(saveBtn.onPressed, isNull);

        await tester.enterText(weightField, '99999.9');
        await tester.pumpAndSettle();
        saveBtn = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
        expect(saveBtn.onPressed, isNull);

        await tester.enterText(weightField, '85.5');
        await tester.pumpAndSettle();
        saveBtn = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
        expect(saveBtn.onPressed, isNotNull);
      },
    );
  });
}
