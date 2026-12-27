import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sique/domain/models/macro_program.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/sique_container_route.dart';
import 'package:sique/presentation/widgets/sique_controls.dart';
import 'package:sique/presentation/widgets/sique_frosted_chrome.dart';

/// Card 7 (Step 12): Pure Swiss 'Save Your Strategy' & Dashboard Launch.
///
/// Mirrors Step 11's unboxed editorial typography:
/// - Standalone daily calorie hero + 8px segmented P/C/F proportion bar.
/// - Clean 3-column inline macro readout.
/// - Flat hairline-divided rows for Health Connect and Google Sign-In.
/// - Pinned frosted sticky CTA bar for zero-scroll dashboard launch.
class Card07SaveStrategy extends ConsumerStatefulWidget {
  const Card07SaveStrategy({
    super.key,
    required this.program,
    required this.onFinish,
    this.onFinishWithOrigin,
  });

  final WeeklyMacroProgram program;
  final VoidCallback onFinish;
  final ValueChanged<Offset?>? onFinishWithOrigin;

  @override
  ConsumerState<Card07SaveStrategy> createState() => _Card07SaveStrategyState();
}

class _Card07SaveStrategyState extends ConsumerState<Card07SaveStrategy> {
  bool _healthConnectEnabled = false;

  @override
  void initState() {
    super.initState();
    _healthConnectEnabled = ref.read(healthConnectSyncProvider).hasPermissions;
  }

  void _finishAndLaunch([Offset? origin]) {
    final db = ref.read(databaseProvider);
    db.setSetting('onboarding_completed', 'true');
    db.setSetting('onboarding_step', '0');
    final onFinishWithOrigin = widget.onFinishWithOrigin;
    if (onFinishWithOrigin != null) {
      onFinishWithOrigin(origin);
    } else {
      widget.onFinish();
    }
  }

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    final days = widget.program.days;
    final avgProtein = days.isEmpty
        ? 0.0
        : days.fold<double>(0.0, (s, d) => s + d.proteinGrams) / days.length;
    final avgCarbs = days.isEmpty
        ? 0.0
        : days.fold<double>(0.0, (s, d) => s + d.carbsGrams) / days.length;
    final avgFat = days.isEmpty
        ? 0.0
        : days.fold<double>(0.0, (s, d) => s + d.fatGrams) / days.length;

    final pKcal = avgProtein * 4.0;
    final cKcal = avgCarbs * 4.0;
    final fKcal = avgFat * 9.0;
    final totalKcal = pKcal + cKcal + fKcal;
    final pFlex = totalKcal > 0
        ? ((pKcal / totalKcal) * 100).round().clamp(1, 98)
        : 30;
    final cFlex = totalKcal > 0
        ? ((cKcal / totalKcal) * 100).round().clamp(1, 98)
        : 45;
    final fFlex = totalKcal > 0
        ? ((fKcal / totalKcal) * 100).round().clamp(1, 98)
        : 25;

    final authState = ref.watch(authNotifierProvider);
    final isAuthConfigured = ref.watch(authRepositoryProvider).isConfigured;
    final user = authState.user;
    final isAuthenticated = authState.isAuthenticated;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            children: [
              Text(
                'Program Ready',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: sc.activeBlueText,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Your Blueprint is Live.',
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: sc.textPrimary,
                  letterSpacing: -0.9,
                  height: 1.08,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Your starting targets are calibrated to your goal.',
                style: TextStyle(
                  fontSize: 15,
                  color: sc.textSecondary,
                  height: 1.38,
                ),
              ),
              const SizedBox(height: 30),

              // Unboxed typographic daily target recap (aligned with Step 11)
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '${widget.program.dailyAverageCalories.round()}',
                    style: TextStyle(
                      fontSize: 48,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.6,
                      height: 1.0,
                      color: sc.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'kcal / day',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: sc.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Crisp 8px horizontal segmented P/C/F bar
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 8,
                  width: double.infinity,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: pFlex,
                        child: ColoredBox(color: sc.protein),
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        flex: cFlex,
                        child: ColoredBox(color: sc.carbs),
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        flex: fFlex,
                        child: ColoredBox(color: sc.fat),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Unboxed 3-column inline macro readout
              Row(
                children: [
                  _InlineMacroColumn(
                    label: 'Protein',
                    grams: avgProtein.round(),
                    color: sc.protein,
                  ),
                  _InlineMacroColumn(
                    label: 'Carbs',
                    grams: avgCarbs.round(),
                    color: sc.carbs,
                  ),
                  _InlineMacroColumn(
                    label: 'Fat',
                    grams: avgFat.round(),
                    color: sc.fat,
                  ),
                ],
              ),
              const SizedBox(height: 28),

              Divider(height: 1, color: sc.cardBorder),

              // 1. Health Connect Row (flat hairline-divided)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Row(
                  children: [
                    Icon(Icons.favorite_rounded, color: sc.calories, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Google Health Connect',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: sc.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'On-device sync for scale weights.',
                            style: TextStyle(
                              fontSize: 13,
                              color: sc.textSecondary,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Switch(
                      key: const Key('onboarding_health_connect_toggle'),
                      value: _healthConnectEnabled,
                      activeTrackColor: sc.activeBlue,
                      onChanged: (val) async {
                        AppHaptics.selectionClick();
                        setState(() => _healthConnectEnabled = val);
                        ref
                            .read(authNotifierProvider.notifier)
                            .setHealthConnectEnabled(val);
                        if (val) {
                          final granted = await ref
                              .read(healthConnectSyncProvider.notifier)
                              .requestPermissions();
                          if (!granted && mounted) {
                            setState(() => _healthConnectEnabled = false);
                            ref
                                .read(authNotifierProvider.notifier)
                                .setHealthConnectEnabled(false);
                          }
                        }
                      },
                    ),
                  ],
                ),
              ),

              Divider(height: 1, color: sc.cardBorder),

              // 2. Sique Account Row (flat hairline-divided)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.account_circle_outlined,
                          color: sc.activeBlue,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Sique Account',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: sc.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Sign in with Google to save and sync your strategy.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: sc.textSecondary,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (isAuthenticated) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: sc.activeBlue.withValues(alpha: 0.12),
                          borderRadius: AppRadii.mdBorderRadius,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.account_circle_rounded,
                              color: sc.activeBlue,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Signed in as ${user.displayName.isNotEmpty ? user.displayName : (user.email.isNotEmpty ? user.email : "Athlete")}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: sc.textPrimary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      if (!isAuthConfigured) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: sc.cardElevated,
                            borderRadius: AppRadii.mdBorderRadius,
                            border: Border.all(color: sc.cardBorder),
                          ),
                          child: Text(
                            'Google Sign-In is unavailable in this build.',
                            style: TextStyle(
                              fontSize: 12,
                              color: sc.textSecondary,
                            ),
                          ),
                        ),
                      ],
                      if (authState is AuthError) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: sc.calories.withValues(alpha: 0.12),
                            borderRadius: AppRadii.mdBorderRadius,
                            border: Border.all(
                              color: sc.calories.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            authState.message,
                            style: TextStyle(
                              fontSize: 12,
                              color: sc.caloriesSecondary,
                            ),
                          ),
                        ),
                      ],
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          key: const Key('onboarding_google_sign_in_btn'),
                          onPressed:
                              (authState is AuthLoading || !isAuthConfigured)
                              ? null
                              : () {
                                  AppHaptics.lightImpact();
                                  ref
                                      .read(authNotifierProvider.notifier)
                                      .signInWithGoogle();
                                },
                          icon: authState is AuthLoading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.g_mobiledata_rounded,
                                  size: 22,
                                ),
                          label: Text(
                            authState is AuthLoading
                                ? 'Signing in...'
                                : (authState is AuthError
                                      ? 'Retry Google Sign-In'
                                      : 'Sign in with Google'),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: sc.textPrimary,
                            side: BorderSide(color: sc.cardBorder),
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: const RoundedRectangleBorder(
                              borderRadius: AppRadii.mdBorderRadius,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),

        // Pinned Frosted Sticky Bottom CTA Bar
        SiqueFrostedChrome(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
          child: SizedBox(
            width: double.infinity,
            child: Builder(
              builder: (btnCtx) => SiqueButton(
                key: const Key('step_24_continue_btn'),
                label: isAuthenticated
                    ? 'Enter Sique Dashboard'
                    : 'Sign in to Continue',
                icon: isAuthenticated
                    ? Icons.arrow_forward_rounded
                    : Icons.lock_outline_rounded,
                onPressed: isAuthenticated
                    ? () => _finishAndLaunch(
                        SiqueContainerRoute.rectOf(btnCtx)?.center,
                      )
                    : null,
                haptic: SiqueHaptic.medium,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _InlineMacroColumn extends StatelessWidget {
  const _InlineMacroColumn({
    required this.label,
    required this.grams,
    required this.color,
  });

  final String label;
  final int grams;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: context.sc.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${grams}g',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              color: context.sc.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
