import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/services/home_widget_sync_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.h4rysh.sique/home_widget');
  final captured = <MethodCall>[];
  String? pendingActionResponse;

  setUp(() {
    captured.clear();
    pendingActionResponse = null;
    HomeWidgetSyncService.debugIsAndroidOverride = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          captured.add(call);
          if (call.method == 'consumePendingAction') {
            return pendingActionResponse;
          }
          return true;
        });
  });

  tearDown(() {
    HomeWidgetSyncService.setActionHandler(null);
    HomeWidgetSyncService.debugIsAndroidOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('HomeWidgetSyncService', () {
    test('updateRemainingMacros sends all 12 rounded integer keys', () async {
      await HomeWidgetSyncService.updateRemainingMacros(
        caloriesRemaining: 1200.4,
        proteinRemaining: 90.6,
        carbsRemaining: 140.2,
        fatRemaining: 40.8,
        caloriesConsumed: 799.6,
        caloriesTarget: 2000.0,
        proteinConsumed: 69.4,
        proteinTarget: 160.0,
        carbsConsumed: 79.8,
        carbsTarget: 220.0,
        fatConsumed: 24.2,
        fatTarget: 65.0,
      );

      expect(captured, hasLength(1));
      expect(captured.first.method, 'updateMacros');
      expect(captured.first.arguments, <String, int>{
        'caloriesRemaining': 1200,
        'proteinRemaining': 91,
        'carbsRemaining': 140,
        'fatRemaining': 41,
        'caloriesConsumed': 800,
        'caloriesTarget': 2000,
        'proteinConsumed': 69,
        'proteinTarget': 160,
        'carbsConsumed': 80,
        'carbsTarget': 220,
        'fatConsumed': 24,
        'fatTarget': 65,
      });
    });

    test('clamps out-of-range values and converts non-finite to 0', () async {
      await HomeWidgetSyncService.updateRemainingMacros(
        caloriesRemaining: double.nan,
        proteinRemaining: double.infinity,
        carbsRemaining: -999999,
        fatRemaining: 999999,
      );

      expect(captured, hasLength(1));
      final args = captured.first.arguments as Map<Object?, Object?>;
      expect(args['caloriesRemaining'], 0);
      expect(args['proteinRemaining'], 0);
      expect(args['carbsRemaining'], -50000);
      expect(args['fatRemaining'], 50000);
    });

    test('clearMacros invokes clearMacros on channel', () async {
      await HomeWidgetSyncService.clearMacros();

      expect(captured, hasLength(1));
      expect(captured.first.method, 'clearMacros');
    });

    test('consumePendingAction returns mocked action string', () async {
      pendingActionResponse = 'scan_barcode';

      final action = await HomeWidgetSyncService.consumePendingAction();

      expect(captured, hasLength(1));
      expect(captured.first.method, 'consumePendingAction');
      expect(action, 'scan_barcode');
    });

    test(
      'setActionHandler receives onWidgetAction and stops after clearing',
      () async {
        final received = <String>[];
        HomeWidgetSyncService.setActionHandler(received.add);

        final encoded = const StandardMethodCodec().encodeMethodCall(
          const MethodCall('onWidgetAction', 'quick_add'),
        );
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(channel.name, encoded, (_) {});
        expect(received, ['quick_add']);

        HomeWidgetSyncService.setActionHandler(null);
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(channel.name, encoded, (_) {});
        expect(received, ['quick_add']);
      },
    );

    test('no-ops without invoking channel when not on Android', () async {
      HomeWidgetSyncService.debugIsAndroidOverride = false;

      await HomeWidgetSyncService.updateRemainingMacros(
        caloriesRemaining: 500,
        proteinRemaining: 40,
        carbsRemaining: 50,
        fatRemaining: 20,
      );
      await HomeWidgetSyncService.clearMacros();
      final pending = await HomeWidgetSyncService.consumePendingAction();
      HomeWidgetSyncService.setActionHandler((_) {});

      expect(pending, isNull);
      expect(captured, isEmpty);
    });
  });
}
