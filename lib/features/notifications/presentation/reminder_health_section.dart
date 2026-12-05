import 'dart:async';

import 'package:college_os/core/services/notifications/notification_models.dart';
import 'package:college_os/core/theme/spacing.dart';
import 'package:college_os/features/notifications/application/class_reminder_providers.dart';
import 'package:college_os/features/notifications/application/notification_providers.dart';
import 'package:college_os/features/notifications/domain/class_reminder_preset.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// Shows whether Android will actually deliver class reminders on this phone,
/// with one tap to fix each setting and a one-minute test reminder.
class ReminderHealthSection extends ConsumerStatefulWidget {
  const ReminderHealthSection({super.key});

  @override
  ConsumerState<ReminderHealthSection> createState() =>
      _ReminderHealthSectionState();
}

class _ReminderHealthSectionState extends ConsumerState<ReminderHealthSection>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The student usually comes back from Android's settings screen.
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(reminderDeliveryHealthProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final health = ref.watch(reminderDeliveryHealthProvider).value;
    final reminders = ref.watch(pendingClassRemindersProvider);
    final classReminders = reminders
        ?.where((reminder) => reminder.entityId != classReminderRefreshKey)
        .toList(growable: false);
    final next = classReminders?.firstOrNull?.scheduledAt;
    final platform = ref.read(notificationPlatformProvider);
    final isXiaomiFamily = switch (health?.manufacturer?.toLowerCase()) {
      'xiaomi' || 'redmi' || 'poco' => true,
      _ => false,
    };

    return Column(
      key: const Key('reminder_health'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Reminder health',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        // Same card + list-tile look as "Reminder delivery" above it.
        Card(
          child: Column(
            children: [
              _HealthRow(
                key: const Key('health_notifications'),
                label: 'Notifications allowed',
                ok: health?.notificationsAllowed,
                fixLabel: 'Allow',
                onFix: () => _run(context, platform.openNotificationSettings),
              ),
              _HealthRow(
                key: const Key('health_exact_alarms'),
                label: 'Exact alarms allowed',
                ok: health?.exactAlarmsAllowed,
                fixLabel: 'Allow',
                onFix: () =>
                    _run(context, platform.requestExactAlarmPermission),
              ),
              _HealthRow(
                key: const Key('health_battery'),
                label: 'Battery unrestricted',
                ok: health?.batteryUnrestricted,
                fixLabel: 'Fix',
                onFix: () =>
                    _run(context, platform.requestBatteryOptimizationExemption),
              ),
              ListTile(
                key: const Key('health_next_reminder'),
                dense: true,
                leading: const Icon(Icons.schedule_rounded),
                title: Text(
                  next == null
                      ? 'No class reminder scheduled'
                      : 'Next: ${DateFormat('EEE d MMM, h:mm a').format(next)}',
                ),
                subtitle: classReminders == null || classReminders.isEmpty
                    ? null
                    : Text(
                        '${classReminders.length} class reminders set for the next '
                        '$classReminderHorizonDays days',
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (isXiaomiFamily || health?.batteryUnrestricted == false) ...[
          Text(
            isXiaomiFamily
                ? 'On Xiaomi, Redmi and POCO phones also turn on Autostart, '
                      'set Battery saver to "No restrictions", and lock '
                      'CollegeOS in Recents. Clearing it from Recents can '
                      'delete its alarms.'
                : 'Some phones also need CollegeOS allowed to start in the '
                      'background.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          TextButton.icon(
            key: const Key('open_background_start_settings'),
            onPressed: () =>
                _run(context, platform.openBackgroundStartSettings),
            icon: const Icon(Icons.open_in_new_rounded),
            label: const Text('Open autostart settings'),
          ),
        ],
        const SizedBox(height: AppSpacing.xs),
        OutlinedButton.icon(
          key: const Key('send_test_reminder'),
          onPressed: () async {
            var sent = false;
            try {
              sent = await ref
                  .read(notificationCoordinatorProvider)
                  .scheduleTestReminder();
            } catch (_) {
              sent = false;
            }
            if (!context.mounted) return;
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(
                content: Text(
                  sent
                      ? 'Test reminder set for 1 minute from now. Lock the '
                            'phone and wait for it.'
                      : 'Android has blocked CollegeOS notifications.',
                ),
              ),
            );
          },
          icon: const Icon(Icons.alarm_rounded),
          label: const Text('Send test reminder in 1 min'),
        ),
      ],
    );
  }

  void _run(BuildContext context, Future<Object?> Function() action) {
    unawaited(
      action().then<void>(
        (_) => ref.invalidate(reminderDeliveryHealthProvider),
        onError: (Object _) {
          if (!context.mounted) return;
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text(
                'Could not open that screen. Open Android Settings → Apps → '
                'CollegeOS.',
              ),
            ),
          );
        },
      ),
    );
  }
}

class _HealthRow extends StatelessWidget {
  const _HealthRow({
    required this.label,
    required this.ok,
    required this.fixLabel,
    required this.onFix,
    super.key,
  });

  final String label;
  final bool? ok;
  final String fixLabel;
  final VoidCallback onFix;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (icon, color, status) = switch (ok) {
      true => (Icons.check_circle_rounded, colors.primary, 'Yes'),
      false => (Icons.error_rounded, colors.error, 'No'),
      null => (Icons.help_outline_rounded, colors.onSurfaceVariant, 'Unknown'),
    };
    return ListTile(
      dense: true,
      leading: Icon(icon, color: color),
      title: Text(label),
      subtitle: Text(status),
      trailing: ok == false
          ? TextButton(onPressed: onFix, child: Text(fixLabel))
          : null,
    );
  }
}
