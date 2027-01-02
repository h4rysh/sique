import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/domain/models/user_account.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/screens/auth/delete_account_dialog.dart';
import 'package:sique/presentation/screens/food_search_screen.dart';
import 'package:sique/presentation/screens/weight_log_modal.dart';

import '../mocks/fake_auth_repository.dart';

void main() {
  group('Form Ergonomics & Autofill/Keyboard Configuration Tests', () {
    late AppDatabase db;
    late FakeAuthRepository fakeAuth;

    setUp(() {
      db = AppDatabase.inMemory();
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

    testWidgets(
      'DeleteAccountDialog: displays confirmation and action buttons cleanly',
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

        await tester.pumpWidget(
          createTestWidget(DeleteAccountDialog(user: testUser)),
        );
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
      'FoodSearchScreen: search input has TextInputAction.search and text keyboard',
      (tester) async {
        await tester.pumpWidget(createTestWidget(const FoodSearchScreen()));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final searchFieldFinder = find.byType(TextField);
        expect(searchFieldFinder, findsOneWidget);
        final searchField = tester.widget<TextField>(searchFieldFinder);
        expect(searchField.keyboardType, equals(TextInputType.text));
        expect(searchField.textInputAction, equals(TextInputAction.search));
      },
    );

    testWidgets(
      'WeightLogModal: weight field has decimal keyboard and next action; note has done action',
      (tester) async {
        await tester.pumpWidget(createTestWidget(const WeightLogModal()));
        await tester.pumpAndSettle();

        final textFields = find.byType(TextField);
        expect(textFields, findsNWidgets(2));

        final weightField = tester.widget<TextField>(textFields.first);
        expect(
          weightField.keyboardType,
          equals(const TextInputType.numberWithOptions(decimal: true)),
        );
        expect(weightField.textInputAction, equals(TextInputAction.next));

        final noteField = tester.widget<TextField>(textFields.last);
        expect(noteField.keyboardType, equals(TextInputType.text));
        expect(noteField.textInputAction, equals(TextInputAction.done));
      },
    );
  });
}
