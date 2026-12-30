import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/screens/strategy/checkin_ritual_screen.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/sique_bouncy.dart';
import 'package:sique/presentation/widgets/sique_tonal_card.dart';

const String _dismissedDateKey = 'checkin_banner_dismissed_date';

String _formatLocalDate(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);

/// Reactive wrapper around the device-local, tenant-scoped
/// `checkin_banner_dismissed_date` setting.
///
/// Re-evaluates on [userDataEpochProvider] changes (account switches) and on
/// app resume so crossing midnight automatically brings back a due card.
class CheckInBannerDismissedNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(userDataEpochProvider);
    final db = ref.watch(databaseProvider);
    final listener = AppLifecycleListener(
      onResume: () {
        if (ref.mounted) {
          refreshForCurrentDate();
        }
      },
    );
    ref.onDispose(listener.dispose);
    return db.getSetting(_dismissedDateKey, '');
  }

  /// Dismisses the due check-in card for the current local calendar day.
  void dismissToday() {
    final db = ref.read(databaseProvider);
    final today = _formatLocalDate(ref.read(clockProvider)());
    db.setSetting(_dismissedDateKey, today);
    state = today;
  }

  /// Re-reads the stored dismissal date (called on app resume for midnight rollover).
  void refreshForCurrentDate() {
    final db = ref.read(databaseProvider);
    final stored = db.getSetting(_dismissedDateKey, '');
    if (state != stored) {
      state = stored;
    } else {
      final today = _formatLocalDate(ref.read(clockProvider)());
      if (stored.isNotEmpty && stored != today) {
        state = '';
      }
    }
  }
}

/// Provider exposing the local `yyyy-MM-dd` date on which the Dashboard due
/// check-in card was dismissed, or empty string if visible.
final checkInBannerDismissedDateProvider =
    NotifierProvider<CheckInBannerDismissedNotifier, String>(
      CheckInBannerDismissedNotifier.new,
    );

void _openCheckInRitual(BuildContext context) {
  Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(builder: (_) => const CheckinRitualScreen()),
  );
}

/// Subtle countdown pill shown in the Dashboard header bar on non-due days.
///
/// Hidden when a check-in is due or on Day 0 for brand-new users so the
/// Calorie Gauge never shifts down on non-check-in days.
class DashboardCheckInHeaderPill extends ConsumerWidget {
  const DashboardCheckInHeaderPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final schedule = ref.watch(checkInScheduleProvider);
    if (schedule.isDue || !schedule.shouldShowCountdownPill) {
      return const SizedBox.shrink();
    }

    final sc = context.sc;
    final daysLeft = schedule.daysUntilNextCheckIn;
    final label = 'Check-in in ${daysLeft}d';
    final semanticsLabel =
        'Next weekly check-in in $daysLeft ${daysLeft == 1 ? 'day' : 'days'}. Double tap to preview.';

    return Semantics(
      button: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: SiqueBouncy(
        key: const Key('dashboard_checkin_header_pill'),
        scaleDown: 0.95,
        onTap: () => _openCheckInRitual(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            widthFactor: 1.0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: sc.cardElevated,
                borderRadius: BorderRadius.circular(AppRadii.pill),
                border: Border.all(color: sc.cardBorder, width: 0.8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.event_repeat_rounded,
                    size: 13,
                    color: sc.textSecondary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.labelSmall.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: sc.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Prominent, adherence-neutral check-in card shown above the Calorie Gauge on
/// Dashboard only when a weekly check-in is due and not dismissed today.
///
/// Includes internal bottom padding so returning [SizedBox.shrink] leaves `0px`
/// blank gap when hidden or dismissed.
class DashboardCheckInBanner extends ConsumerWidget {
  const DashboardCheckInBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final schedule = ref.watch(checkInScheduleProvider);
    if (!schedule.isDue) return const SizedBox.shrink();

    final dismissedDate = ref.watch(checkInBannerDismissedDateProvider);
    final today = _formatLocalDate(ref.watch(clockProvider)());
    if (dismissedDate == today) return const SizedBox.shrink();

    final sc = context.sc;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SiqueTonalCard(
        key: const Key('dashboard_checkin_due_banner'),
        borderRadius: AppRadii.cardLarge,
        borderColor: sc.accent.withValues(alpha: 0.35),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        onTap: () => _openCheckInRitual(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: sc.accentSoft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.event_available_rounded,
                    size: 18,
                    color: sc.accent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Weekly Check-In Ready',
                        style: AppTypography.titleSmall.copyWith(
                          fontWeight: FontWeight.w700,
                          color: sc.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Review your week and pick next week’s challenges.',
                        style: AppTypography.bodySmall.copyWith(
                          color: sc.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: sc.textSecondary,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Start Weekly Check-In',
                    excludeSemantics: true,
                    child: SiqueBouncy(
                      key: const Key('dashboard_checkin_start_btn'),
                      scaleDown: 0.97,
                      onTap: () => _openCheckInRitual(context),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: sc.buttonBackground,
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Start Check-In',
                            style: AppTypography.labelLarge.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: sc.buttonText,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Semantics(
                  button: true,
                  label: 'Dismiss weekly check-in for today',
                  excludeSemantics: true,
                  child: TextButton(
                    key: const Key('dashboard_checkin_dismiss_btn'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      foregroundColor: sc.textSecondary,
                    ),
                    onPressed: () => ref
                        .read(checkInBannerDismissedDateProvider.notifier)
                        .dismissToday(),
                    child: Text(
                      'Dismiss for today',
                      style: AppTypography.labelMedium.copyWith(
                        color: sc.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
