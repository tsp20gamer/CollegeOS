enum NotificationEntityType { task, exam, attendance, classReminder }

typedef CollegeOsNotification = ({
  NotificationEntityType type,
  int entityId,
  String title,
  String body,
  DateTime scheduledAt,
});

typedef PendingCollegeOsNotification = ({int id, String? payload});

/// What Android currently allows for reminder delivery on this phone.
///
/// Any value is `null` when the platform cannot tell, which the UI shows as
/// "unknown" rather than as a problem.
typedef ReminderDeliveryHealth = ({
  bool? notificationsAllowed,
  bool? exactAlarmsAllowed,
  bool? batteryUnrestricted,
  String? manufacturer,
});

/// Outcome of the most recent class-reminder sync, kept for Reminder health.
typedef ClassReminderSyncReport = ({
  DateTime at,
  int scheduled,
  int failed,
  DateTime? nextReminderAt,
  bool? exact,
});

/// Lowest id of the class-reminder band.
///
/// Tasks use their local record id, exams use it negated, attendance is
/// reserved as zero, and class reminders sit in a band above every realistic
/// record id, so all four namespaces stay disjoint at any scale.
const int classReminderNotificationIdBase = 1000000000;

/// Largest record id any namespace accepts.
///
/// Trailing reminders must also stay positive inside Android's signed 32-bit
/// notification ids, which `classReminderNotificationIdBase * 2` still does.
const int _maxNotificationEntityId = classReminderNotificationIdBase;

/// Days of class reminders that can share one timetable entry's id range.
///
/// A class reminder's [CollegeOsNotification.entityId] is an occurrence key:
/// the timetable entry id times this span, plus the class date's day number
/// modulo this span. Every occurrence inside the scheduling window therefore
/// gets its own stable Android id, so one class's reminders never overwrite
/// each other and rescheduling the same occurrence replaces it in place. The
/// window ([classReminderHorizonDays] plus the longest lead time) must stay
/// shorter than this span.
const int classReminderOccurrenceSpan = 32;

/// Occurrence key reserved for the "open CollegeOS to keep class reminders
/// coming" nudge. Real entries start at id 1, so keys below
/// [classReminderOccurrenceSpan] never belong to a class.
const int classReminderRefreshKey = 1;

/// Stable occurrence key for [entryId]'s class on [classDate] (local date).
int classReminderOccurrenceKey(int entryId, DateTime classDate) {
  if (entryId <= 0) throw ArgumentError.value(entryId, 'entryId');
  final day =
      DateTime.utc(
        classDate.year,
        classDate.month,
        classDate.day,
      ).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;
  final key =
      entryId * classReminderOccurrenceSpan + day % classReminderOccurrenceSpan;
  if (key > _maxNotificationEntityId) {
    throw ArgumentError.value(entryId, 'entryId');
  }
  return key;
}

/// Timetable entry id carried by a class-reminder occurrence key, or `null`
/// for the refresh nudge.
int? classReminderEntryIdOf(int occurrenceKey) {
  final entryId = occurrenceKey ~/ classReminderOccurrenceSpan;
  return entryId == 0 ? null : entryId;
}

int notificationId(NotificationEntityType type, int entityId) {
  if (entityId <= 0 || entityId > _maxNotificationEntityId) {
    throw ArgumentError.value(entityId, 'entityId');
  }
  return switch (type) {
    NotificationEntityType.attendance =>
      entityId == 1
          ? 0 // Tasks are positive and exams negative; zero is reserved.
          : throw ArgumentError.value(entityId, 'entityId'),
    NotificationEntityType.task => entityId,
    NotificationEntityType.exam => -entityId,
    NotificationEntityType.classReminder =>
      classReminderNotificationIdBase + entityId,
  };
}

String notificationPayload(NotificationEntityType type, int entityId) =>
    '${type.name}:$entityId';

({NotificationEntityType type, int entityId})? parseNotificationPayload(
  String? payload,
) {
  if (payload == null) return null;
  final parts = payload.split(':');
  if (parts.length != 2) return null;
  final id = int.tryParse(parts[1]);
  if (id == null || id <= 0) return null;
  final type = switch (parts[0]) {
    'task' => NotificationEntityType.task,
    'exam' => NotificationEntityType.exam,
    'attendance' when id == 1 => NotificationEntityType.attendance,
    'classReminder' => NotificationEntityType.classReminder,
    _ => null,
  };
  return type == null ? null : (type: type, entityId: id);
}
