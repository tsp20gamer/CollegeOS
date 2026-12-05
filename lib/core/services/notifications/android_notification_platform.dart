import 'package:college_os/core/services/notifications/notification_models.dart';
import 'package:college_os/core/services/notifications/notification_platform.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/services.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

final class AndroidNotificationPlatform implements NotificationPlatform {
  AndroidNotificationPlatform({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _initialization;
  void Function(String payload) _onTap = _ignoreTap;

  static const _channelId = 'collegeos_reminders_v4';
  static const _legacyChannelIds = <String>[
    'collegeos_reminders',
    'collegeos_reminders_v2',
    'collegeos_reminders_v3',
  ];
  static const _testNotificationId = 2147483000;
  static const _testReminderId = 2147483001;
  static const _settingsChannel = MethodChannel(
    'com.collegeos.app/notifications',
  );

  static const _channel = AndroidNotificationChannel(
    _channelId,
    'CollegeOS reminders',
    description: 'Task, assignment, exam, and attendance reminders',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
    showBadge: true,
  );

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      'CollegeOS reminders',
      channelDescription: 'Task, assignment, exam, and attendance reminders',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      enableVibration: true,
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public,
    ),
  );

  @override
  Future<String?> initialize(void Function(String payload) onTap) async {
    _onTap = onTap;
    await _ensureInitialized();
    final launch = await _plugin.getNotificationAppLaunchDetails();
    return launch?.didNotificationLaunchApp == true
        ? launch?.notificationResponse?.payload
        : null;
  }

  @override
  Future<bool> notificationsEnabled() async {
    await _ensureInitialized();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return true;
    final native = await _nativeStatus();
    final permissionEnabled =
        native.postPermissionGranted ??
        native.appNotificationsEnabled ??
        await android.areNotificationsEnabled() ??
        true;
    if (!permissionEnabled) return false;

    final channels = await android.getNotificationChannels();
    final reminderChannel = channels
        ?.where((channel) => channel.id == _channelId)
        .firstOrNull;
    return native.channelEnabled ??
        (reminderChannel == null ||
            reminderChannel.importance != Importance.none);
  }

  @override
  Future<bool> requestPermission() async {
    await _ensureInitialized();
    return await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission() ??
        true;
  }

  @override
  Future<bool> requestExactAlarmPermission() async {
    await _ensureInitialized();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return true;
    final alreadyAllowed = await android.canScheduleExactNotifications();
    if (alreadyAllowed != false) return alreadyAllowed ?? true;
    return await android.requestExactAlarmsPermission() ?? false;
  }

  @override
  Future<void> openNotificationSettings() async {
    await _ensureInitialized();
    await _settingsChannel.invokeMethod(
      'openNotificationSettings',
      <String, String>{'channelId': _channelId},
    );
  }

  @override
  Future<void> showTestNotification() async {
    await _ensureInitialized();
    await _plugin.cancel(id: _testNotificationId);
    await _plugin.show(
      id: _testNotificationId,
      title: 'CollegeOS notifications work',
      body: 'Task and exam reminders will appear on this device.',
      notificationDetails: _details,
    );
  }

  @override
  Future<void> schedule(CollegeOsNotification notification) async {
    await _ensureInitialized();
    await _scheduleExactWithFallback(
      id: notificationId(notification.type, notification.entityId),
      title: notification.title,
      body: notification.body,
      at: notification.scheduledAt,
      payload: notificationPayload(notification.type, notification.entityId),
    );
  }

  @override
  Future<void> scheduleTestReminder(DateTime at) async {
    await _ensureInitialized();
    await _plugin.cancel(id: _testReminderId);
    // Same path as a real class reminder, so the test proves what the
    // reminders themselves will do.
    await _scheduleExactWithFallback(
      id: _testReminderId,
      title: 'CollegeOS test reminder',
      body: 'Class reminders are reaching this phone on time.',
      at: at,
    );
  }

  /// The one scheduling path for every reminder.
  ///
  /// USE_EXACT_ALARM (Android 13+) and SCHEDULE_EXACT_ALARM (Android 12/12L)
  /// make exact access available on a normal install. An inexact alarm is
  /// only the last resort: Doze holds it until the phone next wakes, which
  /// offline can be hours, so a reminder would appear to need the internet.
  Future<void> _scheduleExactWithFallback({
    required int id,
    required String title,
    required String body,
    required DateTime at,
    String? payload,
  }) async {
    final scheduledDate = tz.TZDateTime.from(at, tz.local);
    Future<void> scheduleWith(AndroidScheduleMode mode) =>
        _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: scheduledDate,
          notificationDetails: _details,
          androidScheduleMode: mode,
          payload: payload,
        );
    final exactAlarmAllowed = await canScheduleExactAlarms() ?? true;
    if (!exactAlarmAllowed) {
      await scheduleWith(AndroidScheduleMode.inexactAllowWhileIdle);
      return;
    }
    try {
      await scheduleWith(AndroidScheduleMode.exactAllowWhileIdle);
    } on PlatformException {
      // Exact access can be withdrawn between the check and the alarm (an OEM
      // permission manager, a revoked special access); keep the reminder
      // rather than lose it.
      await scheduleWith(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  @override
  Future<bool?> canScheduleExactAlarms() async {
    await _ensureInitialized();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return null;
    return android.canScheduleExactNotifications();
  }

  @override
  Future<ReminderDeliveryHealth> deliveryHealth() async {
    bool? notificationsAllowed;
    try {
      notificationsAllowed = await notificationsEnabled();
    } catch (_) {}
    bool? exact;
    try {
      exact = await canScheduleExactAlarms();
    } catch (_) {}
    Map<String, Object?>? native;
    try {
      native = await _settingsChannel.invokeMapMethod<String, Object?>(
        'getReminderHealth',
      );
    } on PlatformException {
      native = null;
    } on MissingPluginException {
      native = null;
    }
    return (
      notificationsAllowed: notificationsAllowed,
      exactAlarmsAllowed: exact ?? native?['exactAlarmsAllowed'] as bool?,
      batteryUnrestricted: native?['ignoringBatteryOptimizations'] as bool?,
      manufacturer: native?['manufacturer'] as String?,
    );
  }

  @override
  Future<void> requestBatteryOptimizationExemption() async {
    await _settingsChannel.invokeMethod('requestIgnoreBatteryOptimizations');
  }

  @override
  Future<void> openBackgroundStartSettings() async {
    await _settingsChannel.invokeMethod('openBackgroundStartSettings');
  }

  @override
  Future<void> cancel(NotificationEntityType type, int entityId) async {
    await _plugin.cancel(id: notificationId(type, entityId));
  }

  @override
  Future<List<PendingCollegeOsNotification>> pending() async {
    return (await _plugin.pendingNotificationRequests())
        .map((item) => (id: item.id, payload: item.payload))
        .toList(growable: false);
  }

  /// Reads Android's own permission and channel state.
  ///
  /// This is the bridge [notificationsEnabled] relies on: an OEM
  /// aggregate-permission probe can report `false` after the user has already
  /// granted the visible Android permission, so the native values win when they
  /// are available.
  Future<_NativeNotificationStatus> _nativeStatus() async {
    try {
      final result = await _settingsChannel.invokeMapMethod<String, Object?>(
        'getNotificationStatus',
        <String, String>{'channelId': _channelId},
      );
      return _NativeNotificationStatus(
        postPermissionGranted: result?['postPermissionGranted'] as bool?,
        appNotificationsEnabled: result?['appNotificationsEnabled'] as bool?,
        channelEnabled: result?['channelEnabled'] as bool?,
      );
    } on PlatformException {
      return const _NativeNotificationStatus();
    } on MissingPluginException {
      return const _NativeNotificationStatus();
    }
  }

  Future<void> _ensureInitialized() async {
    final existing = _initialization;
    if (existing != null) {
      await existing;
      return;
    }
    final attempt = _initializePlugin();
    _initialization = attempt;
    try {
      await attempt;
    } catch (_) {
      if (identical(_initialization, attempt)) _initialization = null;
      rethrow;
    }
  }

  Future<void> _initializePlugin() async {
    tz_data.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      // Reminder instants are stored in UTC, so this still preserves the exact
      // delivery instant if the device timezone plugin is temporarily absent.
      tz.setLocalLocation(tz.UTC);
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null) _onTap(payload);
      },
    );
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(_channel);
    for (final channelId in _legacyChannelIds) {
      await android?.deleteNotificationChannel(channelId: channelId);
    }
  }
}

final class _NativeNotificationStatus {
  const _NativeNotificationStatus({
    this.postPermissionGranted,
    this.appNotificationsEnabled,
    this.channelEnabled,
  });

  final bool? postPermissionGranted;
  final bool? appNotificationsEnabled;
  final bool? channelEnabled;
}

void _ignoreTap(String _) {}
