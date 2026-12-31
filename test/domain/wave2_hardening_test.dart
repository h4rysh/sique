import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:http/http.dart' as http;
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/services/health_connect_sync_adapter.dart';
import 'package:sique/data/services/local_notification_service.dart';
import 'package:sique/data/services/open_food_facts_service.dart';
import 'package:sique/domain/algorithms/expenditure_kalman_v5.dart';
import 'package:sique/domain/models/notification_preferences.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/domain/services/notification_schedule_planner.dart';
import 'package:sique/domain/services/nutrition_label_ocr_parser.dart';
import 'package:sique/domain/validation/domain_validator.dart';
import 'package:sique/presentation/providers/core_providers.dart';
import 'package:sique/presentation/providers/health_sync_providers.dart';

class _StubHttpClient extends http.BaseClient {
  _StubHttpClient(this._handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    return _handler(request);
  }
}

class _FakeWeightHealth extends Health {
  _FakeWeightHealth(this.points);

  final List<HealthDataPoint> points;

  @override
  Future<void> configure() async {}

  @override
  Future<List<HealthDataPoint>> getHealthDataFromTypes({
    required List<HealthDataType> types,
    Map<HealthDataType, HealthDataUnit>? preferredUnits,
    required DateTime startTime,
    required DateTime endTime,
    List<RecordingMethod> recordingMethodsToFilter = const [],
    int? limit,
  }) async {
    return points;
  }
}

class _DenyNutritionWriteHealth extends Health {
  @override
  Future<void> configure() async {}

  @override
  Future<HealthConnectSdkStatus?> getHealthConnectSdkStatus() async {
    return HealthConnectSdkStatus.sdkAvailable;
  }

  @override
  Future<bool?> hasPermissions(
    List<HealthDataType> types, {
    List<HealthDataAccess>? permissions,
  }) async {
    return false;
  }

  @override
  Future<bool> requestAuthorization(
    List<HealthDataType> types, {
    List<HealthDataAccess>? permissions,
  }) async {
    return false;
  }
}

class _SlowNotificationClient implements NotificationPlatformClient {
  int initCalls = 0;
  int scheduleCalls = 0;
  int cancelCalls = 0;
  int activeSchedules = 0;
  int maxConcurrentSchedules = 0;
  final List<String> titlesScheduled = [];

  @override
  Future<bool> areNotificationsEnabled() async => true;

  @override
  Future<void> cancel(int id) async {
    cancelCalls++;
  }

  @override
  Future<void> cancelAll() async {
    cancelCalls++;
  }

  @override
  Future<SiqueNotificationRoute?> getLaunchRoute() async => null;

  @override
  Future<void> initialize({
    required void Function(String? payload, String? actionId) onResponse,
  }) async {
    initCalls++;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> schedule(PlannedNotification notification) async {
    activeSchedules++;
    if (activeSchedules > maxConcurrentSchedules) {
      maxConcurrentSchedules = activeSchedules;
    }
    scheduleCalls++;
    titlesScheduled.add(notification.title);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    activeSchedules--;
  }

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    required String channelId,
    String? payload,
  }) async {}
}

void main() {
  group('Wave 2 — Domain Bounds & Kalman V5', () {
    test('validateTargetWeight rejects invalid heightCm before BMI calc', () {
      expect(
        DomainValidator.validateTargetWeight(
          targetWeightKg: 65,
          heightCm: 0,
          goalType: GoalType.fatLoss,
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidator.validateTargetWeight(
          targetWeightKg: 65,
          heightCm: -170,
          goalType: GoalType.fatLoss,
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidator.validateTargetWeight(
          targetWeightKg: 65,
          heightCm: 79.9,
          goalType: GoalType.fatLoss,
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidator.validateTargetWeight(
          targetWeightKg: 65,
          heightCm: 260.1,
          goalType: GoalType.fatLoss,
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidator.validateTargetWeight(
          targetWeightKg: 65,
          heightCm: double.nan,
          goalType: GoalType.fatLoss,
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidator.validateTargetWeight(
          targetWeightKg: 70,
          heightCm: 175,
          goalType: GoalType.fatLoss,
        ).isValid,
        isTrue,
      );
    });

    test('ExpenditureKalmanV5 caps _pEE variance during cold start', () {
      final engine = ExpenditureKalmanV5(
        initialExpenditureKcal: 2200,
        sigmaE0: 250,
        qE: 5000,
      );
      final start = DateTime(2026, 1, 1);
      for (var i = 0; i < 180; i++) {
        engine.processDay(
          DailyExpenditureInputV5(
            date: start.add(Duration(days: i)),
            loggedIntakeKcal: 2100,
            isLogged: true,
          ),
        );
      }
      expect(engine.variance, lessThanOrEqualTo(360000.0));
    });
  });

  group('Wave 2 — NutritionLabelOcrParser', () {
    test('dual-column Per Serving | Per 100g picks Per 100g column', () {
      const text = '''
Nutrition Facts
Per Serving  Per 100g
Energy 500 kJ (120 kcal)  1758 kJ (420 kcal)
Protein 4g  14g
Carbohydrates 18g  60g
Fat 3g  10g
''';
      final parsed = NutritionLabelOcrParser.parse(text);
      expect(parsed, isNotNull);
      final result = parsed!;
      expect(result.caloriesPer100g, closeTo(420, 1));
      expect(result.proteinPer100g, closeTo(14, 0.5));
      expect(result.carbsPer100g, closeTo(60, 0.5));
      expect(result.fatPer100g, closeTo(10, 0.5));
      expect(result.hasSuspiciousValues, isFalse);
    });

    test('dual-column Per 100g | Per Serving picks first column', () {
      const text = '''
Nutrition Information
Per 100g  Per Serving
Calories 380 kcal  114 kcal
Protein 10g  3g
Carbs 50g  15g
Fat 12g  3.6g
Values per serving may vary slightly.
''';
      final parsed = NutritionLabelOcrParser.parse(text);
      expect(parsed, isNotNull);
      final result = parsed!;
      expect(result.caloriesPer100g, closeTo(380, 1));
      expect(result.proteinPer100g, closeTo(10, 0.5));
      expect(result.carbsPer100g, closeTo(50, 0.5));
      expect(result.fatPer100g, closeTo(12, 0.5));
    });

    test('serving size precedence prefers parenthetical metric and oz/fl oz', () {
      final p1 = NutritionLabelOcrParser.parse(
        'Serving size: 1 oz (28g)\nCalories 140\nProtein 5g\nCarbs 15g\nFat 7g',
      );
      expect(p1, isNotNull);
      expect(p1!.servingSizeG, closeTo(28, 0.1));
      expect(p1.isPerServing, isTrue);

      final p2 = NutritionLabelOcrParser.parse(
        'Serving size: 1 cup (8 fl oz / 240 ml)\nCalories 120\nProtein 8g\nCarbs 12g\nFat 5g',
      );
      expect(p2, isNotNull);
      expect(p2!.servingSizeG, closeTo(240, 0.1));

      final p3 = NutritionLabelOcrParser.parse(
        'Serving size: 2 oz\nCalories 200\nProtein 4g\nCarbs 20g\nFat 10g',
      );
      expect(p3, isNotNull);
      expect(p3!.servingSizeG, closeTo(56.699, 0.1));
    });

    test('flags suspicious calories without silent 1000 kcal clamp', () {
      final parsed = NutritionLabelOcrParser.parse(
        'Serving size: 10g\nCalories 340\nProtein 5g\nCarbs 10g\nFat 20g',
      );
      expect(parsed, isNotNull);
      expect(parsed!.caloriesPer100g, greaterThan(1000));
      expect(parsed.hasSuspiciousValues, isTrue);
    });

    test(
      'preserves Energy (kJ), dual-column Sodium (g), and single-line Calories without kcal',
      () {
        final kj = NutritionLabelOcrParser.parse(
          'Energy (kJ): 1674\nProtein (g): 10\nCarbs (g): 50\nFat (g): 12',
        );
        expect(kj, isNotNull);
        expect(kj!.caloriesPer100g, closeTo(400.1, 1.0));

        final dualSodium = NutritionLabelOcrParser.parse(
          'Per Serving  Per 100g\nEnergy (kJ)  500  1674\nSodium (g)  0.5  1.2',
        );
        expect(dualSodium, isNotNull);
        expect(dualSodium!.caloriesPer100g, closeTo(400.1, 1.0));
        expect(dualSodium.sodiumMgPer100g, closeTo(1200.0, 1.0));

        final singleLine = NutritionLabelOcrParser.parse(
          'Calories 200 Protein 10g Carbs 25g Fat 5g',
        );
        expect(singleLine, isNotNull);
        expect(singleLine!.caloriesPer100g, closeTo(200.0, 0.5));
      },
    );
  });

  group('Wave 2 — Health Connect units & write-back permission', () {
    test(
      'fetchWeights converts kg, lb, g, oz and skips unknown units',
      () async {
        final now = DateTime(2026, 12, 27, 8, 0);
        HealthDataPoint makePoint(double val, HealthDataUnit unit) {
          return HealthDataPoint(
            uuid: 'u-${unit.name}',
            value: NumericHealthValue(numericValue: val),
            type: HealthDataType.WEIGHT,
            unit: unit,
            dateFrom: now,
            dateTo: now,
            sourcePlatform: HealthPlatformType.googleHealthConnect,
            sourceDeviceId: 'dev',
            sourceId: 'src',
            sourceName: 'Scale',
          );
        }

        final adapter = HealthConnectSyncAdapter(
          health: _FakeWeightHealth([
            makePoint(70.0, HealthDataUnit.KILOGRAM),
            makePoint(154.3236, HealthDataUnit.POUND),
            makePoint(70000.0, HealthDataUnit.GRAM),
            makePoint(2469.18, HealthDataUnit.OUNCE),
            makePoint(70.0, HealthDataUnit.UNKNOWN_UNIT),
          ]),
          isAndroidOverride: true,
        );

        final weights = await adapter.fetchWeights(
          startTime: now.subtract(const Duration(days: 1)),
          endTime: now.add(const Duration(days: 1)),
        );

        expect(weights.length, equals(4));
        for (final w in weights) {
          expect(w.weightKg, closeTo(70.0, 0.2));
        }
      },
    );

    test(
      'setNutritionWriteBack(true) reverts to false when permission is denied',
      () async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            healthSyncAdapterProvider.overrideWithValue(
              HealthConnectSyncAdapter(
                health: _DenyNutritionWriteHealth(),
                isAndroidOverride: true,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final ok = await container
            .read(healthConnectSyncProvider.notifier)
            .setNutritionWriteBack(true);

        expect(ok, isFalse);
        expect(
          container.read(healthConnectSyncProvider).writeNutritionEnabled,
          isFalse,
        );
        expect(db.getSetting('hc_write_nutrition', 'false'), equals('false'));
      },
    );
  });

  group('Wave 2 — LocalNotificationService serialization', () {
    test(
      'initialize is single-flight and reconcile coalesces concurrent calls',
      () async {
        final client = _SlowNotificationClient();
        final service = LocalNotificationService(client: client);
        final now = DateTime(2026, 12, 27, 9, 0);
        const snapshot = NotificationContextSnapshot(
          hasWeightLoggedToday: false,
          loggedMealWindowsToday: {},
          checkInWeekday: DateTime.sunday,
          hasCheckedInThisWeek: false,
          isTodayComplete: false,
          todayLoggedCalories: 0,
        );

        await Future.wait([
          service.reconcile(
            prefs: const NotificationPreferences(enabled: true),
            snapshot: snapshot,
            now: now,
          ),
          service.reconcile(
            prefs: const NotificationPreferences(enabled: true),
            snapshot: snapshot,
            now: now,
          ),
          service.reconcile(
            prefs: const NotificationPreferences(enabled: true),
            snapshot: snapshot,
            now: now,
          ),
        ]);

        expect(client.initCalls, equals(1));
        expect(client.maxConcurrentSchedules, equals(1));
        service.dispose();
      },
    );
  });

  group('Wave 2 — OpenFoodFactsService 0-kcal & safe redirects', () {
    test(
      'accepts explicit 0-kcal product and follows valid same-host redirect',
      () async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        var hops = 0;
        final client = _StubHttpClient((req) async {
          hops++;
          if (hops == 1) {
            return http.StreamedResponse(
              const Stream.empty(),
              301,
              headers: {'location': '/api/v2/product/0000000000001.json'},
            );
          }
          final body = jsonEncode({
            'status': 1,
            'product': {
              'product_name': 'Zero Calorie Sparkling Water',
              'serving_quantity': '330',
              'nutriments': {
                'energy-kcal_100g': 0,
                'proteins_100g': 0,
                'carbohydrates_100g': 0,
                'fat_100g': 0,
              },
            },
          });
          return http.StreamedResponse(
            Stream.value(utf8.encode(body)),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final service = OpenFoodFactsService(
          barcodeDao: db.barcodeDao,
          client: client,
        );
        final product = await service.lookupBarcode('0000000000001');
        expect(product, isNotNull);
        expect(product!.caloriesPer100g, equals(0.0));
        expect(hops, equals(2));
      },
    );

    test(
      'rejects unsafe redirect targets (cross-host, non-api, http, port)',
      () async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        for (final badLocation in [
          'https://evil.example.com/api/v2/product/1234.json',
          'http://world.openfoodfacts.org/api/v2/product/1234.json',
          'https://world.openfoodfacts.org/login',
          'https://world.openfoodfacts.org:8443/api/v2/product/1234.json',
          'https://user:pass@world.openfoodfacts.org/api/v2/product/1234.json',
          'https://world.openfoodfacts.org/api/v2/product/1234.json#frag',
        ]) {
          var calls = 0;
          final client = _StubHttpClient((req) async {
            calls++;
            return http.StreamedResponse(
              const Stream.empty(),
              302,
              headers: {'location': badLocation},
            );
          });
          final service = OpenFoodFactsService(
            barcodeDao: db.barcodeDao,
            client: client,
          );
          expect(
            await service.lookupBarcode('12345678'),
            isNull,
            reason: 'Should reject redirect to $badLocation',
          );
          expect(calls, equals(1));
        }
      },
    );

    test('rejects a 3rd redirect hop exceeding max redirects (2)', () async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      var hops = 0;
      final client = _StubHttpClient((req) async {
        hops++;
        if (hops <= 3) {
          return http.StreamedResponse(
            const Stream.empty(),
            302,
            headers: {'location': '/api/v2/product/hop$hops.json'},
          );
        }
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"status":1,"product":{}}')),
          200,
        );
      });

      final service = OpenFoodFactsService(
        barcodeDao: db.barcodeDao,
        client: client,
      );
      expect(await service.lookupBarcode('12345679'), isNull);
      expect(hops, equals(3)); // initial + 2 redirects; 3rd redirect rejected
    });
  });
}
