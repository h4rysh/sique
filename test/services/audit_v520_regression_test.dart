import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/repositories/backup_export_repository.dart';
import 'package:sique/data/services/local_notification_service.dart';
import 'package:sique/data/services/open_food_facts_service.dart';
import 'package:sique/data/utils/backup_codec.dart';
import 'package:sique/domain/models/recipe_models.dart';
import 'package:sique/domain/models/user_account.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/food/nutrition_label_ocr_sheet.dart';

void main() {
  group('Audit v5.2.0 regression tests', () {
    test(
      'markNotificationDayComplete writes to authenticated session user_id instead of default_user',
      () {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        final now = DateTime(2026, 12, 27, 21, 0);
        final dateStr = DateFormat('yyyy-MM-dd').format(now);
        db.saveAccountSession(
          UserAccount(
            id: 'uid_signed_in',
            googleUserId: 'gid_signed_in',
            displayName: 'Test User',
            email: 'test@sique.app',
            authProvider: AuthProviderType.google,
            createdAt: now,
            updatedAt: now,
            isAuthenticated: true,
          ),
        );
        db.settingsDao.setSetting(
          'onboarding_completed',
          'true',
          userId: 'uid_signed_in',
        );
        expect(db.currentUserId, equals('default_user'));

        markNotificationDayComplete(db, now: now);

        expect(db.currentUserId, equals('uid_signed_in'));
        expect(db.getDayCompletions()[dateStr], isTrue);

        db.setUserId('default_user');
        expect(db.getDayCompletions()[dateStr], isNot(isTrue));
      },
    );

    test(
      'migrateDefaultUserDataTo migrates guest custom foods and returns accurate bool',
      () {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        // No guest data yet -> returns false
        expect(db.migrateDefaultUserDataTo('uid_new'), isFalse);

        db.rawDb.execute(
          '''
          INSERT INTO foods (
            id, uuid, name, aliases, category, region,
            calories, protein, carbs, fat, fiber, source, icon_svg,
            created_by_user_id
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            -101,
            'guest-oats-uuid',
            'Guest Oats Bowl',
            '',
            'Breakfast',
            'Global',
            380.0,
            14.0,
            62.0,
            7.0,
            9.0,
            'custom',
            'i001.svg',
            'default_user',
          ],
        );

        final migrated = db.migrateDefaultUserDataTo('uid_new');
        expect(migrated, isTrue);

        final rows = db.rawDb.select(
          'SELECT created_by_user_id FROM foods WHERE id = ?;',
          [-101],
        );
        expect(rows, isNotEmpty);
        expect(rows.first['created_by_user_id'], equals('uid_new'));

        // Idempotent second call -> returns false
        expect(db.migrateDefaultUserDataTo('uid_new'), isFalse);
      },
    );

    test(
      'haptics_enabled is allowlisted and round-trips through backup export/restore',
      () {
        expect(
          BackupExportRepository.isRestorableSettingKey('haptics_enabled'),
          isTrue,
        );

        final src = AppDatabase.inMemory();
        final dst = AppDatabase.inMemory();
        addTearDown(src.close);
        addTearDown(dst.close);

        src.setSetting('haptics_enabled', 'false');
        const profile = UserProfile(
          id: 'athlete_001',
          name: 'Test Athlete',
          currentWeightKg: 75.0,
          targetWeightKg: 70.0,
          heightCm: 175.0,
          age: 28,
          isMale: true,
          goalType: GoalType.fatLoss,
          programMode: ProgramMode.coached,
          weeklyRateOfChangePct: -0.5,
          proteinPreference: ProteinPreference.high,
          calorieFloor: 1500.0,
          baselineExpenditureKcal: 2400.0,
        );
        final exported = BackupExportRepository.exportFullBackupJson(
          src,
          profile,
        );
        expect(jsonDecode(exported), isA<Map<String, dynamic>>());

        final decoded = BackupCodec.decodeAndValidate(exported);
        BackupExportRepository.restoreBackupIntoDatabase(dst, decoded);
        expect(dst.getSetting('haptics_enabled', 'true'), equals('false'));
      },
    );

    test(
      'OpenFoodFactsService returns stale cached product when HTTP fails or returns 503',
      () async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        final staleProduct = BarcodeFoodProduct(
          barcode: '8901234567890',
          foodName: 'Cached Greek Yogurt',
          brandName: 'Sique Dairy',
          servingSizeG: 100,
          caloriesPer100g: 95,
          proteinPer100g: 10,
          carbsPer100g: 4,
          fatPer100g: 4,
          fiberPer100g: 0,
          cachedAt: DateTime.now().subtract(const Duration(days: 45)),
        );
        db.barcodeDao.upsertProduct(staleProduct);

        final failingClient = MockClient(
          (_) async => http.Response('Service Unavailable', 503),
        );
        final svc503 = OpenFoodFactsService(
          barcodeDao: db.barcodeDao,
          client: failingClient,
        );
        addTearDown(svc503.close);

        final res503 = await svc503.lookupBarcode('8901234567890');
        expect(res503, isNotNull);
        expect(res503!.foodName, equals('Cached Greek Yogurt'));

        final throwingClient = MockClient(
          (_) async => throw http.ClientException('Offline'),
        );
        final svcOffline = OpenFoodFactsService(
          barcodeDao: db.barcodeDao,
          client: throwingClient,
        );
        addTearDown(svcOffline.close);

        final resOffline = await svcOffline.lookupBarcode('8901234567890');
        expect(resOffline, isNotNull);
        expect(resOffline!.foodName, equals('Cached Greek Yogurt'));
      },
    );

    testWidgets(
      'NutritionLabelOcrSheet omits empty parentheses when barcode is empty',
      (tester) async {
        BarcodeFoodProduct? saved;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: NutritionLabelOcrSheet(
                barcode: '   ',
                onParsed: (product) => saved = product,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final fields = find.byType(TextField);
        await tester.enterText(
          fields.last,
          'Energy 250 kcal Protein 12g Carbs 30g Fat 9g',
        );
        await tester.pump();
        await tester.tap(find.text('Save & Log Product'));
        await tester.pumpAndSettle();

        expect(saved, isNotNull);
        expect(saved!.foodName, equals('Packaged Item'));
      },
    );
  });
}
