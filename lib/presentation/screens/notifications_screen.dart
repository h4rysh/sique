import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/sique_secondary_controls.dart';
import 'package:sique/presentation/widgets/sique_section_header.dart';
import 'package:sique/presentation/widgets/sique_snackbar_helper.dart';
import 'package:sique/presentation/widgets/sique_tonal_card.dart';

/// Settings screen for Sique's 100% local, adherence-neutral reminders.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  static const List<String> _weekdayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  static TimeOfDay _minutesToTimeOfDay(int minutes) {
    final safe = minutes.clamp(0, 24 * 60 - 1);
    return TimeOfDay(hour: safe ~/ 60, minute: safe % 60);
  }

  static int _timeOfDayToMinutes(TimeOfDay time) =>
      time.hour * 60 + time.minute;

  String _formatMinutes(BuildContext context, int minutes) {
    final tod = _minutesToTimeOfDay(minutes);
    return MaterialLocalizations.of(context).formatTimeOfDay(tod);
  }

  Future<void> _pickTime({
    required BuildContext context,
    required int initialMinutes,
    required ValueChanged<int> onPicked,
  }) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _minutesToTimeOfDay(initialMinutes),
    );
    if (picked == null) return;
    onPicked(_timeOfDayToMinutes(picked));
  }

  Widget _buildMealReminderRow({
    required BuildContext context,
    required Key switchKey,
    required String title,
    required bool mealEnabled,
    required bool sectionEnabled,
    required int minutes,
    required bool inQuietHours,
    required ValueChanged<bool> onToggle,
    required ValueChanged<int> onPicked,
  }) {
    final sc = context.sc;
    final active = sectionEnabled && mealEnabled;
    return Opacity(
      opacity: sectionEnabled ? 1.0 : 0.45,
      child: SiqueSettingsRow(
        title: Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: sc.textPrimary,
          ),
        ),
        subtitle: Text(
          inQuietHours && mealEnabled
              ? 'Inside quiet hours — shifts to end of quiet window'
              : (mealEnabled ? 'Enabled' : 'Paused'),
          style: TextStyle(
            fontSize: 12,
            color: (inQuietHours && mealEnabled)
                ? sc.warning
                : sc.textSecondary,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Opacity(
              opacity: active ? 1.0 : 0.45,
              child: Semantics(
                button: true,
                label:
                    '$title reminder time, ${_formatMinutes(context, minutes)}',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: active
                      ? () => _pickTime(
                          context: context,
                          initialMinutes: minutes,
                          onPicked: onPicked,
                        )
                      : null,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    child: Center(
                      widthFactor: 1.0,
                      heightFactor: 1.0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: sc.cardElevated,
                          borderRadius: AppRadii.smBorderRadius,
                          border: Border.all(color: sc.cardBorder, width: 0.8),
                        ),
                        child: Text(
                          _formatMinutes(context, minutes),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: sc.textPrimary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Semantics(
              label: '$title reminder',
              child: Switch(
                key: switchKey,
                value: mealEnabled,
                onChanged: sectionEnabled
                    ? (val) {
                        AppHaptics.selectionClick();
                        onToggle(val);
                      }
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimeRow({
    required BuildContext context,
    required String title,
    String? subtitle,
    required int minutes,
    required bool enabled,
    required bool inQuietHours,
    required ValueChanged<int> onPicked,
  }) {
    final sc = context.sc;
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: SiqueSettingsRow(
        title: Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: sc.textPrimary,
          ),
        ),
        subtitle: (subtitle != null || inQuietHours)
            ? Text(
                inQuietHours
                    ? 'Inside quiet hours — shifts to end of quiet window'
                    : subtitle!,
                style: TextStyle(
                  fontSize: 12,
                  color: inQuietHours ? sc.warning : sc.textSecondary,
                ),
              )
            : null,
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: sc.cardElevated,
            borderRadius: AppRadii.smBorderRadius,
            border: Border.all(color: sc.cardBorder, width: 0.8),
          ),
          child: Text(
            _formatMinutes(context, minutes),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: sc.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        onTap: enabled
            ? () => _pickTime(
                context: context,
                initialMinutes: minutes,
                onPicked: onPicked,
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(notificationPreferencesProvider);
    final notifier = ref.read(notificationPreferencesProvider.notifier);
    final program = ref.watch(weeklyMacroProgramProvider);
    final checkInDayIndex = (program.checkInDayOfWeek - 1).clamp(0, 6);
    final checkInDayLabel = _weekdayNames[checkInDayIndex];
    final sc = context.sc;

    return Scaffold(
      backgroundColor: sc.background,
      appBar: AppBar(
        title: const Text('Notifications'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              children: [
                // Master toggle card
                SiqueTonalCard(
                  padding: EdgeInsets.zero,
                  child: SiqueSwitchRow(
                    key: const Key('notif_master_switch'),
                    title: Text(
                      'Enable Reminders',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: sc.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      prefs.enabled
                          ? '${prefs.activeCount} active · skips already-logged windows'
                          : 'Off · calm local nudges with zero cloud push',
                      style: TextStyle(fontSize: 12, color: sc.textSecondary),
                    ),
                    value: prefs.enabled,
                    onChanged: (next) async {
                      final ok = await notifier.setMasterEnabled(next);
                      if (!ok && next && context.mounted) {
                        showSiqueSnackBar(
                          context,
                          'Notification permission denied. Enable it in Android Settings.',
                          aboveDock: false,
                        );
                      }
                    },
                  ),
                ),

                const SizedBox(height: 16),

                AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: prefs.enabled
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Morning Weigh-In
                            const SiqueSectionHeader(
                              title: 'Morning Weigh-In',
                              padding: EdgeInsets.only(left: 4, bottom: 8),
                            ),
                            SiqueTonalCard(
                              padding: EdgeInsets.zero,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SiqueSwitchRow(
                                    title: Text(
                                      'Weigh-in reminder',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: sc.textPrimary,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'Auto-skips if you already weighed in today',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: sc.textSecondary,
                                      ),
                                    ),
                                    value: prefs.weighInEnabled,
                                    onChanged: (v) => notifier.update(
                                      prefs.copyWith(weighInEnabled: v),
                                    ),
                                  ),
                                  Divider(
                                    height: 1,
                                    indent: 16,
                                    color: sc.cardBorder,
                                  ),
                                  _buildTimeRow(
                                    context: context,
                                    title: 'Weigh-in time',
                                    minutes: prefs.weighInMinutes,
                                    enabled:
                                        prefs.enabled && prefs.weighInEnabled,
                                    inQuietHours: prefs.isInQuietHours(
                                      prefs.weighInMinutes,
                                    ),
                                    onPicked: (m) => notifier.update(
                                      prefs.copyWith(weighInMinutes: m),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 16),

                            // Smart Meal Reminders
                            const SiqueSectionHeader(
                              title: 'Meal Reminders',
                              padding: EdgeInsets.only(left: 4, bottom: 8),
                            ),
                            SiqueTonalCard(
                              padding: EdgeInsets.zero,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SiqueSwitchRow(
                                    title: Text(
                                      'Meal window reminders',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: sc.textPrimary,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'Auto-skips any window you already logged',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: sc.textSecondary,
                                      ),
                                    ),
                                    value: prefs.mealsEnabled,
                                    onChanged: (v) => notifier.update(
                                      prefs.copyWith(mealsEnabled: v),
                                    ),
                                  ),
                                  Divider(
                                    height: 1,
                                    indent: 16,
                                    color: sc.cardBorder,
                                  ),
                                  _buildMealReminderRow(
                                    context: context,
                                    switchKey: const Key(
                                      'notif_breakfast_switch',
                                    ),
                                    title: 'Breakfast',
                                    mealEnabled: prefs.breakfastEnabled,
                                    sectionEnabled:
                                        prefs.enabled && prefs.mealsEnabled,
                                    minutes: prefs.breakfastMinutes,
                                    inQuietHours: prefs.isInQuietHours(
                                      prefs.breakfastMinutes,
                                    ),
                                    onToggle: (v) => notifier.update(
                                      prefs.copyWith(breakfastEnabled: v),
                                    ),
                                    onPicked: (m) => notifier.update(
                                      prefs.copyWith(breakfastMinutes: m),
                                    ),
                                  ),
                                  Divider(
                                    height: 1,
                                    indent: 16,
                                    color: sc.cardBorder,
                                  ),
                                  _buildMealReminderRow(
                                    context: context,
                                    switchKey: const Key('notif_lunch_switch'),
                                    title: 'Lunch',
                                    mealEnabled: prefs.lunchEnabled,
                                    sectionEnabled:
                                        prefs.enabled && prefs.mealsEnabled,
                                    minutes: prefs.lunchMinutes,
                                    inQuietHours: prefs.isInQuietHours(
                                      prefs.lunchMinutes,
                                    ),
                                    onToggle: (v) => notifier.update(
                                      prefs.copyWith(lunchEnabled: v),
                                    ),
                                    onPicked: (m) => notifier.update(
                                      prefs.copyWith(lunchMinutes: m),
                                    ),
                                  ),
                                  Divider(
                                    height: 1,
                                    indent: 16,
                                    color: sc.cardBorder,
                                  ),
                                  _buildMealReminderRow(
                                    context: context,
                                    switchKey: const Key('notif_dinner_switch'),
                                    title: 'Dinner',
                                    mealEnabled: prefs.dinnerEnabled,
                                    sectionEnabled:
                                        prefs.enabled && prefs.mealsEnabled,
                                    minutes: prefs.dinnerMinutes,
                                    inQuietHours: prefs.isInQuietHours(
                                      prefs.dinnerMinutes,
                                    ),
                                    onToggle: (v) => notifier.update(
                                      prefs.copyWith(dinnerEnabled: v),
                                    ),
                                    onPicked: (m) => notifier.update(
                                      prefs.copyWith(dinnerMinutes: m),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 16),

                            // Weekly Check-In & End-of-Day Wrap
                            const SiqueSectionHeader(
                              title: 'Coaching & Wrap-Up',
                              padding: EdgeInsets.only(left: 4, bottom: 8),
                            ),
                            SiqueTonalCard(
                              padding: EdgeInsets.zero,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SiqueSwitchRow(
                                    title: Text(
                                      'Weekly check-in ready',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: sc.textPrimary,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'Synced to $checkInDayLabel from your program',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: sc.textSecondary,
                                      ),
                                    ),
                                    value: prefs.weeklyCheckInEnabled,
                                    onChanged: (v) => notifier.update(
                                      prefs.copyWith(weeklyCheckInEnabled: v),
                                    ),
                                  ),
                                  Divider(
                                    height: 1,
                                    indent: 16,
                                    color: sc.cardBorder,
                                  ),
                                  _buildTimeRow(
                                    context: context,
                                    title: 'Check-in time',
                                    minutes: prefs.weeklyCheckInMinutes,
                                    enabled:
                                        prefs.enabled &&
                                        prefs.weeklyCheckInEnabled,
                                    inQuietHours: prefs.isInQuietHours(
                                      prefs.weeklyCheckInMinutes,
                                    ),
                                    onPicked: (m) => notifier.update(
                                      prefs.copyWith(weeklyCheckInMinutes: m),
                                    ),
                                  ),
                                  Divider(
                                    height: 1,
                                    indent: 16,
                                    color: sc.cardBorder,
                                  ),
                                  SiqueSwitchRow(
                                    title: Text(
                                      'End-of-day log wrap',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: sc.textPrimary,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'Only nudges when today is partially logged',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: sc.textSecondary,
                                      ),
                                    ),
                                    value: prefs.eodWrapEnabled,
                                    onChanged: (v) => notifier.update(
                                      prefs.copyWith(eodWrapEnabled: v),
                                    ),
                                  ),
                                  Divider(
                                    height: 1,
                                    indent: 16,
                                    color: sc.cardBorder,
                                  ),
                                  _buildTimeRow(
                                    context: context,
                                    title: 'Wrap-up time',
                                    minutes: prefs.eodWrapMinutes,
                                    enabled:
                                        prefs.enabled && prefs.eodWrapEnabled,
                                    inQuietHours: prefs.isInQuietHours(
                                      prefs.eodWrapMinutes,
                                    ),
                                    onPicked: (m) => notifier.update(
                                      prefs.copyWith(eodWrapMinutes: m),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 16),

                            // Quiet Hours
                            const SiqueSectionHeader(
                              title: 'Quiet Hours',
                              padding: EdgeInsets.only(left: 4, bottom: 8),
                            ),
                            SiqueTonalCard(
                              padding: EdgeInsets.zero,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SiqueSwitchRow(
                                    title: Text(
                                      'Quiet hours',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: sc.textPrimary,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'Shifts any reminder inside this window to wake time',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: sc.textSecondary,
                                      ),
                                    ),
                                    value: prefs.quietHoursEnabled,
                                    onChanged: (v) => notifier.update(
                                      prefs.copyWith(quietHoursEnabled: v),
                                    ),
                                  ),
                                  Divider(
                                    height: 1,
                                    indent: 16,
                                    color: sc.cardBorder,
                                  ),
                                  _buildTimeRow(
                                    context: context,
                                    title: 'Starts',
                                    minutes: prefs.quietStartMinutes,
                                    enabled: prefs.quietHoursEnabled,
                                    inQuietHours: false,
                                    onPicked: (m) => notifier.update(
                                      prefs.copyWith(quietStartMinutes: m),
                                    ),
                                  ),
                                  Divider(
                                    height: 1,
                                    indent: 16,
                                    color: sc.cardBorder,
                                  ),
                                  _buildTimeRow(
                                    context: context,
                                    title: 'Ends',
                                    minutes: prefs.quietEndMinutes,
                                    enabled: prefs.quietHoursEnabled,
                                    inQuietHours: false,
                                    onPicked: (m) => notifier.update(
                                      prefs.copyWith(quietEndMinutes: m),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SiqueSectionHeader(
                              title: 'Included Reminders',
                              padding: EdgeInsets.only(left: 4, bottom: 8),
                            ),
                            SiqueTonalCard(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const _ReminderPreviewRow(
                                    icon: Icons.monitor_weight_outlined,
                                    title: 'Morning Weigh-In',
                                    subtitle:
                                        'Auto-skips if you already logged weight today.',
                                  ),
                                  Divider(height: 20, color: sc.cardBorder),
                                  const _ReminderPreviewRow(
                                    icon: Icons.restaurant_outlined,
                                    title: 'Smart Meal Windows',
                                    subtitle:
                                        'Gentle nudges for breakfast, lunch, and dinner.',
                                  ),
                                  Divider(height: 20, color: sc.cardBorder),
                                  const _ReminderPreviewRow(
                                    icon: Icons.event_repeat_outlined,
                                    title: 'Weekly Check-In',
                                    subtitle:
                                        'A calm weekly prompt when targets are ready to review.',
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: Text(
                                'All reminders run locally on this device — zero cloud push.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: sc.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReminderPreviewRow extends StatelessWidget {
  const _ReminderPreviewRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: sc.textSecondary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: sc.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: sc.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
