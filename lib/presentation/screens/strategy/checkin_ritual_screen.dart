import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sique/domain/algorithms/challenge_catalog_definitions.dart';
import 'package:sique/domain/algorithms/challenge_generation_service.dart';
import 'package:sique/domain/algorithms/coaching_engine.dart';
import 'package:sique/domain/models/check_in_v2_models.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/providers/challenge_slot_replacer.dart';
import 'package:sique/presentation/screens/strategy/checkin_ritual_steps.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/sique_lottie.dart';
import 'package:sique/presentation/widgets/sique_snackbar_helper.dart';
import 'package:sique/presentation/widgets/sique_status_reveal.dart';
import 'package:sique/presentation/widgets/sique_theme_wipe.dart';

/// Full-screen 2-step guided weekly check-in ritual.
///
/// Step 1: Week in review, target calibration (or `Locked` in Manual mode),
/// disagreement guard, math breakdown, and existing binary adaptation
/// `FilterChip`s (zero sliders).
///
/// Step 2: 3 coach-recommended weekly challenges with inline slot swapping
/// (lazy pool computation memoized by `(proteinTargetG, dailyCalorieTargetKcal)`,
/// `signalGroup` & `templateId` diversity, and unique-ID collision guarding),
/// plus commit/skip CTAs with a shared `_isCommitting` guard and frozen tenant
/// safety.
class CheckinRitualScreen extends ConsumerStatefulWidget {
  const CheckinRitualScreen({
    super.key,
    this.recommendation,
    this.recommendationV2,
  });

  final CheckInRecommendation? recommendation;
  final CheckInRecommendationV2? recommendationV2;

  @override
  ConsumerState<CheckinRitualScreen> createState() =>
      _CheckinRitualScreenState();
}

class _CheckinRitualScreenState extends ConsumerState<CheckinRitualScreen> {
  late CheckInRecommendationV2 _frozenRec;
  late final String _frozenUserId;
  late final DateTime _frozenWeekStart;
  late List<WeeklyChallengeModel> _selectedChallenges;

  int _step = 0;
  bool _isCommitting = false;

  // Lazy Step 2 swap pool memoized by (proteinTargetG, dailyCalorieTargetKcal)
  (double, double?)? _poolMemoKey;
  AdaptiveChallengePoolV2? _swapPool;
  final Map<String, String> _signalGroupByTemplateId = {
    for (final spec in ChallengeCatalogDefinitions.all)
      spec.id: spec.signalGroup,
  };
  final Map<int, int> _slotCursor = {};

  @override
  void initState() {
    super.initState();
    _frozenRec =
        widget.recommendationV2 ?? ref.read(checkInRecommendationV2Provider);
    final db = ref.read(databaseProvider);
    _frozenUserId = db.currentUserId;
    final now = ref.read(clockProvider)();
    _frozenWeekStart = DateTime(now.year, now.month, now.day);
    _selectedChallenges = List<WeeklyChallengeModel>.of(
      _frozenRec.proposedChallenges,
    );
  }

  bool get _isReadOnlyPreview =>
      widget.recommendation == null && !_frozenRec.isDue;

  double _currentProteinTargetG() {
    final profile = _frozenRec.suggestedProfile;
    final target =
        profile.proteinPreference.gramsPerKg * profile.proteinReferenceWeightKg;
    return target > 0 ? target : 150.0;
  }

  double? _currentDailyCalorieTargetKcal() =>
      _frozenRec.recommendedAverageCalories > 0
      ? _frozenRec.recommendedAverageCalories
      : null;

  void _ensureSwapPoolLoaded() {
    if (_isReadOnlyPreview) return;
    final proteinTargetG = _currentProteinTargetG();
    final calorieTargetKcal = _currentDailyCalorieTargetKcal();
    final key = (proteinTargetG, calorieTargetKcal);
    if (_swapPool != null && _poolMemoKey == key) return;

    final db = ref.read(databaseProvider);
    final profile = _frozenRec.suggestedProfile;
    final program = _frozenRec.suggestedProgram;
    final pool = db.generateAdaptiveChallengePoolV2(
      weekStart: _frozenWeekStart,
      userId: _frozenUserId,
      proteinTargetG: proteinTargetG,
      dailyCalorieTargetKcal: calorieTargetKcal,
      goalType: profile.goalType,
      dietType: profile.dietType,
      allergies: profile.allergies,
      plannedWorkoutDays: program.workoutDays.length,
      excludedTemplateIds: const {},
    );

    for (final entry in pool.gapCandidates) {
      final tid = entry.challenge.templateId;
      if (tid != null) _signalGroupByTemplateId[tid] = entry.signalGroup;
    }
    for (final entry in pool.wildcardCandidates) {
      final tid = entry.challenge.templateId;
      if (tid != null) _signalGroupByTemplateId[tid] = entry.signalGroup;
    }

    // Re-match active slots by templateId so user swaps keep updated target copy.
    final refreshedByTemplate = <String, WeeklyChallengeModel>{
      for (final e in pool.gapCandidates)
        if (e.challenge.templateId != null)
          e.challenge.templateId!: e.challenge,
      for (final e in pool.wildcardCandidates)
        if (e.challenge.templateId != null)
          e.challenge.templateId!: e.challenge,
    };

    final updated = List<WeeklyChallengeModel>.of(_selectedChallenges);
    final usedIds = <String>{};
    final now = ref.read(clockProvider)();
    for (var i = 0; i < updated.length; i++) {
      final existing = updated[i];
      final tid = existing.templateId;
      final refreshed = tid != null ? refreshedByTemplate[tid] : null;
      if (refreshed != null) {
        final uniqueId = ChallengeSlotReplacer.ensureUniqueChallengeId(
          db,
          _frozenUserId,
          refreshed.id,
          now,
          inMemoryUsedIds: usedIds,
        );
        final next = uniqueId == refreshed.id
            ? refreshed
            : refreshed.copyWith(id: uniqueId);
        updated[i] = next;
        usedIds.add(next.id);
      } else {
        usedIds.add(existing.id);
      }
    }

    _poolMemoKey = key;
    _swapPool = pool;
    _selectedChallenges = updated;
    _frozenRec = _frozenRec.withProposedChallenges(updated);
  }

  List<({WeeklyChallengeModel challenge, String signalGroup})>
  _eligibleAlternativesForSlot(int slotIndex) {
    final pool = _swapPool;
    if (pool == null ||
        slotIndex < 0 ||
        slotIndex >= _selectedChallenges.length) {
      return const [];
    }
    final current = _selectedChallenges[slotIndex];
    final occupiedTemplateIds = <String>{};
    final occupiedSignalGroups = <String>{};
    for (var j = 0; j < _selectedChallenges.length; j++) {
      if (j == slotIndex) continue;
      final tid = _selectedChallenges[j].templateId;
      if (tid != null) {
        occupiedTemplateIds.add(tid);
        final sg = _signalGroupByTemplateId[tid];
        if (sg != null && sg.isNotEmpty) {
          occupiedSignalGroups.add(sg);
        }
      }
    }

    bool canUse(({WeeklyChallengeModel challenge, String signalGroup}) item) {
      final tid = item.challenge.templateId;
      if (tid == null || tid == current.templateId) return false;
      if (occupiedTemplateIds.contains(tid)) return false;
      if (item.signalGroup.isNotEmpty &&
          occupiedSignalGroups.contains(item.signalGroup)) {
        return false;
      }
      return true;
    }

    final primary = current.isWildcard
        ? pool.wildcardCandidates
        : pool.gapCandidates;
    final filtered = primary.where(canUse).toList(growable: false);
    if (filtered.isNotEmpty) return filtered;
    if (current.isWildcard) {
      return pool.gapCandidates.where(canUse).toList(growable: false);
    }
    return const [];
  }

  void _swapSlot(int slotIndex) {
    if (_isReadOnlyPreview || _isCommitting) return;
    final alternatives = _eligibleAlternativesForSlot(slotIndex);
    if (alternatives.isEmpty) return;

    AppHaptics.selectionClick();
    final cursor = (_slotCursor[slotIndex] ?? 0) % alternatives.length;
    final picked = alternatives[cursor].challenge;
    _slotCursor[slotIndex] = (cursor + 1) % alternatives.length;

    final db = ref.read(databaseProvider);
    final now = ref.read(clockProvider)();
    final otherIds = <String>{
      for (var j = 0; j < _selectedChallenges.length; j++)
        if (j != slotIndex) _selectedChallenges[j].id,
    };
    final uniqueId = ChallengeSlotReplacer.ensureUniqueChallengeId(
      db,
      _frozenUserId,
      picked.id,
      now,
      inMemoryUsedIds: otherIds,
    );
    final finalChallenge = uniqueId == picked.id
        ? picked
        : picked.copyWith(id: uniqueId);

    setState(() {
      _selectedChallenges = [
        for (var j = 0; j < _selectedChallenges.length; j++)
          if (j == slotIndex) finalChallenge else _selectedChallenges[j],
      ];
      _frozenRec = _frozenRec.withProposedChallenges(_selectedChallenges);
    });
  }

  bool _ensureSameTenantOrAbort() {
    final currentUserId = ref.read(databaseProvider).currentUserId;
    if (currentUserId != _frozenUserId) {
      if (mounted) Navigator.of(context).pop();
      return false;
    }
    return true;
  }

  void _commitAction({
    required VoidCallback apply,
    required String snackMessage,
    bool celebrate = false,
    Offset? origin,
  }) {
    if (_isCommitting) return;
    if (!_ensureSameTenantOrAbort()) return;

    setState(() => _isCommitting = true);
    final navigator = Navigator.of(context, rootNavigator: true);
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final wipeHost = celebrate ? SiqueThemeWipeHost.maybeOf(context) : null;

    if (celebrate && wipeHost != null && !disableAnimations) {
      final center =
          origin ??
          Offset(
            MediaQuery.sizeOf(context).width / 2,
            MediaQuery.sizeOf(context).height - 80,
          );
      wipeHost.triggerReveal(
        origin: center,
        duration: const Duration(milliseconds: 520),
        onAnimationStart: () => AppFeedback.playPair(
          haptic: SiqueHaptic.milestoneBloom,
          sound: SiqueSound.milestone,
        ),
        onCommit: () {
          apply();
          if (mounted) navigator.pop();
        },
        onComplete: () {
          if (navigator.context.mounted) {
            showSiqueSnackBar(
              navigator.context,
              snackMessage,
              aboveDock: true,
              overlay: overlay,
            );
          }
        },
      );
      return;
    }

    if (celebrate) {
      AppHaptics.milestoneBloom();
      AppSounds.milestone();
    } else {
      AppHaptics.lightImpact();
    }
    apply();
    if (mounted) navigator.pop();
    if (navigator.context.mounted) {
      showSiqueSnackBar(
        navigator.context,
        snackMessage,
        aboveDock: true,
        overlay: overlay,
      );
    }
  }

  void _goToStep2() {
    AppHaptics.selectionClick();
    _ensureSwapPoolLoaded();
    setState(() => _step = 1);
  }

  void _goToStep1() {
    AppHaptics.selectionClick();
    setState(() => _step = 0);
  }

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    final rec = _frozenRec;
    final useImperial = ref.watch(useImperialUnitsProvider);
    final daysLeft = rec.daysUntilNextCheckIn;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step == 1) {
          _goToStep1();
        }
      },
      child: Scaffold(
        backgroundColor: sc.background,
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(sc),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: disableAnimations
                          ? Duration.zero
                          : AppMotion.normal,
                      switchInCurve: AppMotion.kowalskiEaseOut,
                      switchOutCurve: AppMotion.easeOut,
                      layoutBuilder: (currentChild, previousChildren) => Stack(
                        alignment: Alignment.topCenter,
                        children: [
                          ...previousChildren,
                          if (currentChild != null) currentChild,
                        ],
                      ),
                      child: _step == 0
                          ? CheckinRitualStep1View(
                              key: const ValueKey('checkin_step_1'),
                              recommendation: rec,
                              useImperial: useImperial,
                              isReadOnlyPreview: _isReadOnlyPreview,
                              onToggleModification: (kind) {
                                setState(() {
                                  _frozenRec = _frozenRec.toggleModification(
                                    kind,
                                  );
                                });
                              },
                            )
                          : CheckinRitualStep2View(
                              key: const ValueKey('checkin_step_2'),
                              challenges: _selectedChallenges,
                              isReadOnlyPreview: _isReadOnlyPreview,
                              canSwapSlot: (i) =>
                                  _eligibleAlternativesForSlot(i).isNotEmpty,
                              onSwapSlot: _swapSlot,
                            ),
                    ),
                  ),
                  CheckinRitualFooter(
                    step: _step,
                    recommendation: rec,
                    daysLeft: daysLeft,
                    isReadOnlyPreview: _isReadOnlyPreview,
                    isCommitting: _isCommitting,
                    onContinueToStep2: _goToStep2,
                    onAcceptCoached: (origin) => _commitAction(
                      celebrate: true,
                      origin: origin,
                      apply: () => ref
                          .read(weeklyMacroProgramProvider.notifier)
                          .applyCheckInV2(_frozenRec),
                      snackMessage: 'Weekly targets and challenges updated!',
                    ),
                    onKeepCurrent: () => _commitAction(
                      apply: () => ref
                          .read(weeklyMacroProgramProvider.notifier)
                          .declineCheckInV2(_frozenRec),
                      snackMessage:
                          'Kept current targets and started selected challenges.',
                    ),
                    onManualRollover: () => _commitAction(
                      celebrate: true,
                      apply: () => ref
                          .read(weeklyMacroProgramProvider.notifier)
                          .rolloverManualChallengesCheckIn(_frozenRec),
                      snackMessage: 'Weekly challenges rolled over!',
                    ),
                    onManualSkip: () => _commitAction(
                      apply: () => ref
                          .read(weeklyMacroProgramProvider.notifier)
                          .skipManualChallengesCheckIn(_frozenRec),
                      snackMessage: 'Skipped this week’s check-in.',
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

  Widget _buildHeader(SiqueColors sc) {
    final isStep2 = _step == 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
      child: Row(
        children: [
          IconButton(
            key: const Key('checkin_ritual_back_btn'),
            tooltip: isStep2 ? 'Back to Step 1' : 'Close',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: _isCommitting
                ? null
                : () {
                    if (isStep2) {
                      _goToStep1();
                    } else {
                      Navigator.of(context).pop();
                    }
                  },
            icon: Icon(
              isStep2 ? Icons.arrow_back_rounded : Icons.close_rounded,
              color: sc.textPrimary,
              size: 22,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isStep2 ? 'Weekly Challenges' : 'Weekly Check-In',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: sc.textPrimary,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 1),
                SiqueStatusReveal(
                  text: 'Step ${_step + 1} of 2',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: sc.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (!_isReadOnlyPreview && !isStep2)
            SiqueLottie(
              assetPath: SiqueLottie.checkinCalibrated,
              size: 32,
              fallback: Icon(
                Icons.check_circle_rounded,
                color: sc.success,
                size: 24,
              ),
            ),
        ],
      ),
    );
  }
}
