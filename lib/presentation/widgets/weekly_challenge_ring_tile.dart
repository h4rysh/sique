part of 'weekly_challenge_card.dart';

class _ChallengeRingTile extends StatelessWidget {
  const _ChallengeRingTile({
    super.key,
    required this.index,
    required this.challenge,
    required this.color,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final int index;
  final WeeklyChallengeModel challenge;
  final Color color;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    final progress = challenge.targetValue.round() > 0
        ? (challenge.currentValue.round() / challenge.targetValue.round())
              .clamp(0.0, 1.0)
        : 0.0;

    final done = challenge.currentValue.round();
    final target = challenge.targetValue.round();
    return Semantics(
      button: true,
      selected: isSelected,
      excludeSemantics: true,
      label: '${challenge.title}: $done of $target days completed',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? color.withValues(alpha: 0.10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 68,
                height: 68,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(
                        begin: MediaQuery.disableAnimationsOf(context)
                            ? progress
                            : 0.0,
                        end: progress,
                      ),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : AppMotion.ringFill +
                                Duration(milliseconds: index * 45),
                      curve: AppMotion.easeOut,
                      builder: (context, animatedProgress, _) {
                        return RepaintBoundary(
                          child: CustomPaint(
                            size: const Size(68, 68),
                            painter: _FitnessRingPainter(
                              progress: animatedProgress.clamp(0.0, 1.0),
                              trackColor: sc.cardElevated,
                              progressColor: isSelected
                                  ? color
                                  : color.withValues(alpha: 0.72),
                              sheenColor: sc.cardSurface.withValues(
                                alpha: 0.45,
                              ),
                              isDark:
                                  Theme.of(context).brightness ==
                                  Brightness.dark,
                            ),
                          ),
                        );
                      },
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (done >= target && target > 0)
                          SiqueAnimatedCheckmark(
                            size: 18,
                            color: color,
                            strokeWidth: 2.3,
                          )
                        else
                          Icon(icon, size: 16, color: color),
                        const SizedBox(height: 1),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: SiqueRollingDigits(
                              text: '$done/$target',
                              numericValue: done.toDouble(),
                              style: AppTypography.numericCaption.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: sc.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                challenge.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppTypography.labelSmall.copyWith(
                  height: 1.2,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected ? sc.textPrimary : sc.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              AnimatedScale(
                scale: isSelected ? 1.0 : 0.0,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : AppMotion.fast,
                curve: AppMotion.stitchSpring,
                child: AnimatedOpacity(
                  opacity: isSelected ? 1.0 : 0.0,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : AppMotion.micro,
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FitnessRingPainter extends CustomPainter {
  const _FitnessRingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
    required this.sheenColor,
    required this.isDark,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;
  final Color sheenColor;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 6.5;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth) / 2;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final progressPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);

    if (progress > 0) {
      final arcRect = Rect.fromCircle(center: center, radius: radius);
      const startAngle = -1.5707963267948966; // -pi / 2
      const fullSweep = 6.283185307179586; // 2 * pi
      canvas.drawArc(
        arcRect,
        startAngle,
        fullSweep * progress,
        false,
        progressPaint,
      );

      // Crisp leading tip highlight dot while sweeping toward completion.
      if (progress > 0.04 && progress < 0.999) {
        final tipAngle = startAngle + fullSweep * progress;
        final tipOffset = Offset(
          center.dx + math.cos(tipAngle) * radius,
          center.dy + math.sin(tipAngle) * radius,
        );
        canvas.drawCircle(
          tipOffset,
          strokeWidth * 0.65,
          Paint()..color = progressColor.withValues(alpha: 0.25),
        );
        canvas.drawCircle(
          tipOffset,
          strokeWidth * 0.25,
          Paint()
            ..color = isDark
                ? Colors.white.withValues(alpha: 0.9)
                : progressColor.withValues(alpha: 0.95),
        );
      }

      // Flat stroke-sheen sweep when ring reaches completion (no glow / blur).
      if (progress >= 0.999) {
        final sheenPaint = Paint()
          ..color = sheenColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round;
        canvas.drawArc(
          arcRect,
          startAngle + fullSweep * 0.08,
          fullSweep * 0.24,
          false,
          sheenPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_FitnessRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.progressColor != progressColor ||
      oldDelegate.sheenColor != sheenColor ||
      oldDelegate.isDark != isDark;
}
