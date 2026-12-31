import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Non-destructive cold-launch metadata used to decide whether to play or
/// bypass the Eclipse Wedge Spatial Portal before `runApp()`.
class LaunchPortalContext {
  const LaunchPortalContext({
    required this.hasPendingWidgetAction,
    required this.isNonLauncherIntent,
    required this.isRestoredState,
    required this.isPreApi31,
  });

  /// Safe bypass defaults used on non-Android platforms and headless tests.
  const LaunchPortalContext.bypass()
    : hasPendingWidgetAction = false,
      isNonLauncherIntent = true,
      isRestoredState = false,
      isPreApi31 = false;

  final bool hasPendingWidgetAction;
  final bool isNonLauncherIntent;
  final bool isRestoredState;
  final bool isPreApi31;
}

/// Pushes remaining daily calories & macros to the native Android Home Widget.
class HomeWidgetSyncService {
  const HomeWidgetSyncService._();

  static const MethodChannel _channel = MethodChannel(
    'com.h4rysh.sique/home_widget',
  );

  @visibleForTesting
  static bool? debugIsAndroidOverride;

  static bool get _isAndroid =>
      debugIsAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

  static int _safeRound(double v) =>
      v.isFinite ? v.round().clamp(-50000, 50000) : 0;

  static Future<void> updateRemainingMacros({
    required double caloriesRemaining,
    required double proteinRemaining,
    required double carbsRemaining,
    required double fatRemaining,
    double caloriesConsumed = 0,
    double caloriesTarget = 0,
    double proteinConsumed = 0,
    double proteinTarget = 0,
    double carbsConsumed = 0,
    double carbsTarget = 0,
    double fatConsumed = 0,
    double fatTarget = 0,
  }) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('updateMacros', {
        'caloriesRemaining': _safeRound(caloriesRemaining),
        'proteinRemaining': _safeRound(proteinRemaining),
        'carbsRemaining': _safeRound(carbsRemaining),
        'fatRemaining': _safeRound(fatRemaining),
        'caloriesConsumed': _safeRound(caloriesConsumed),
        'caloriesTarget': _safeRound(caloriesTarget),
        'proteinConsumed': _safeRound(proteinConsumed),
        'proteinTarget': _safeRound(proteinTarget),
        'carbsConsumed': _safeRound(carbsConsumed),
        'carbsTarget': _safeRound(carbsTarget),
        'fatConsumed': _safeRound(fatConsumed),
        'fatTarget': _safeRound(fatTarget),
      });
    } on MissingPluginException {
      // Safe no-op in headless/test environments
    } on PlatformException {
      // Safe no-op if widget not pinned
    }
  }

  /// Clears cached macro values on the native Android Home Widget on sign-out / account deletion.
  static Future<void> clearMacros() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('clearMacros');
    } on MissingPluginException {
      // Safe no-op in headless/test environments
    } on PlatformException {
      // Safe no-op if widget not pinned
    }
  }

  /// Non-destructively peeks cold-launch context from Android before `runApp()`
  /// without clearing any pending widget deep-link action.
  static Future<LaunchPortalContext> peekLaunchPortalContext() async {
    if (!_isAndroid) return const LaunchPortalContext.bypass();
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'getLaunchPortalContext',
      );
      if (raw == null) return const LaunchPortalContext.bypass();
      return LaunchPortalContext(
        hasPendingWidgetAction: raw['hasPendingWidgetAction'] == true,
        isNonLauncherIntent: raw['isNonLauncherIntent'] == true,
        isRestoredState: raw['isRestoredState'] == true,
        isPreApi31: raw['isPreApi31'] == true,
      );
    } on MissingPluginException {
      return const LaunchPortalContext.bypass();
    } on PlatformException {
      return const LaunchPortalContext.bypass();
    }
  }

  /// Reads and clears any pending cold-launch deep-link action from Android.
  static Future<String?> consumePendingAction() async {
    if (!_isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('consumePendingAction');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Registers a listener for warm deep-link actions dispatched while running.
  static void setActionHandler(void Function(String action)? handler) {
    if (!_isAndroid) return;
    if (handler == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onWidgetAction') {
        final action = call.arguments;
        if (action is String && action.isNotEmpty) {
          handler(action);
        }
      }
    });
  }
}
