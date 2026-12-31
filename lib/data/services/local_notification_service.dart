import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:intl/intl.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/domain/models/notification_preferences.dart';
import 'package:sique/domain/services/notification_schedule_planner.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Abstract platform adapter so [LocalNotificationService] is fully unit-
/// and widget-testable without platform channels.
abstract class NotificationPlatformClient {
  Future<void> initialize({
    required void Function(String? payload, String? actionId) onResponse,
  });

  Future<bool> requestPermission();

  Future<bool> areNotificationsEnabled();

  Future<void> schedule(PlannedNotification notification);

  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    required String channelId,
    String? payload,
  });

  Future<void> cancel(int id);

  Future<void> cancelAll();

  Future<SiqueNotificationRoute?> getLaunchRoute();
}

/// Resolves the persisted authenticated tenant ID (when present) before
/// marking today complete in [db]. Used by the background notification isolate.
///
/// No-ops safely if no active profile or completed onboarding exists so a
/// signed-out/wiped device never writes orphan `default_user` rows.
@visibleForTesting
bool markNotificationDayComplete(AppDatabase db, {DateTime? now}) {
  final session = db.getAccountSession();
  if (session != null && session.isAuthenticated && session.id.isNotEmpty) {
    db.setUserId(session.id);
  }
  final hasProfile = db.getUserProfile() != null;
  final onboardingDone =
      db.getSetting('onboarding_completed', 'false') == 'true';
  if (!hasProfile && !onboardingDone) {
    return false;
  }
  final todayStr = DateFormat('yyyy-MM-dd').format(now ?? DateTime.now());
  db.setDayComplete(todayStr, true);
  db.markDayDirty(todayStr, userId: db.currentUserId);
  return true;
}

/// Top-level background callback invoked by Android when the user taps a shade
/// action button while the app isolate is backgrounded or terminated.
@pragma('vm:entry-point')
Future<void> siqueNotificationBackgroundHandler(
  NotificationResponse response,
) async {
  final actionId = response.actionId;
  if (actionId == kNotifActionSnooze30m) {
    try {
      await _initTimezone();
      final plugin = FlutterLocalNotificationsPlugin();
      const androidInit = AndroidInitializationSettings('ic_stat_sique');
      await plugin.initialize(
        settings: const InitializationSettings(android: androidInit),
      );
      final route =
          SiqueNotificationRoute.fromPayload(response.payload) ??
          SiqueNotificationRoute.foodLog;
      final snoozeTime = tz.TZDateTime.now(
        tz.local,
      ).add(const Duration(minutes: 30));
      await plugin.zonedSchedule(
        id: kNotifSnooze,
        scheduledDate: snoozeTime,
        title: 'Sique reminder',
        body: 'Ready when you are.',
        payload: route.payload,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: _buildDetails(
          channelId: kNotifChannelDailyId,
          actions: const [kNotifActionSnooze30m],
        ),
      );
    } catch (e, st) {
      developer.log(
        'Background snooze scheduling failed',
        name: 'LocalNotificationService',
        error: e,
        stackTrace: st,
      );
    }
    return;
  }

  if (actionId == kNotifActionMarkDayComplete) {
    AppDatabase? db;
    try {
      db = await AppDatabase.open();
      markNotificationDayComplete(db);
      final plugin = FlutterLocalNotificationsPlugin();
      await plugin.cancel(id: kNotifEodWrap);
    } catch (e, st) {
      developer.log(
        'Background mark-day-complete failed',
        name: 'LocalNotificationService',
        error: e,
        stackTrace: st,
      );
    } finally {
      db?.close();
    }
  }
}

bool _tzInitialized = false;

Future<void> _initTimezone() async {
  if (!_tzInitialized) {
    tz_data.initializeTimeZones();
    _tzInitialized = true;
  }
  try {
    final info = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(info.identifier));
  } catch (e, st) {
    developer.log(
      'Falling back to UTC timezone for local notifications',
      name: 'LocalNotificationService',
      error: e,
      stackTrace: st,
    );
  }
}

NotificationDetails _buildDetails({
  required String channelId,
  List<String> actions = const [],
}) {
  final isCheckIn = channelId == kNotifChannelCheckInId;
  final androidActions = <AndroidNotificationAction>[
    for (final id in actions)
      if (id == kNotifActionSnooze30m)
        const AndroidNotificationAction(
          kNotifActionSnooze30m,
          'Snooze 30m',
          showsUserInterface: false,
          cancelNotification: true,
        )
      else if (id == kNotifActionMarkDayComplete)
        const AndroidNotificationAction(
          kNotifActionMarkDayComplete,
          'Mark Day Complete',
          showsUserInterface: false,
          cancelNotification: true,
        ),
  ];

  return NotificationDetails(
    android: AndroidNotificationDetails(
      channelId,
      isCheckIn ? 'Weekly Check-In' : 'Daily Reminders',
      channelDescription: isCheckIn
          ? 'Alerts when your weekly metabolic check-in is ready.'
          : 'Gentle weigh-in, meal, and end-of-day logging reminders.',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      icon: 'ic_stat_sique',
      actions: androidActions.isEmpty ? null : androidActions,
    ),
  );
}

/// Real Android implementation backed by `flutter_local_notifications`.
class FlutterLocalNotificationsClient implements NotificationPlatformClient {
  FlutterLocalNotificationsClient([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;

  bool get _isSupportedPlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  Future<void> initialize({
    required void Function(String? payload, String? actionId) onResponse,
  }) async {
    if (!_isSupportedPlatform || _initialized) return;
    await _initTimezone();
    const androidInit = AndroidInitializationSettings('ic_stat_sique');
    const darwinInit = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: androidInit,
        iOS: darwinInit,
      ),
      onDidReceiveNotificationResponse: (response) {
        onResponse(response.payload, response.actionId);
      },
      onDidReceiveBackgroundNotificationResponse:
          siqueNotificationBackgroundHandler,
    );
    _initialized = true;
  }

  @override
  Future<bool> requestPermission() async {
    if (!_isSupportedPlatform) return false;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      final granted = await android.requestNotificationsPermission();
      return granted ?? false;
    }
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      final granted = await ios.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return granted ?? false;
    }
    return false;
  }

  @override
  Future<bool> areNotificationsEnabled() async {
    if (!_isSupportedPlatform) return false;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      return await android.areNotificationsEnabled() ?? false;
    }
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      final perms = await ios.checkPermissions();
      return perms?.isEnabled ?? false;
    }
    return false;
  }

  @override
  Future<void> schedule(PlannedNotification notification) async {
    if (!_isSupportedPlatform) return;
    final scheduled = tz.TZDateTime.from(notification.scheduledAt, tz.local);
    await _plugin.zonedSchedule(
      id: notification.id,
      scheduledDate: scheduled,
      title: notification.title,
      body: notification.body,
      payload: notification.route.payload,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      notificationDetails: _buildDetails(
        channelId: notification.channelId,
        actions: notification.actions,
      ),
    );
  }

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    required String channelId,
    String? payload,
  }) async {
    if (!_isSupportedPlatform) return;
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      payload: payload,
      notificationDetails: _buildDetails(channelId: channelId),
    );
  }

  @override
  Future<void> cancel(int id) async {
    if (!_isSupportedPlatform) return;
    await _plugin.cancel(id: id);
  }

  @override
  Future<void> cancelAll() async {
    if (!_isSupportedPlatform) return;
    await _plugin.cancelAll();
  }

  @override
  Future<SiqueNotificationRoute?> getLaunchRoute() async {
    if (!_isSupportedPlatform) return null;
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) return null;
    return SiqueNotificationRoute.fromPayload(
      details.notificationResponse?.payload,
    );
  }
}

/// High-level service managing permission requests, smart reconciliation,
/// test notifications, and deep-link routing events.
class LocalNotificationService {
  LocalNotificationService({
    NotificationPlatformClient? client,
    this._onMarkDayCompleteForeground,
  }) : _client = client ?? FlutterLocalNotificationsClient();

  final NotificationPlatformClient _client;
  final void Function(String dateStr)? _onMarkDayCompleteForeground;

  /// Cancels all scheduled notifications (used on sign-out and account deletion).
  /// Invalidates any pending or in-flight [reconcile] pass so a stale loop
  /// cannot re-schedule reminders after sign-out.
  Future<void> cancelAll() async {
    _epoch++;
    _pendingReconcile = null;
    final active = _activeReconcile;
    if (active != null) {
      await active;
    }
    await _client.cancelAll();
  }

  final StreamController<SiqueNotificationRoute> _routeController =
      StreamController<SiqueNotificationRoute>.broadcast();
  SiqueNotificationRoute? _pendingRoute;
  bool _initialized = false;
  int _epoch = 0;
  Future<void>? _initFuture;
  Future<void>? _activeReconcile;
  ({
    NotificationPreferences prefs,
    NotificationContextSnapshot snapshot,
    DateTime now,
    int epoch,
  })?
  _pendingReconcile;

  Stream<SiqueNotificationRoute> get routeStream => _routeController.stream;

  SiqueNotificationRoute? consumePendingRoute() {
    final route = _pendingRoute;
    _pendingRoute = null;
    return route;
  }

  /// Lightweight pre-`runApp()` check returning whether a notification tap
  /// cold-launched the app, without initializing timezones or handlers.
  static Future<bool> peekDidNotificationLaunchApp() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return false;
    try {
      final details = await FlutterLocalNotificationsPlugin()
          .getNotificationAppLaunchDetails();
      return details?.didNotificationLaunchApp ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    final existing = _initFuture;
    if (existing != null) return existing;
    final current = _doInitialize();
    _initFuture = current;
    return current;
  }

  Future<void> _doInitialize() async {
    try {
      await _client.initialize(onResponse: _handleResponse);
      final launchRoute = await _client.getLaunchRoute();
      if (launchRoute != null) {
        _pendingRoute = launchRoute;
      }
      _initialized = true;
    } catch (e, st) {
      _initFuture = null;
      developer.log(
        'LocalNotificationService.initialize failed',
        name: 'LocalNotificationService',
        error: e,
        stackTrace: st,
      );
    }
  }

  void _handleResponse(String? payload, String? actionId) {
    final route = SiqueNotificationRoute.fromPayload(payload);
    if (actionId == kNotifActionSnooze30m) {
      unawaited(
        scheduleSnooze(route ?? SiqueNotificationRoute.foodLog, DateTime.now()),
      );
      return;
    }
    if (actionId == kNotifActionMarkDayComplete) {
      final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
      _onMarkDayCompleteForeground?.call(todayStr);
      unawaited(_client.cancel(kNotifEodWrap));
      return;
    }
    if (route != null) {
      _pendingRoute = route;
      if (!_routeController.isClosed) {
        _routeController.add(route);
      }
    }
  }

  Future<bool> requestPermission() async {
    try {
      await initialize();
      return await _client.requestPermission();
    } catch (e, st) {
      developer.log(
        'requestPermission failed',
        name: 'LocalNotificationService',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  Future<bool> areNotificationsEnabled() async {
    try {
      await initialize();
      return await _client.areNotificationsEnabled();
    } catch (e, st) {
      developer.log(
        'areNotificationsEnabled failed',
        name: 'LocalNotificationService',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  Future<void> scheduleSnooze(
    SiqueNotificationRoute route,
    DateTime now,
  ) async {
    try {
      await initialize();
      await _client.schedule(
        PlannedNotification(
          id: kNotifSnooze,
          scheduledAt: now.add(const Duration(minutes: 30)),
          title: 'Sique reminder',
          body: 'Ready when you are.',
          channelId: kNotifChannelDailyId,
          route: route,
          actions: const [kNotifActionSnooze30m],
        ),
      );
    } catch (e, st) {
      developer.log(
        'scheduleSnooze failed',
        name: 'LocalNotificationService',
        error: e,
        stackTrace: st,
      );
    }
  }

  Future<void> reconcile({
    required NotificationPreferences prefs,
    required NotificationContextSnapshot snapshot,
    required DateTime now,
  }) {
    _pendingReconcile = (
      prefs: prefs,
      snapshot: snapshot,
      now: now,
      epoch: _epoch,
    );
    final active = _activeReconcile;
    if (active != null) return active;
    final runner = _drainReconcileQueue();
    _activeReconcile = runner;
    return runner;
  }

  Future<void> _drainReconcileQueue() async {
    try {
      while (_pendingReconcile != null) {
        final next = _pendingReconcile!;
        _pendingReconcile = null;
        if (next.epoch != _epoch) continue;
        await _executeReconcile(
          prefs: next.prefs,
          snapshot: next.snapshot,
          now: next.now,
          epoch: next.epoch,
        );
      }
    } finally {
      _activeReconcile = null;
    }
  }

  Future<void> _executeReconcile({
    required NotificationPreferences prefs,
    required NotificationContextSnapshot snapshot,
    required DateTime now,
    required int epoch,
  }) async {
    try {
      await initialize();
      if (epoch != _epoch) return;
      if (!prefs.enabled) {
        await _client.cancelAll();
        return;
      }
      final planned = NotificationSchedulePlanner.plan(
        prefs: prefs,
        now: now,
        snapshot: snapshot,
      );
      final activeIds = planned.map((n) => n.id).toSet();
      for (final id in kAllScheduledNotifIds) {
        if (epoch != _epoch) return;
        if (!activeIds.contains(id)) {
          await _client.cancel(id);
        }
      }
      for (final item in planned) {
        if (epoch != _epoch) return;
        await _client.schedule(item);
      }
    } catch (e, st) {
      developer.log(
        'reconcile failed',
        name: 'LocalNotificationService',
        error: e,
        stackTrace: st,
      );
    }
  }

  void dispose() {
    unawaited(_routeController.close());
  }
}
