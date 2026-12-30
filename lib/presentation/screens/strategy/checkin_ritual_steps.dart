import 'package:flutter/material.dart';
import 'package:sique/domain/models/check_in_v2_models.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/sique_bouncy.dart';
import 'package:sique/presentation/widgets/sique_container_route.dart';
import 'package:sique/presentation/widgets/sique_frosted_chrome.dart';
import 'package:sique/presentation/widgets/strategy/checkin_review_sections.dart';

/// Step 1 of [CheckinRitualScreen]: Week in review, daily target calibration
/// (or `Locked` in Manual mode), math breakdown, expenditure insight, and the
/// existing binary adaptation `FilterChip`s (zero sliders).
class CheckinRitualStep1View extends StatelessWidget {
  const CheckinRitualStep1View({
    super.key,
    required this.recommendation,
    required this.useImperial,
    required this.isReadOnlyPreview,
    required this.onToggleModification,
  });

  final CheckInRecommendationV2 recommendation;
  final bool useImperial;
  final bool isReadOnlyPreview;
  final ValueChanged<CheckInModificationKind> onToggleModification;

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    final rec = recommendation;
    final daysLeft = rec.daysUntilNextCheckIn;
    final delta = rec.calorieDelta;
    final isIncrease = delta > 0;
    final isZero = delta.abs() < 0.5;

    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isReadOnlyPreview) ...[
            CheckInNoticeBanner(
              icon: Icons.visibility_rounded,
              color: sc.accent,
              title:
                  'Preview · Next check-in in $daysLeft ${daysLeft == 1 ? 'day' : 'days'}',
              subtitle: 'Unlocks when your check-in is due.',
            ),
            const SizedBox(height: 12),
          ],
          if (rec.hasIntakeWeightDisagreement) ...[
            CheckInNoticeBanner(
              icon: Icons.warning_amber_rounded,
              color: sc.warning,
              title: 'Intake and weight trend disagree',
              subtitle: rec.intakeWeightDisagreementNotice!,
            ),
            const SizedBox(height: 12),
          ],

          // Calibration Hero Card
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
            decoration: BoxDecoration(
              color: sc.cardSurface,
              borderRadius: AppRadii.lgBorderRadius,
              border: Border.all(color: sc.cardBorder, width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rec.isManualMode ? 'DAILY TARGET (LOCKED)' : 'DAILY TARGET',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: sc.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                if (rec.isManualMode)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '${rec.previousAverageCalories.round()}',
                        style: TextStyle(
                          fontSize: 36,
                          fontWeight: FontWeight.w800,
                          color: sc.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'kcal / day · Locked',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: sc.textSecondary,
                        ),
                      ),
                    ],
                  )
                else
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      Text(
                        '${rec.previousAverageCalories.round()}',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: sc.textMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 18,
                        color: sc.textSecondary,
                      ),
                      Text(
                        '${rec.recommendedAverageCalories.round()} kcal',
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: sc.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (!isZero)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: sc.cardElevated,
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                            border: Border.all(
                              color: sc.cardBorder,
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            '${isIncrease ? '+' : ''}${delta.round()} kcal',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: sc.textPrimary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),

          const SizedBox(height: 14),
          CheckInMathBreakdownCard(
            recommendation: rec,
            useImperial: useImperial,
          ),

          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: sc.cardSurface,
              borderRadius: AppRadii.lgBorderRadius,
              border: Border.all(color: sc.cardBorder, width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.bolt_rounded, size: 18, color: sc.expenditure),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Estimated Expenditure: ${rec.currentExpenditureKcal.round()} kcal',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: sc.expenditure,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  rec.metabolicInsight,
                  style: TextStyle(
                    fontSize: 13,
                    color: sc.textPrimary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),

          if (!rec.isManualMode && rec.availableModifications.isNotEmpty) ...[
            const SizedBox(height: 16),
            CheckInAdaptationsSection(
              modifications: rec.availableModifications,
              isReadOnly: isReadOnlyPreview,
              onToggle: onToggleModification,
            ),
          ],
        ],
      ),
    );
  }
}

/// Step 2 of [CheckinRitualScreen]: 3 proposed weekly challenge slots with
/// inline `Swap` buttons (disabled in Preview mode or when exhausted).
class CheckinRitualStep2View extends StatelessWidget {
  const CheckinRitualStep2View({
    super.key,
    required this.challenges,
    required this.isReadOnlyPreview,
    required this.canSwapSlot,
    required this.onSwapSlot,
  });

  final List<WeeklyChallengeModel> challenges;
  final bool isReadOnlyPreview;
  final bool Function(int slotIndex) canSwapSlot;
  final ValueChanged<int> onSwapSlot;

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;

    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isReadOnlyPreview
                ? 'Proposed challenges for your next check-in.'
                : 'Coach picked 3 challenges for your week. Swap any slot that does not fit.',
            style: TextStyle(
              fontSize: 13,
              color: sc.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          if (challenges.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: sc.cardSurface,
                borderRadius: AppRadii.lgBorderRadius,
                border: Border.all(color: sc.cardBorder, width: 0.8),
              ),
              child: Text(
                'No new challenges proposed for this week.',
                style: TextStyle(fontSize: 13, color: sc.textSecondary),
              ),
            )
          else
            for (var i = 0; i < challenges.length; i++) ...[
              _ChallengeSlotCard(
                slotIndex: i,
                challenge: challenges[i],
                isReadOnlyPreview: isReadOnlyPreview,
                canSwap: !isReadOnlyPreview && canSwapSlot(i),
                onSwap: () => onSwapSlot(i),
              ),
              if (i < challenges.length - 1) const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class _ChallengeSlotCard extends StatelessWidget {
  const _ChallengeSlotCard({
    required this.slotIndex,
    required this.challenge,
    required this.isReadOnlyPreview,
    required this.canSwap,
    required this.onSwap,
  });

  final int slotIndex;
  final WeeklyChallengeModel challenge;
  final bool isReadOnlyPreview;
  final bool canSwap;
  final VoidCallback onSwap;

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    final showNoOptions = !isReadOnlyPreview && !canSwap;

    return Container(
      key: Key('checkin_challenge_slot_$slotIndex'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: sc.cardSurface,
        borderRadius: AppRadii.lgBorderRadius,
        border: Border.all(color: sc.cardBorder, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: challenge.isWildcard ? sc.accentSoft : sc.cardElevated,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: Text(
                  challenge.isWildcard ? 'Wildcard' : 'Focus',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: challenge.isWildcard ? sc.accent : sc.textSecondary,
                  ),
                ),
              ),
              const Spacer(),
              if (!isReadOnlyPreview)
                TextButton.icon(
                  key: Key('checkin_swap_slot_$slotIndex'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    foregroundColor: canSwap ? sc.textPrimary : sc.textMuted,
                  ),
                  onPressed: canSwap ? onSwap : null,
                  icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                  label: Text(
                    showNoOptions ? 'No other options this week' : 'Swap',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            challenge.title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: sc.textPrimary,
            ),
          ),
          if (challenge.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              challenge.description,
              style: TextStyle(
                fontSize: 12,
                color: sc.textSecondary,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Sticky frosted footer for [CheckinRitualScreen] supporting Step 1,
/// Preview lock banner, Manual mode rollover/skip, and Coached accept/keep.
class CheckinRitualFooter extends StatelessWidget {
  const CheckinRitualFooter({
    super.key,
    required this.step,
    required this.recommendation,
    required this.daysLeft,
    required this.isReadOnlyPreview,
    required this.isCommitting,
    required this.onContinueToStep2,
    required this.onAcceptCoached,
    required this.onKeepCurrent,
    required this.onManualRollover,
    required this.onManualSkip,
  });

  final int step;
  final CheckInRecommendationV2 recommendation;
  final int daysLeft;
  final bool isReadOnlyPreview;
  final bool isCommitting;
  final VoidCallback onContinueToStep2;
  final ValueChanged<Offset?> onAcceptCoached;
  final VoidCallback onKeepCurrent;
  final VoidCallback onManualRollover;
  final VoidCallback onManualSkip;

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    return SiqueFrostedChrome(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: SafeArea(
        top: false,
        child: step == 0
            ? SiqueBouncy(
                key: const Key('checkin_continue_step2_btn'),
                scaleDown: 0.97,
                onTap: onContinueToStep2,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 52),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: sc.buttonBackground,
                    borderRadius: AppRadii.pillBorderRadius,
                  ),
                  child: Text(
                    'Continue to Challenges',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: sc.buttonText,
                    ),
                  ),
                ),
              )
            : _buildStep2Footer(sc),
      ),
    );
  }

  Widget _buildStep2Footer(SiqueColors sc) {
    if (isReadOnlyPreview) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: sc.cardElevated,
          borderRadius: AppRadii.lgBorderRadius,
          border: Border.all(color: sc.cardBorder),
        ),
        child: Text(
          'Next check-in unlocks in $daysLeft ${daysLeft == 1 ? 'day' : 'days'}.',
          textAlign: TextAlign.center,
          style: AppTypography.bodySmall.copyWith(
            color: sc.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    if (recommendation.isManualMode) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SiqueBouncy(
            key: const Key('checkin_manual_rollover_btn'),
            scaleDown: 0.97,
            enabled: !isCommitting,
            onTap: isCommitting ? null : onManualRollover,
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: sc.buttonBackground,
                borderRadius: AppRadii.pillBorderRadius,
              ),
              child: Text(
                'Roll Over Weekly Challenges',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: sc.buttonText,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            key: const Key('checkin_manual_skip_btn'),
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: sc.textSecondary,
            ),
            onPressed: isCommitting ? null : onManualSkip,
            child: const Text(
              'Skip This Week',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            'Skip keeps existing challenges and ignores swaps.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: sc.textMuted),
          ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Builder(
          builder: (btnCtx) => SiqueBouncy(
            key: const Key('checkin_accept_btn'),
            scaleDown: 0.97,
            enabled: !isCommitting,
            onTap: isCommitting
                ? null
                : () => onAcceptCoached(
                    SiqueContainerRoute.rectOf(btnCtx)?.center,
                  ),
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: sc.buttonBackground,
                borderRadius: AppRadii.pillBorderRadius,
              ),
              child: Text(
                'Accept & Start Week',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: sc.buttonText,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextButton(
          key: const Key('checkin_keep_current_btn'),
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: sc.textSecondary,
          ),
          onPressed: isCommitting ? null : onKeepCurrent,
          child: const Text(
            'Keep Current Program',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
        Text(
          'Keeps your current targets · starts selected challenges',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: sc.textMuted),
        ),
      ],
    );
  }
}
