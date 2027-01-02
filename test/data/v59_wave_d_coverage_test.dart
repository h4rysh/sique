import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/local/dao/sqlite_whole_food_catalog_port.dart';
import 'package:sique/data/repositories/backup_export_repository.dart';
import 'package:sique/data/repositories/firestore_user_repository.dart';
import 'package:sique/data/services/local_notification_service.dart';
import 'package:sique/domain/models/food_models.dart';
import 'package:sique/domain/models/notification_preferences.dart';
import 'package:sique/domain/models/user_account.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/domain/nutrition/portion_conversion_service.dart';
import 'package:sique/domain/services/notification_schedule_planner.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sqlite3/sqlite3.dart';

class _FakeNotificationClient implements NotificationPlatformClient {
  _FakeNotificationClient({
    this.throwOnPermission = false,
    this.throwOnEnabled = false,
  });

  bool permissionResult = true;
  bool throwOnPermission;
  bool throwOnEnabled;
  int cancelAllCalls = 0;
  final List<int> cancelledIds = [];
  final List<PlannedNotification> scheduled = [];
  void Function(String? payload, String? actionId)? onResponse;

  @override
  Future<bool> areNotificationsEnabled() async {
    if (throwOnEnabled) throw Exception('platform error');
    return permissionResult;
  }

  @override
  Future<void> cancel(int id) async {
    cancelledIds.add(id);
    scheduled.removeWhere((n) => n.id == id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    scheduled.clear();
  }

  @override
  Future<SiqueNotificationRoute?> getLaunchRoute() async => null;

  @override
  Future<void> initialize({
    required void Function(String? payload, String? actionId) onResponse,
  }) async {
    this.onResponse = onResponse;
  }

  @override
  Future<bool> requestPermission() async {
    if (throwOnPermission) throw Exception('permission denied');
    return permissionResult;
  }

  @override
  Future<void> schedule(PlannedNotification notification) async {
    scheduled.removeWhere((n) => n.id == notification.id);
    scheduled.add(notification);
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

class _FakeCloudRepository extends NoopUserCloudRepository {
  _FakeCloudRepository({
    this.throwOnHydrate,
    this.throwOnPushAll,
    this.syncGate,
  });

  final Object? throwOnHydrate;
  final Object? throwOnPushAll;
  final Completer<void>? syncGate;

  int hydrateCalls = 0;
  int pushAllCalls = 0;
  int deleteWeightCalls = 0;
  String? lastHydratedUid;
  String? lastPushedUid;

  @override
  Future<void> hydrateLocalCache({
    required String uid,
    required AppDatabase db,
  }) async {
    hydrateCalls++;
    lastHydratedUid = uid;
    if (syncGate != null) await syncGate!.future;
    if (throwOnHydrate != null) throw throwOnHydrate!;
  }

  @override
  Future<void> pushAllFromLocalCache({
    required String uid,
    required AppDatabase db,
  }) async {
    pushAllCalls++;
    lastPushedUid = uid;
    if (throwOnPushAll != null) throw throwOnPushAll!;
  }

  @override
  Future<void> deleteWeightLog({
    required String uid,
    required String dateStr,
  }) async {
    deleteWeightCalls++;
  }
}

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(this._initialState);
  final AuthState _initialState;

  @override
  AuthState build() => _initialState;
}

void main() {
  group('SqliteWholeFoodCatalogPort', () {
    late Database rawDb;
    late SqliteWholeFoodCatalogPort port;

    setUp(() {
      rawDb = sqlite3.openInMemory();
      rawDb.execute('''
        CREATE TABLE foods (
          id INTEGER PRIMARY KEY,
          name TEXT NOT NULL,
          category TEXT NOT NULL,
          source TEXT NOT NULL,
          calories REAL NOT NULL,
          protein REAL NOT NULL,
          fiber REAL NOT NULL DEFAULT 0,
          diet_tags TEXT,
          allergen_tags TEXT,
          tags_verified INTEGER NOT NULL DEFAULT 1,
          is_single_ingredient INTEGER NOT NULL DEFAULT 1
        );
        CREATE TABLE portion_units (
          id INTEGER PRIMARY KEY,
          food_id INTEGER NOT NULL,
          unit_name TEXT NOT NULL,
          gram_weight REAL NOT NULL,
          is_default INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE nutrient_definitions (
          id INTEGER PRIMARY KEY,
          unit TEXT NOT NULL
        );
        CREATE TABLE food_nutrients (
          food_id INTEGER NOT NULL,
          nutrient_id INTEGER NOT NULL,
          amount_per_100g REAL NOT NULL
        );
        CREATE TABLE user_profile (
          id TEXT PRIMARY KEY,
          user_id TEXT NOT NULL,
          diet_type TEXT,
          allergies TEXT,
          custom_calories REAL
        );
      ''');

      rawDb.execute('''
        INSERT INTO foods (id, name, category, source, calories, protein, fiber, diet_tags, allergen_tags, tags_verified, is_single_ingredient)
        VALUES
          (1, 'Sardine', 'Seafood', 'ICMR-NIN IFCT 2017', 130, 20.0, 0.0, 'non_veg', 'fish', 1, 1),
          (2, 'Spinach', 'Vegetables', 'ICMR-NIN IFCT 2017', 23, 2.9, 6.0, 'vegan', '', 1, 1),
          (3, 'Mackerel', 'Seafood', 'ICMR_NIN_USDA', 150, 19.0, 0.0, 'non_veg', 'fish', 1, 1),
          (4, 'Guava', 'Fruits & Produce', 'ICMR-NIN IFCT 2017', 68, 2.5, 5.4, 'vegan', '', 1, 1);

        INSERT INTO portion_units (id, food_id, unit_name, gram_weight, is_default)
        VALUES
          (1, 1, 'Gram', 1.0, 0),
          (2, 1, 'Fillet', 80.0, 1),
          (3, 1, 'Large Fillet', 120.0, 0);

        INSERT INTO nutrient_definitions (id, unit) VALUES (1, 'mg'), (28, 'g'), (29, 'g');

        INSERT INTO food_nutrients (food_id, nutrient_id, amount_per_100g)
        VALUES
          (1, 28, 0.5),
          (1, 29, 0.7),
          (3, 28, 0.4),
          (2, 1, 2.7);

        INSERT INTO user_profile (id, user_id, diet_type, allergies, custom_calories)
        VALUES ('p1', 'user_42', 'pure_veg', 'nuts', 1850.0);
      ''');

      port = SqliteWholeFoodCatalogPort(rawDb, defaultUserId: 'default_user');
    });

    tearDown(() => rawDb.close());

    test('loadPortionUnitsByFood filters < 10g and orders default first', () {
      final units = port.loadPortionUnitsByFood();
      expect(units[1], isNotNull);
      expect(units[1]!.length, 2);
      expect(units[1]!.first.name, 'Fillet');
      expect(units[1]!.first.isDef, isTrue);
      expect(units[1]!.last.name, 'Large Fillet');
    });

    test(
      'queryNutrientRichFoods handles single, EXISTS, and additive pair',
      () {
        final single = port.queryNutrientRichFoods(nutrientId: 1);
        expect(single.map((r) => r['id']), [2]);

        final existsPair = port.queryNutrientRichFoods(
          nutrientId: 28,
          secondaryNutrientId: 29,
          isAdditivePair: false,
        );
        expect(existsPair.map((r) => r['id']), [1]);

        final additive = port.queryNutrientRichFoods(
          nutrientId: 28,
          secondaryNutrientId: 29,
          isAdditivePair: true,
        );
        expect(additive.length, 2);
        final sardine = additive.firstWhere((r) => r['id'] == 1);
        expect(
          (sardine['amount_per_100g'] as num).toDouble(),
          closeTo(1.2, 1e-6),
        );
      },
    );

    test('queryProteinRichFoods and queryFoodsByIds return expected rows', () {
      final protein = port.queryProteinRichFoods();
      expect(protein.map((r) => r['id']).toSet(), {1, 3});

      expect(port.queryFoodsByIds(const []), isEmpty);
      final byId = port.queryFoodsByIds(const [2, 4]);
      expect(byId.map((r) => r['name']).toSet(), {'Spinach', 'Guava'});
    });

    test('queryFixingFoodCandidates covers all switch branches', () {
      expect(
        port.queryFixingFoodCandidates(ChallengeType.proteinAnchor),
        isNotEmpty,
      );
      expect(
        port.queryFixingFoodCandidates(ChallengeType.proteinVolume),
        isNotEmpty,
      );
      expect(
        port.queryFixingFoodCandidates(ChallengeType.fiberBuilder),
        isNotEmpty,
      );
      expect(
        port.queryFixingFoodCandidates(
          ChallengeType.micronutrientFix,
          nutrientId: 1,
        ),
        hasLength(1),
      );
      expect(
        port
            .queryFixingFoodCandidates(ChallengeType.produceBooster)
            .map((r) => r['id'])
            .toSet(),
        {2, 4},
      );
      expect(
        port.queryFixingFoodCandidates(ChallengeType.scaleCadence),
        isEmpty,
      );
    });

    test(
      'loadProfileDietContext resolves tenant and tolerates missing table',
      () {
        final ctx = port.loadProfileDietContext('user_42');
        expect(ctx, isNotNull);
        expect(ctx!.dietType, 'pure_veg');
        expect(ctx.rawAllergies, ['nuts']);
        expect(ctx.customCalories, 1850.0);

        expect(port.loadProfileDietContext('missing_user'), isNull);

        final bareDb = sqlite3.openInMemory();
        addTearDown(bareDb.close);
        final barePort = SqliteWholeFoodCatalogPort(bareDb);
        expect(barePort.loadProfileDietContext('user_42'), isNull);
      },
    );
  });

  group('BackupExportRepository.exportFoodLogsCsv', () {
    late AppDatabase db;

    setUp(() => db = AppDatabase.inMemory());
    tearDown(() => db.close());

    test('emits header only for empty DB', () {
      final csv = BackupExportRepository.exportFoodLogsCsv(db);
      expect(
        csv.trim(),
        'Date,MealType,FoodName,Grams,Calories,Protein_g,Carbs_g,Fat_g,Fiber_g',
      );
    });

    test('exports multi-day rows and neutralizes spreadsheet formulas', () {
      db.insertFoodLog(
        FoodLogEntry(
          foodId: 1,
          date: '2026-12-20',
          mealType: MealType.breakfast,
          foodName: '=CMD()',
          servingQuantity: 1,
          unitName: 'Bowl',
          gramWeight: 100.0,
          calories: 250.5,
          protein: 12.25,
          carbs: 30.0,
          fat: 8.5,
          fiber: 4.0,
          oilModifier: OilModifier.standard,
          loggedAt: DateTime(2026, 12, 20, 8, 30),
        ),
      );
      db.insertFoodLog(
        FoodLogEntry(
          foodId: 2,
          date: '2026-12-21',
          mealType: MealType.dinner,
          foodName: '+1+1Dal',
          servingQuantity: 2,
          unitName: 'Katori',
          gramWeight: 300.0,
          calories: 320.0,
          protein: 18.0,
          carbs: 45.0,
          fat: 6.0,
          fiber: 9.2,
          oilModifier: OilModifier.standard,
          loggedAt: DateTime(2026, 12, 21, 20, 0),
        ),
      );

      final lines = BackupExportRepository.exportFoodLogsCsv(
        db,
      ).trim().split('\n');
      expect(lines.length, 3);
      expect(lines.any((l) => l.contains("'=CMD()")), isTrue);
      expect(lines.any((l) => l.contains("'+1+1Dal")), isTrue);
      expect(
        lines.any((l) => l.contains('300.0,320.0,18.0,45.0,6.0,9.2')),
        isTrue,
      );
    });
  });

  group('PortionConversionService', () {
    const cookedRice = FoodItem(
      id: 1,
      uuid: 'rice_1',
      name: 'Steamed Rice',
      category: 'Grains',
      region: 'India',
      caloriesPer100g: 130,
      proteinPer100g: 2.7,
      carbsPer100g: 28.0,
      fatPer100g: 0.3,
      fiberPer100g: 0.4,
      iconSvg: 'rice.svg',
      source: 'IFCT',
      aliases: '',
      portionUnits: [
        PortionUnit(
          id: 1,
          foodId: 1,
          unitName: 'Katori',
          gramWeight: 150,
          isDefault: true,
        ),
      ],
    );

    const biryani = FoodItem(
      id: 2,
      uuid: 'biryani_1',
      name: 'Veg Biryani',
      category: 'Meals',
      region: 'India',
      caloriesPer100g: 180,
      proteinPer100g: 4.0,
      carbsPer100g: 25.0,
      fatPer100g: 7.0,
      fiberPer100g: 2.0,
      iconSvg: 'rice.svg',
      source: 'IFCT',
      aliases: '',
    );

    const roti = FoodItem(
      id: 3,
      uuid: 'roti_1',
      name: 'Whole Wheat Roti',
      category: 'Breads',
      region: 'India',
      caloriesPer100g: 290,
      proteinPer100g: 9.0,
      carbsPer100g: 50.0,
      fatPer100g: 4.0,
      fiberPer100g: 7.0,
      iconSvg: 'roti.svg',
      source: 'IFCT',
      aliases: '',
    );

    const samosa = FoodItem(
      id: 4,
      uuid: 'samosa_1',
      name: 'Aloo Samosa',
      category: 'Snacks',
      region: 'India',
      caloriesPer100g: 262,
      proteinPer100g: 4.5,
      carbsPer100g: 32.0,
      fatPer100g: 13.0,
      fiberPer100g: 2.5,
      iconSvg: 'snack.svg',
      source: 'IFCT',
      aliases: '',
    );

    test('isEligibleForRawGrainToggle filters composites and high kcal', () {
      expect(
        PortionConversionService.isEligibleForRawGrainToggle(cookedRice),
        isTrue,
      );
      expect(
        PortionConversionService.isEligibleForRawGrainToggle(biryani),
        isFalse,
      );
      expect(
        PortionConversionService.isEligibleForRawGrainToggle(roti),
        isFalse,
      );
    });

    test(
      'applyRawConversion scales macros by 2.5x only when eligible and raw',
      () {
        expect(
          identical(
            PortionConversionService.applyRawConversion(
              cookedRice,
              isRaw: false,
            ),
            cookedRice,
          ),
          isTrue,
        );
        expect(
          identical(
            PortionConversionService.applyRawConversion(biryani, isRaw: true),
            biryani,
          ),
          isTrue,
        );

        final raw = PortionConversionService.applyRawConversion(
          cookedRice,
          isRaw: true,
        );
        expect(raw.name, 'Steamed Rice (Raw)');
        expect(raw.caloriesPer100g, closeTo(325.0, 1e-6));
        expect(raw.proteinPer100g, closeTo(6.75, 1e-6));
      },
    );

    test(
      'calculateAdjustedNutrition adds oil delta after 2.5x raw scaling',
      () {
        const gramUnit = PortionUnit(
          id: 0,
          foodId: 1,
          unitName: 'Grams',
          gramWeight: 1.0,
        );
        final noOil = PortionConversionService.calculateAdjustedNutrition(
          food: cookedRice,
          unit: gramUnit,
          quantity: 100,
          oilModifier: OilModifier.standard,
          isRaw: true,
        );
        final withOil = PortionConversionService.calculateAdjustedNutrition(
          food: cookedRice,
          unit: gramUnit,
          quantity: 100,
          oilModifier: OilModifier.oneTbsp,
          isRaw: true,
        );
        expect(noOil.calories, closeTo(325.0, 1e-6));
        expect(withOil.calories - noOil.calories, closeTo(120.0, 1e-6));

        final airFried = PortionConversionService.calculateAdjustedNutrition(
          food: samosa,
          unit: gramUnit,
          quantity: 100,
          oilModifier: OilModifier.standard,
          isRaw: false,
          applyZeroOilAirFry: true,
        );
        expect(
          airFried.calories,
          closeTo(
            samosa.caloriesPer100g -
                PortionConversionService.deepFriedZeroOilKcalPer100g,
            1e-6,
          ),
        );
      },
    );

    test('buildEffectiveUnits and resolveInitialUnit handle dish families', () {
      final riceUnits = PortionConversionService.buildEffectiveUnits(
        cookedRice,
        cookedRice.portionUnits,
      );
      expect(riceUnits.any((u) => u.unitName == 'Grams'), isTrue);
      expect(riceUnits.any((u) => u.unitName == 'Ladle'), isTrue);

      final rotiUnits = PortionConversionService.buildEffectiveUnits(
        roti,
        const [],
      );
      expect(rotiUnits.any((u) => u.unitName == 'Roti (Piece)'), isTrue);
      expect(rotiUnits.any((u) => u.unitName == 'Katori'), isFalse);

      expect(
        PortionConversionService.resolveInitialUnit(
          effectiveUnits: riceUnits,
          defaultPortionPreference:
              PortionConversionService.defaultPortionSettingSmart,
        ).unitName,
        'Katori',
      );
      expect(
        PortionConversionService.resolveInitialUnit(
          effectiveUnits: riceUnits,
          defaultPortionPreference: 'Grams',
        ).unitName,
        'Grams',
      );
      expect(
        PortionConversionService.resolveInitialUnit(
          effectiveUnits: rotiUnits,
          defaultPortionPreference: 'Roti',
        ).unitName,
        'Roti (Piece)',
      );
    });
  });

  group('LocalNotificationService & markNotificationDayComplete', () {
    test('reconcile handles disabled, enabled, and response actions', () async {
      final client = _FakeNotificationClient();
      String? completedDate;
      final service = LocalNotificationService(
        client: client,
        onMarkDayCompleteForeground: (date) => completedDate = date,
      );
      addTearDown(service.dispose);

      final now = DateTime(2026, 12, 22, 9, 0);
      const snapshot = NotificationContextSnapshot();

      await service.reconcile(
        prefs: const NotificationPreferences(enabled: false),
        snapshot: snapshot,
        now: now,
      );
      expect(client.cancelAllCalls, 1);

      await service.reconcile(
        prefs: const NotificationPreferences(enabled: true),
        snapshot: snapshot,
        now: now,
      );
      expect(client.scheduled, isNotEmpty);

      // Snooze action schedules kNotifSnooze 30m ahead
      client.onResponse?.call(
        SiqueNotificationRoute.foodLog.name,
        kNotifActionSnooze30m,
      );
      await Future<void>.delayed(Duration.zero);
      expect(client.scheduled.any((n) => n.id == kNotifSnooze), isTrue);

      // Mark day complete invokes foreground callback and cancels EOD wrap
      client.onResponse?.call(
        SiqueNotificationRoute.foodLog.name,
        kNotifActionMarkDayComplete,
      );
      await Future<void>.delayed(Duration.zero);
      expect(completedDate, isNotNull);
      expect(client.cancelledIds, contains(kNotifEodWrap));

      // Regular tap emits on routeStream and sets pending route
      final emitted = <SiqueNotificationRoute>[];
      final sub = service.routeStream.listen(emitted.add);
      addTearDown(sub.cancel);
      client.onResponse?.call(SiqueNotificationRoute.weeklyCheckIn.name, null);
      await Future<void>.delayed(Duration.zero);
      expect(emitted, [SiqueNotificationRoute.weeklyCheckIn]);
      expect(
        service.consumePendingRoute(),
        SiqueNotificationRoute.weeklyCheckIn,
      );
      expect(service.consumePendingRoute(), isNull);

      await service.cancelAll();
      expect(client.cancelAllCalls, 2);
    });

    test(
      'permission/enabled helpers return false when platform throws',
      () async {
        final client = _FakeNotificationClient(
          throwOnPermission: true,
          throwOnEnabled: true,
        );
        final service = LocalNotificationService(client: client);
        addTearDown(service.dispose);
        expect(await service.requestPermission(), isFalse);
        expect(await service.areNotificationsEnabled(), isFalse);
      },
    );

    test(
      'markNotificationDayComplete guards wiped DB and marks active tenant',
      () {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        expect(
          markNotificationDayComplete(db, now: DateTime(2026, 12, 22)),
          isFalse,
        );

        db.saveAccountSession(
          UserAccount(
            id: 'tenant_notif',
            googleUserId: 'g_tenant_notif',
            displayName: 'Test',
            authProvider: AuthProviderType.google,
            email: 'tenant@example.com',
            createdAt: DateTime(2026, 12, 1),
            updatedAt: DateTime(2026, 12, 1),
          ),
        );
        db.setUserId('tenant_notif');
        db.setSetting('onboarding_completed', 'true');

        expect(
          markNotificationDayComplete(db, now: DateTime(2026, 12, 22)),
          isTrue,
        );
        expect(
          db.expenditureDao.isDayComplete('2026-12-22', userId: 'tenant_notif'),
          isTrue,
        );
        expect(
          db
              .getDirtyDayRevisions(userId: 'tenant_notif')
              .containsKey('2026-12-22'),
          isTrue,
        );
      },
    );
  });

  group('CloudSyncController', () {
    late AppDatabase db;
    late UserAccount authedUser;

    setUp(() {
      db = AppDatabase.inMemory();
      authedUser = UserAccount(
        id: 'uid_wave_d',
        googleUserId: 'g_wave_d',
        displayName: 'Wave D',
        authProvider: AuthProviderType.google,
        email: 'waved@example.com',
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      db.setUserId(authedUser.id);
    });

    tearDown(() => db.close());

    ProviderContainer makeContainer(_FakeCloudRepository repo) {
      return ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          userCloudRepositoryProvider.overrideWithValue(repo),
          authNotifierProvider.overrideWith(
            () => _FakeAuthNotifier(AuthAuthenticated(authedUser)),
          ),
        ],
      );
    }

    test(
      'syncNow replays deletes, hydrates, pushes, and clears dirty flags',
      () async {
        final repo = _FakeCloudRepository();
        final container = makeContainer(repo);
        addTearDown(container.dispose);

        db.markDayDirty('2026-12-22', userId: authedUser.id);
        db.recordPendingSyncDelete(
          entityType: 'weight_log',
          entityId: '2026-12-20',
          userId: authedUser.id,
        );

        final ok = await container
            .read(cloudSyncStateProvider.notifier)
            .syncNow();
        expect(ok, isTrue);
        expect(repo.deleteWeightCalls, 1);
        expect(repo.hydrateCalls, 1);
        expect(repo.pushAllCalls, 1);
        expect(db.getDirtyDayRevisions(userId: authedUser.id), isEmpty);
        expect(
          container.read(cloudSyncStateProvider).status,
          CloudSyncStatus.synced,
        );
      },
    );

    test('syncNow coalesces concurrent calls into one in-flight run', () async {
      final gate = Completer<void>();
      final repo = _FakeCloudRepository(syncGate: gate);
      final container = makeContainer(repo);
      addTearDown(container.dispose);

      final notifier = container.read(cloudSyncStateProvider.notifier);
      final f1 = notifier.syncNow();
      final f2 = notifier.syncNow();
      gate.complete();

      final results = await Future.wait<bool>([f1, f2]);
      expect(results, [true, true]);
      expect(repo.hydrateCalls, 1);
      expect(repo.pushAllCalls, 1);
    });

    test(
      'hydrateForSignIn and pushLocalCacheForUser report error state on throw',
      () async {
        final repo = _FakeCloudRepository(
          throwOnHydrate: StateError('hydrate failed'),
          throwOnPushAll: StateError('push failed'),
        );
        final container = makeContainer(repo);
        addTearDown(container.dispose);

        final notifier = container.read(cloudSyncStateProvider.notifier);
        await notifier.hydrateForSignIn(authedUser.id);
        expect(
          container.read(cloudSyncStateProvider).status,
          CloudSyncStatus.error,
        );

        final pushed = await notifier.pushLocalCacheForUser(authedUser.id);
        expect(pushed, isFalse);
        expect(
          container.read(cloudSyncStateProvider).status,
          CloudSyncStatus.error,
        );
      },
    );
  });
}
