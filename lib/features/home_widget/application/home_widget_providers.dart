import 'package:college_os/features/attendance/application/attendance_providers.dart';
import 'package:college_os/features/attendance/domain/attendance_engine.dart';
import 'package:college_os/features/home_widget/data/college_home_widget_service.dart';
import 'package:college_os/features/home_widget/domain/home_widget_projection.dart';
import 'package:college_os/features/subjects/application/subject_providers.dart';
import 'package:college_os/features/timetable/application/timetable_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final homeWidgetPlatformAdapterProvider = Provider<HomeWidgetPlatformAdapter>(
  (ref) => AndroidHomeWidgetPlatformAdapter(),
);

final collegeHomeWidgetServiceProvider = Provider<CollegeHomeWidgetService>(
  (ref) =>
      CollegeHomeWidgetService(ref.watch(homeWidgetPlatformAdapterProvider)),
);

/// What the home-screen widget gets: the next [homeWidgetScheduleDays] days of
/// timetable (holidays, closures, cancellations and one-day classes applied)
/// and today's attendance. It rebuilds when the timetable, calendar or
/// attendance changes, on launch and on resume; the widget works out "now" and
/// "in 25 min" by itself, so the minute tick alone never writes anything.
final collegeHomeWidgetProjectionProvider =
    Provider<AsyncValue<HomeWidgetProjection>>((ref) {
      final nowValue = ref.watch(localMinuteProvider);
      final semesterValue = ref.watch(activeSemesterProvider);
      final snapshotValue = ref.watch(attendanceEngineProvider);
      final entriesValue = ref.watch(timetableEntriesProvider);
      final now = nowValue.value ?? DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final dayValue = ref.watch(attendanceDayProvider(today));
      final values = [
        nowValue,
        semesterValue,
        snapshotValue,
        entriesValue,
        dayValue,
      ];
      if (values.any((value) => value.isLoading && !value.hasValue)) {
        return const AsyncLoading();
      }
      for (final value in values) {
        if (value.hasError) return AsyncError(value.error!, value.stackTrace!);
      }
      final semester = semesterValue.value;
      final snapshot = snapshotValue.value;
      final entries = entriesValue.value ?? const [];
      final days = semester == null || snapshot == null
          ? const <AttendanceDay>[]
          : [
              for (var offset = 0; offset < homeWidgetScheduleDays; offset++)
                AttendanceScheduleEngine.day(
                  snapshot: snapshot,
                  semester: semester,
                  date: DateTime(today.year, today.month, today.day + offset),
                ),
            ];
      return AsyncData(
        HomeWidgetProjectionBuilder.build(
          now: now,
          hasTimetable: semester != null && entries.isNotEmpty,
          days: days,
          attendanceDay: dayValue.value,
          entryRooms: {for (final entry in entries) entry.id: entry.room},
        ),
      );
    });

final homeWidgetPinControllerProvider =
    AsyncNotifierProvider<HomeWidgetPinController, void>(
      HomeWidgetPinController.new,
    );

final class HomeWidgetPinController extends AsyncNotifier<void> {
  @override
  Future<void> build() async {}

  Future<HomeWidgetPinResult> requestPin() async {
    state = const AsyncLoading();
    final result = await ref
        .read(collegeHomeWidgetServiceProvider)
        .requestPin();
    state = const AsyncData(null);
    return result;
  }
}
