import 'package:flutter/material.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/sique_bouncy.dart';

/// Shared Sique editorial scaffold for single-question onboarding steps.
///
/// Renders on a pure OLED `#000000` (Dark) or studio alabaster `#F7F7F9` (Light)
/// canvas with generous negative space, crisp 30sp display headline, optional
/// muted helper line, open content area, and a sleek floating pill CTA.
class OnboardingStepScaffold extends StatelessWidget {
  const OnboardingStepScaffold({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
    required this.ctaLabel,
    required this.onContinue,
    this.onContinueWithOrigin,
    this.ctaKey,
    this.canContinue = true,
    this.footerExtra,
    this.scrollBody = false,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final String ctaLabel;
  final VoidCallback onContinue;
  final ValueChanged<Offset?>? onContinueWithOrigin;
  final Key? ctaKey;
  final bool canContinue;
  final Widget? footerExtra;
  final bool scrollBody;

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final ctaBg = context.sc.buttonBackground;
    final ctaFg = context.sc.buttonText;
    final disabledBg = isLight
        ? const Color(0xFFE6E6EC)
        : const Color(0xFF1C1C21);
    final disabledFg = isLight
        ? const Color(0xFF8C8C94)
        : const Color(0xFF5A5A62);

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 18),
        Text(
          title,
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w600,
            height: 1.12,
            letterSpacing: -0.9,
            color: context.sc.textPrimary,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 10),
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w400,
              height: 1.38,
              color: context.sc.textSecondary,
            ),
          ),
        ],
      ],
    );

    final bodyContent = scrollBody
        ? SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                header,
                const SizedBox(height: 28),
                child,
                const SizedBox(height: 20),
              ],
            ),
          )
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                header,
                Expanded(child: child),
              ],
            ),
          );

    return Column(
      children: [
        Expanded(child: bodyContent),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (footerExtra != null) ...[
                  footerExtra!,
                  const SizedBox(height: 12),
                ],
                Builder(
                  builder: (btnCtx) {
                    return Semantics(
                      container: true,
                      excludeSemantics: true,
                      button: true,
                      enabled: canContinue,
                      label: ctaLabel,
                      child: SiqueBouncy(
                        key: ctaKey,
                        enabled: canContinue,
                        onTap: canContinue
                            ? () {
                                final cb = onContinueWithOrigin;
                                if (cb != null) {
                                  final box =
                                      btnCtx.findRenderObject() as RenderBox?;
                                  final origin = box?.localToGlobal(
                                    box.size.center(Offset.zero),
                                  );
                                  cb(origin);
                                } else {
                                  onContinue();
                                }
                              }
                            : null,
                        child: AnimatedContainer(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : AppMotion.fast,
                          curve: AppMotion.kowalskiEaseOut,
                          width: double.infinity,
                          height: 56,
                          decoration: BoxDecoration(
                            color: canContinue ? ctaBg : disabledBg,
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                          ),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              ctaLabel,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                                color: canContinue ? ctaFg : disabledFg,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Hairline tonal selection card for Swiss single-question onboarding steps.
class OnboardingChoiceTile extends StatelessWidget {
  const OnboardingChoiceTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required this.isSelected,
    required this.onTap,
    this.accentColor,
    this.compact = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool isSelected;
  final VoidCallback onTap;
  final Color? accentColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final accent = accentColor ?? context.sc.accent;
    final disable = MediaQuery.disableAnimationsOf(context);
    final unselectedBorder = isLight
        ? const Color(0xFFE4E4EA)
        : const Color(0xFF1F1F26);
    final unselectedBg = isLight
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF0E0E12);

    return Semantics(
      button: true,
      selected: isSelected,
      label: subtitle == null ? title : '$title. $subtitle',
      excludeSemantics: true,
      child: SiqueBouncy(
        scaleDown: 0.98,
        haptic: SiqueHaptic.selection,
        onTap: onTap,
        child: AnimatedContainer(
          duration: disable ? Duration.zero : AppMotion.fast,
          curve: AppMotion.kowalskiEaseOut,
          constraints: BoxConstraints(minHeight: compact ? 52 : 68),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 14 : 18,
            vertical: compact ? 12 : 16,
          ),
          decoration: BoxDecoration(
            color: isSelected ? accent.withValues(alpha: 0.10) : unselectedBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isSelected ? accent : unselectedBorder,
              width: isSelected ? 1.3 : 0.9,
            ),
          ),
          child: Row(
            children: [
              if (leading != null) ...[
                leading!,
                SizedBox(width: compact ? 10 : 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: compact ? 14.5 : 16.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: isSelected ? accent : context.sc.textPrimary,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: compact ? 12 : 13.5,
                          height: 1.3,
                          color: context.sc.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              AnimatedContainer(
                duration: disable ? Duration.zero : AppMotion.fast,
                curve: AppMotion.kowalskiEaseOut,
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isSelected ? accent : Colors.transparent,
                  border: Border.all(
                    color: isSelected ? accent : unselectedBorder,
                    width: isSelected ? 0 : 1.4,
                  ),
                ),
                child: isSelected
                    ? Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: _wcagForeground(accent),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Color _wcagForeground(Color bg) {
  final lum = bg.computeLuminance();
  final contrastWhite = 1.05 / (lum + 0.05);
  final contrastBlack = (lum + 0.05) / 0.05;
  return contrastWhite >= contrastBlack ? Colors.white : Colors.black;
}

/// Minimal pill unit toggle (`cm / ft·in` or `kg / lb`).
class OnboardingUnitToggle extends StatelessWidget {
  const OnboardingUnitToggle({
    super.key,
    required this.firstLabel,
    required this.secondLabel,
    required this.isFirstSelected,
    required this.onSelectFirst,
    required this.onSelectSecond,
    this.firstKey,
    this.secondKey,
  });

  final String firstLabel;
  final String secondLabel;
  final bool isFirstSelected;
  final VoidCallback onSelectFirst;
  final VoidCallback onSelectSecond;
  final Key? firstKey;
  final Key? secondKey;

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final trackBg = isLight ? const Color(0xFFECECF1) : const Color(0xFF141418);
    final activeBg = context.sc.buttonBackground;
    final activeFg = context.sc.buttonText;
    final disable = MediaQuery.disableAnimationsOf(context);

    Widget buildSeg({
      required Key? key,
      required String label,
      required bool active,
      required VoidCallback onTap,
    }) {
      return Semantics(
        button: true,
        selected: active,
        label: label,
        child: GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: () {
            AppHaptics.selectionClick();
            onTap();
          },
          child: AnimatedContainer(
            duration: disable ? Duration.zero : AppMotion.fast,
            curve: AppMotion.kowalskiEaseOut,
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: active ? activeBg : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadii.pill),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: active ? activeFg : context.sc.textSecondary,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          buildSeg(
            key: firstKey,
            label: firstLabel,
            active: isFirstSelected,
            onTap: onSelectFirst,
          ),
          buildSeg(
            key: secondKey,
            label: secondLabel,
            active: !isFirstSelected,
            onTap: onSelectSecond,
          ),
        ],
      ),
    );
  }
}
