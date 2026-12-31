import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:sique/presentation/widgets/sique_celebration.dart';
import 'package:sique/presentation/widgets/sique_motion_primitives.dart';
import 'package:sique/presentation/widgets/sique_rolling_digits.dart';
import 'package:sique/presentation/widgets/sique_snackbar_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/local/app_database.dart';
import '../../domain/algorithms/whole_food_hint_service.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/models/weekly_challenge_model.dart';
import '../providers/app_providers.dart';
import '../providers/ui_query_providers.dart';
import '../theme/extensions/sique_colors.dart';
import '../theme/tokens/app_feedback.dart';
import '../theme/tokens/app_haptics.dart';
import '../theme/tokens/app_motion.dart';
import '../theme/tokens/app_radii.dart';
import '../theme/tokens/app_sounds.dart';
import '../theme/tokens/app_spacing.dart';
import '../theme/tokens/app_typography.dart';
import 'sique_bouncy.dart';
import 'sique_illustrations.dart';
import 'sique_sheet_grabber.dart';
import 'sique_tonal_card.dart';
import 'strategy/strategy_preferences_sheet.dart';
import 'package:sique/presentation/widgets/sique_sheet_helper.dart';
import 'package:sique/presentation/widgets/sique_dialog_helper.dart';

part 'weekly_challenge_ring_tile.dart';
part 'weekly_challenge_detail_card.dart';

/// Exact completed challenge count for the active user, recomputed when
/// the database, account epoch, or active challenge deck changes.
final completedChallengesCountProvider = Provider<int>((ref) {
  ref.watch(userDataEpochProvider);
  ref.watch(weeklyChallengesProvider);
  final db = ref.watch(databaseProvider);
  return db.challengesDao.countCompletedChallenges(userId: db.currentUserId);
});

/// Interactive container displaying active weekly behavioral challenges
/// as an Apple Fitness 3-Ring Progress Strip.
class WeeklyChallengesSection extends ConsumerStatefulWidget {
  const WeeklyChallengesSection({super.key});

  @override
  ConsumerState<WeeklyChallengesSection> createState() =>
      _WeeklyChallengesSectionState();
}

class _WeeklyChallengesSectionState
    extends ConsumerState<WeeklyChallengesSection> {
  int _selectedIndex = 0;
  String? _prevDeckKey;
  bool? _prevAllCompleted;
  int _confettiSeed = 0;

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

  void _openDetailSheet(
    BuildContext context,
    WeeklyChallengeModel initial,
    List<WeeklyChallengeModel> currentDeck,
  ) {
    final slotIsWildcard = initial.isWildcard;
    final initialId = initial.id;
    final sameSlotList = currentDeck
        .where((c) => c.isWildcard == slotIsWildcard)
        .toList();
    final initialOrdinal = sameSlotList.indexWhere((c) => c.id == initialId);
    final initialSlotCount = sameSlotList.length;

    showSiqueSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) {
        return Consumer(
          builder: (sheetCtx, sheetRef, __) {
            final sc = sheetCtx.sc;
            final currentList = sheetRef.watch(weeklyChallengesProvider);
            WeeklyChallengeModel? live;
            for (final c in currentList) {
              if (c.id == initialId) {
                live = c;
                break;
              }
            }
            if (live == null) {
              final candidates = currentList
                  .where((c) => c.isWildcard == slotIsWildcard)
                  .toList();
              if (initialOrdinal >= 0 &&
                  candidates.length == initialSlotCount &&
                  initialOrdinal < candidates.length) {
                live = candidates[initialOrdinal];
              }
            }
            if (live == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (sheetCtx.mounted && Navigator.of(sheetCtx).canPop()) {
                  Navigator.of(sheetCtx).pop();
                }
              });
              return const SizedBox.shrink();
            }
            return ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: sc.cardSurface,
                  border: Border(
                    top: BorderSide(color: sc.cardBorder, width: 1.0),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SiqueSheetGrabber(
                          margin: EdgeInsets.only(bottom: 12),
                        ),
                        WeeklyChallengeCard(
                          challenge: live,
                          embedded: true,
                          key: Key('weekly_challenge_${live.id}'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    final challenges = ref.watch(weeklyChallengesProvider);

    if (challenges.isEmpty) {
      _prevDeckKey = null;
      _prevAllCompleted = null;
      return const SizedBox.shrink();
    }

    final visible = challenges.take(3).toList();
    final deckKey = visible.map((c) => c.id).join('|');
    final allCompleted =
        visible.length == 3 &&
        visible.every(
          (c) => c.targetValue > 0 && c.currentValue >= c.targetValue,
        );
    final isVisibleTab = TickerMode.valuesOf(context).enabled;
    if (isVisibleTab &&
        _prevDeckKey == deckKey &&
        _prevAllCompleted == false &&
        allCompleted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          AppFeedback.playPair(
            haptic: SiqueHaptic.milestoneBloom,
            sound: SiqueSound.milestone,
          );
          setState(() => _confettiSeed++);
        }
      });
    }
    _prevDeckKey = deckKey;
    _prevAllCompleted = allCompleted;
    final safeIdx = _selectedIndex.clamp(0, visible.length - 1);
    final selected = visible[safeIdx];
    final completedCount = visible
        .where(
          (c) =>
              c.status == ChallengeStatus.completed ||
              (c.targetValue.round() > 0 &&
                  c.currentValue.round() >= c.targetValue.round()),
        )
        .length;
    final completedHistoryCount = ref.watch(completedChallengesCountProvider);
    final trophySemantics = completedHistoryCount == 1
        ? '1 past challenge completed'
        : '$completedHistoryCount past challenges completed';

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        SiqueTonalCard(
          borderRadius: AppRadii.cardLarge,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header: "Weekly Challenges" left + Trophy count + aggregate progress right
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    flex: 3,
                    child: Row(
                      children: [
                        Flexible(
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
                        if (completedHistoryCount > 0) ...[
                          const SizedBox(width: 8),
                          Semantics(
                            label: trophySemantics,
                            excludeSemantics: true,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: sc.cardElevated,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: sc.cardBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.emoji_events_rounded,
                                    size: 12,
                                    color: sc.accent,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    '$completedHistoryCount',
                                    style: AppTypography.labelSmall.copyWith(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: sc.textPrimary,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    flex: 2,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        '$completedCount / ${visible.length} complete',
                        maxLines: 1,
                        style: AppTypography.numericSmall.copyWith(
                          fontWeight: FontWeight.w700,
                          color: sc.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),

              // 3 Circular Progress Rings side-by-side
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (int i = 0; i < visible.length; i++)
                    Expanded(
                      child: _ChallengeRingTile(
                        key: ValueKey('ring_${visible[i].id}'),
                        index: i,
                        challenge: visible[i],
                        color: _ringColor(sc, visible[i]),
                        icon: _ringIcon(visible[i]),
                        isSelected: i == safeIdx,
                        onTap: () {
                          AppHaptics.selectionClick();
                          setState(() => _selectedIndex = i);
                        },
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),

              // Tappable detail row directly below
              SiqueBouncy(
                semanticLabel:
                    '${selected.title}, ${selected.currentValue.round()} of ${selected.targetValue.round()} days, view food hints',
                onTap: () => _openDetailSheet(context, selected, visible),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: sc.cardElevated,
                    borderRadius: AppRadii.mdBorderRadius,
                    border: Border.all(color: sc.cardBorder),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : AppMotion.fast,
                          layoutBuilder: (currentChild, previousChildren) =>
                              Stack(
                                alignment: Alignment.centerLeft,
                                children: [
                                  ...previousChildren,
                                  if (currentChild != null) currentChild,
                                ],
                              ),
                          transitionBuilder: (child, animation) {
                            final curved = CurvedAnimation(
                              parent: animation,
                              curve: AppMotion.easeOut,
                            );
                            return FadeTransition(
                              opacity: curved,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0.04, 0.0),
                                  end: Offset.zero,
                                ).animate(curved),
                                child: child,
                              ),
                            );
                          },
                          child: Column(
                            key: ValueKey(selected.id),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                selected.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.bodySmall.copyWith(
                                  color: sc.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${selected.currentValue.round()} of ${selected.targetValue.round()} ${selected.unit} · Tap for food hints',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.labelSmall.copyWith(
                                  color: sc.textSecondary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: sc.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_confettiSeed > 0)
          Positioned(
            top: -12,
            child: SiqueCelebrationConfetti(
              key: ValueKey('weekly_challenge_confetti_$_confettiSeed'),
            ),
          ),
      ],
    );
  }
}
