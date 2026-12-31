import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/services/home_widget_sync_service.dart';
import 'package:sique/domain/models/user_account.dart';
import 'package:sique/main.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/sique_launch_portal.dart';
import 'package:sique/presentation/widgets/sique_logo_mark.dart';

void main() {
  Widget wrapPortal({
    required Widget child,
    bool enabled = true,
    bool isPreApi31 = false,
    bool disableAnimations = false,
    Brightness platformBrightness = Brightness.dark,
    Brightness themeBrightness = Brightness.dark,
    bool tickerEnabled = true,
    String outcomeTag = 'completed',
    VoidCallback? onCompleteOrBypass,
    VoidCallback? onWatchdogTimeout,
  }) {
    return MaterialApp(
      theme: themeBrightness == Brightness.dark
          ? AppTheme.darkTheme
          : AppTheme.lightTheme,
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(412, 915),
          disableAnimations: disableAnimations,
          platformBrightness: platformBrightness,
        ),
        child: TickerMode(
          enabled: tickerEnabled,
          child: SiqueLaunchPortalHost(
            enabled: enabled,
            isPreApi31: isPreApi31,
            outcomeTag: outcomeTag,
            onCompleteOrBypass: onCompleteOrBypass ?? () {},
            onWatchdogTimeout: onWatchdogTimeout,
            child: child,
          ),
        ),
      ),
    );
  }

  group('EclipseWedgeGeometry', () {
    test('returns identical cached path for the same rounded size', () {
      final a = EclipseWedgeGeometry.cachedCrescentPath(288.0);
      final b = EclipseWedgeGeometry.cachedCrescentPath(288.0);
      expect(identical(a, b), isTrue);
      expect(a.getBounds().width, greaterThan(100));
      expect(a.getBounds().height, greaterThan(100));
    });

    test('coreOffsetFromCenter matches 108dp viewport scaling at 288dp', () {
      final offset = EclipseWedgeGeometry.coreOffsetFromCenter(288.0);
      expect(offset.dx, closeTo(13.0 * (288.0 / 108.0), 0.01));
      expect(offset.dy, closeTo(-13.0 * (288.0 / 108.0), 0.01));
    });
  });

  group('SiqueLaunchPortalHost', () {
    testWidgets(
      'plays 400ms portal, unmounts cleanly, and fires callback once',
      (tester) async {
        var calls = 0;
        await tester.pumpWidget(
          wrapPortal(
            onCompleteOrBypass: () => calls++,
            child: const Scaffold(body: Center(child: Text('Landing'))),
          ),
        );

        expect(
          find.byKey(const Key('sique_launch_portal_overlay')),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Sique logo'), findsNothing);
        expect(calls, 0);

        await tester.pump(const Duration(milliseconds: 150));
        expect(
          find.byKey(const Key('sique_launch_portal_overlay')),
          findsOneWidget,
        );

        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        expect(
          find.byKey(const Key('sique_launch_portal_overlay')),
          findsNothing,
        );
        expect(find.text('Landing'), findsOneWidget);
        expect(calls, 1);
      },
    );

    testWidgets(
      'absorbs taps at 100ms and passes taps through to child at 260ms',
      (tester) async {
        var tapCount = 0;
        await tester.pumpWidget(
          wrapPortal(
            child: Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => tapCount++,
                  child: const Text('Tap Target'),
                ),
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.text('Tap Target'), warnIfMissed: false);
        expect(tapCount, 0);

        await tester.pump(const Duration(milliseconds: 160));
        await tester.tap(find.text('Tap Target'));
        expect(tapCount, 1);
        expect(
          find.byKey(const Key('sique_launch_portal_overlay')),
          findsOneWidget,
        );

        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();
        expect(
          find.byKey(const Key('sique_launch_portal_overlay')),
          findsNothing,
        );
      },
    );

    testWidgets('bypasses immediately when enabled is false', (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        wrapPortal(
          enabled: false,
          onCompleteOrBypass: () => calls++,
          child: const Scaffold(body: Center(child: Text('Landing'))),
        ),
      );
      expect(
        find.byKey(const Key('sique_launch_portal_overlay')),
        findsNothing,
      );
      expect(calls, 1);
    });

    testWidgets(
      'bypasses immediately under reduced motion (MediaQuery.disableAnimations)',
      (tester) async {
        var calls = 0;
        await tester.pumpWidget(
          wrapPortal(
            disableAnimations: true,
            onCompleteOrBypass: () => calls++,
            child: const Scaffold(body: Center(child: Text('Landing'))),
          ),
        );
        await tester.pump();
        expect(
          find.byKey(const Key('sique_launch_portal_overlay')),
          findsNothing,
        );
        expect(calls, 1);
      },
    );

    testWidgets(
      'renders OS light splash palette (#ECEEF2) on Frame 1 even with dark app theme',
      (tester) async {
        await tester.pumpWidget(
          wrapPortal(
            platformBrightness: Brightness.light,
            themeBrightness: Brightness.dark,
            child: const Scaffold(body: Center(child: Text('Landing'))),
          ),
        );

        final customPaint = tester.widget<CustomPaint>(
          find.descendant(
            of: find.byKey(const Key('sique_launch_portal_overlay')),
            matching: find.byType(CustomPaint),
          ),
        );
        final painter = customPaint.painter as SiqueLaunchPortalPainter;
        expect(painter.veilColor, const Color(0xFFECEEF2));
        expect(painter.crescentColor, const Color(0xFF111113));
        expect(painter.coreColor, const Color(0xFFC4163C));

        await tester.pump(const Duration(milliseconds: 450));
      },
    );

    testWidgets(
      '800ms watchdog forcibly unmounts overlay and fires callback once when ticker stalls',
      (tester) async {
        var calls = 0;
        var watchdogFired = false;
        await tester.pumpWidget(
          wrapPortal(
            tickerEnabled: false,
            onCompleteOrBypass: () => calls++,
            onWatchdogTimeout: () => watchdogFired = true,
            child: const Scaffold(body: Center(child: Text('Landing'))),
          ),
        );

        expect(
          find.byKey(const Key('sique_launch_portal_overlay')),
          findsOneWidget,
        );
        await tester.pump(const Duration(milliseconds: 850));
        expect(
          find.byKey(const Key('sique_launch_portal_overlay')),
          findsNothing,
        );
        expect(watchdogFired, isTrue);
        expect(calls, 1);
      },
    );

    testWidgets('supports isPreApi31 60ms mark fade-in cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapPortal(
          isPreApi31: true,
          child: const Scaffold(body: Center(child: Text('Landing'))),
        ),
      );
      final paintStart = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byKey(const Key('sique_launch_portal_overlay')),
          matching: find.byType(CustomPaint),
        ),
      );
      final startPainter = paintStart.painter as SiqueLaunchPortalPainter;
      expect(startPainter.markOpacity, closeTo(0.0, 0.01));

      await tester.pump(const Duration(milliseconds: 60));
      final paintAfter = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byKey(const Key('sique_launch_portal_overlay')),
          matching: find.byType(CustomPaint),
        ),
      );
      final afterPainter = paintAfter.painter as SiqueLaunchPortalPainter;
      expect(afterPainter.markOpacity, closeTo(1.0, 0.01));

      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('default SiqueApp() does not mount launch portal overlay', (
      tester,
    ) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const SiqueApp(),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('sique_launch_portal_overlay')),
        findsNothing,
      );
      await tester.pumpAndSettle();
    });
  });

  group('resolveLaunchPortalDecision', () {
    test(
      'enables portal for authenticated returning user with uid-scoped onboarding flag',
      () {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        final now = DateTime(2026, 12, 31);
        db.saveAccountSession(
          UserAccount(
            id: 'uid_42',
            googleUserId: 'gid_42',
            email: 'user@example.com',
            displayName: 'Test User',
            createdAt: now,
            updatedAt: now,
            isAuthenticated: true,
          ),
        );
        db.setUserId('uid_42');
        db.setSetting('onboarding_completed', 'true');
        // Simulate fresh startup where AppDatabase.currentUserId is still default_user.
        db.setUserId('default_user');

        final decision = resolveLaunchPortalDecision(
          db: db,
          launchCtx: const LaunchPortalContext(
            hasPendingWidgetAction: false,
            isNonLauncherIntent: false,
            isRestoredState: false,
            isPreApi31: false,
          ),
          didNotifLaunch: false,
        );
        expect(decision.showLaunchPortal, isTrue);
        expect(decision.outcome, 'completed');
      },
    );

    test(
      'bypasses on widget, notification, intent, restore, and unonboarded user',
      () {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        final now = DateTime(2026, 12, 31);

        final unonboarded = resolveLaunchPortalDecision(
          db: db,
          launchCtx: const LaunchPortalContext(
            hasPendingWidgetAction: false,
            isNonLauncherIntent: false,
            isRestoredState: false,
            isPreApi31: false,
          ),
          didNotifLaunch: false,
        );
        expect(unonboarded.showLaunchPortal, isFalse);
        expect(unonboarded.outcome, 'bypass_onboarding');

        db.saveAccountSession(
          UserAccount(
            id: 'uid_99',
            googleUserId: 'gid_99',
            email: 'u@example.com',
            displayName: 'U',
            createdAt: now,
            updatedAt: now,
            isAuthenticated: true,
          ),
        );
        db.setUserId('uid_99');
        db.setSetting('onboarding_completed', 'TRUE');
        db.setUserId('default_user');

        final widgetBypass = resolveLaunchPortalDecision(
          db: db,
          launchCtx: const LaunchPortalContext(
            hasPendingWidgetAction: true,
            isNonLauncherIntent: false,
            isRestoredState: false,
            isPreApi31: false,
          ),
          didNotifLaunch: false,
        );
        expect(widgetBypass.showLaunchPortal, isFalse);
        expect(widgetBypass.outcome, 'bypass_widget');

        final notifBypass = resolveLaunchPortalDecision(
          db: db,
          launchCtx: const LaunchPortalContext(
            hasPendingWidgetAction: false,
            isNonLauncherIntent: false,
            isRestoredState: false,
            isPreApi31: false,
          ),
          didNotifLaunch: true,
        );
        expect(notifBypass.showLaunchPortal, isFalse);
        expect(notifBypass.outcome, 'bypass_notif');

        final intentBypass = resolveLaunchPortalDecision(
          db: db,
          launchCtx: const LaunchPortalContext(
            hasPendingWidgetAction: false,
            isNonLauncherIntent: true,
            isRestoredState: false,
            isPreApi31: false,
          ),
          didNotifLaunch: false,
        );
        expect(intentBypass.showLaunchPortal, isFalse);
        expect(intentBypass.outcome, 'bypass_intent');

        final restoreBypass = resolveLaunchPortalDecision(
          db: db,
          launchCtx: const LaunchPortalContext(
            hasPendingWidgetAction: false,
            isNonLauncherIntent: false,
            isRestoredState: true,
            isPreApi31: false,
          ),
          didNotifLaunch: false,
        );
        expect(restoreBypass.showLaunchPortal, isFalse);
        expect(restoreBypass.outcome, 'bypass_restore');
      },
    );
  });
}
