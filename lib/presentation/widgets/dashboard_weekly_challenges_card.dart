import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/sique_bouncy.dart';
import 'package:sique/presentation/widgets/sique_tonal_card.dart';

/// Compact Dashboard card surfacing active weekly challenges with 3 mini rings.
///
/// Tapping navigates directly to the Strategy tab where full food hints and
/// challenge details live.
class DashboardWeeklyChallengesCard extends ConsumerWidget {
  const DashboardWeeklyChallengesCard({super.key, this.onTap});

  final VoidCallback? onTap;

  Color _ringColor(SiqueColors sc, WeeklyChallengeModel c) {
    if (c.isWildcard) return sc.textPrimary;
    switch (c.type) {
      case ChallengeType.proteinAnchor:
      case ChallengeType.proteinVolume:
        return sc.accent;
      case ChallengeType.fiberBuilder:
        return sc.accentStrong;
      default:
        return sc.textSecondary;
    }
  }

  IconData _ringIcon(WeeklyChallengeModel c) {
    if (c.isWildcard) return Icons.bolt_rounded;
    switch (c.type) {
      case ChallengeType.proteinAnchor:
      case ChallengeType.proteinVolume:
        return Icons.fitness_center_rounded;
      case ChallengeType.fiberBuilder:
        return Icons.grass_rounded;
      default:
        return Icons.emoji_events_rounded;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final challenges = ref.watch(weeklyChallengesProvider);
    if (challenges.isEmpty) return const SizedBox.shrink();

    final sc = context.sc;
    final visible = challenges.take(3).toList();
    final completedCount = visible
        .where(
          (c) =>
              c.status == ChallengeStatus.completed ||
              (c.targetValue.round() > 0 &&
                  c.currentValue.round() >= c.targetValue.round()),
        )
        .length;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      button: onTap != null,
      label:
          'Weekly Challenges, $completedCount of ${visible.length} complete. Tap to open Strategy.',
      child: SiqueBouncy(
        key: const Key('dashboard_weekly_challenges_card'),
        scaleDown: 0.985,
        onTap: onTap,
        child: SiqueTonalCard(
          borderRadius: AppRadii.cardLarge,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Weekly Challenges',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.titleSmall.copyWith(
                        fontWeight: FontWeight.w700,
                        color: sc.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: sc.cardElevated,
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      border: Border.all(color: sc.cardBorder, width: 0.8),
                    ),
                    child: Text(
                      '$completedCount / ${visible.length}',
                      style: AppTypography.numericSmall.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: sc.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: sc.textSecondary,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final challenge in visible)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: _MiniChallengeRing(
                          challenge: challenge,
                          color: _ringColor(sc, challenge),
                          icon: _ringIcon(challenge),
                          disableAnimations: disableAnimations,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniChallengeRing extends StatelessWidget {
  const _MiniChallengeRing({
    required this.challenge,
    required this.color,
    required this.icon,
    required this.disableAnimations,
  });

  final WeeklyChallengeModel challenge;
  final Color color;
  final IconData icon;
  final bool disableAnimations;

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    final target = challenge.targetValue > 0 ? challenge.targetValue : 1.0;
    final progress = (challenge.currentValue / target).clamp(0.0, 1.0);
    final isDone =
        challenge.status == ChallengeStatus.completed || progress >= 1.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 44,
          height: 44,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(
              begin: disableAnimations ? progress : 0.0,
              end: progress,
            ),
            duration: disableAnimations ? Duration.zero : AppMotion.normal,
            curve: AppMotion.easeOut,
            builder: (context, value, _) {
              return CustomPaint(
                painter: _MiniRingPainter(
                  progress: value,
                  trackColor: sc.cardBorder.withValues(alpha: 0.7),
                  fillColor: isDone ? sc.accentStrong : color,
                ),
                child: Center(
                  child: Icon(
                    isDone ? Icons.check_rounded : icon,
                    size: 17,
                    color: isDone ? sc.accentStrong : color,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${challenge.currentValue.round()}/${challenge.targetValue.round()}',
          style: AppTypography.numericSmall.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: sc.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          challenge.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppTypography.labelSmall.copyWith(
            fontSize: 11,
            height: 1.2,
            color: sc.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _MiniRingPainter extends CustomPainter {
  const _MiniRingPainter({
    required this.progress,
    required this.trackColor,
    required this.fillColor,
  });

  final double progress;
  final Color trackColor;
  final Color fillColor;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 3.5;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = trackColor;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0.001) return;
    final fillPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = fillColor;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 2 * progress.clamp(0.0, 1.0),
      false,
      fillPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _MiniRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.fillColor != fillColor;
  }
}
