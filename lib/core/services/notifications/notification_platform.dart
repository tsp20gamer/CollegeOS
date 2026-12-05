import 'package:college_os/core/services/notifications/notification_models.dart';

abstract interface class NotificationPlatform {
  Future<String?> initialize(void Function(String payload) onTap);
  Future<bool> notificationsEnabled();
  Future<bool> requestPermission();
  Future<bool> requestExactAlarmPermission();
  Future<void> openNotificationSettings();
  Future<void> showTestNotification();
  Future<void> schedule(CollegeOsNotification notification);
  Future<void> cancel(NotificationEntityType type, int entityId);
  Future<List<PendingCollegeOsNotification>> pending();

  /// Whether Android currently lets alarms ring at their exact minute, or
  /// `null` when unknown.
  Future<bool?> canScheduleExactAlarms();

  /// Notification, exact-alarm and battery state for Reminder health.
  Future<ReminderDeliveryHealth> deliveryHealth();

  /// Asks Android to stop battery optimisation from delaying reminders.
  Future<void> requestBatteryOptimizationExemption();

  /// Opens the phone maker's auto-start / background screen when it has one,
  /// otherwise CollegeOS's Android app-info page.
  Future<void> openBackgroundStartSettings();

  /// Schedules one test reminder at [at] through the same alarm path class
  /// reminders use.
  Future<void> scheduleTestReminder(DateTime at);
}
