import 'package:flutter/material.dart';
import 'package:sique/presentation/screens/onboarding/auth_gate_screen.dart';
import 'package:sique/presentation/screens/onboarding/onboarding_flow_screen.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/onboarding/welcome_metabolic_hero.dart';
import 'package:sique/presentation/widgets/sique_bouncy.dart';
import 'package:sique/presentation/widgets/sique_page_route.dart';

/// Full-bleed Motion-Killer Welcome Screen introducing Sique's philosophy.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final canvasBg = isLight
        ? const Color(0xFFF7F7F9)
        : const Color(0xFF000000);
    final ctaBg = isLight ? const Color(0xFF111114) : const Color(0xFFF4F2EE);
    final ctaFg = isLight ? const Color(0xFFF7F7F9) : const Color(0xFF111114);

    final primaryCta = Semantics(
      button: true,
      label: 'Build my strategy — 2 minutes',
      child: SiqueBouncy(
        key: const Key('welcome_configure_strategy_btn'),
        onTap: () {
          Navigator.of(context).push(
            SiquePageRoute<void>.push(
              builder: (_) => const OnboardingFlowScreen(),
            ),
          );
        },
        child: Container(
          width: double.infinity,
          height: 58,
          decoration: BoxDecoration(
            color: ctaBg,
            borderRadius: BorderRadius.circular(AppRadii.pill),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Build my strategy — 2 min',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: ctaFg,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.arrow_forward_rounded, color: ctaFg, size: 19),
              ],
            ),
          ),
        ),
      ),
    );

    return Scaffold(
      backgroundColor: canvasBg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Full-bleed edge-to-edge shader stage + editorial copy
          const Positioned.fill(bottom: 132, child: WelcomeMetabolicHero()),

          // Quiet editorial top wordmark floating over pure canvas
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 14,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'SIQUE',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 3.2,
                        color: context.sc.textPrimary.withValues(alpha: 0.9),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFF375F),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Floating bottom pill CTA + subtle sign-in link
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    primaryCta,
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          SiquePageRoute<void>.push(
                            builder: (_) => const AuthGateScreen(),
                          ),
                        );
                      },
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                      child: Text(
                        'Already have an account? Sign in',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: context.sc.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
