import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sique/domain/algorithms/challenge_generation_service.dart';
import 'package:sique/domain/algorithms/coaching_engine.dart';
import 'package:sique/domain/algorithms/challenge_catalog_definitions.dart';
import 'package:sique/domain/models/check_in_v2_models.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/providers/challenge_slot_replacer.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/sique_bouncy.dart';
import 'package:sique/presentation/widgets/sique_container_route.dart';
import 'package:sique/presentation/widgets/sique_frosted_chrome.dart';
import 'package:sique/presentation/widgets/sique_lottie.dart';
import 'package:sique/presentation/widgets/sique_snackbar_helper.dart';
import 'package:sique/presentation/widgets/sique_status_reveal.dart';
import 'package:sique/presentation/widgets/sique_theme_wipe.dart';
import 'package:sique/presentation/widgets/strategy/checkin_review_sections.dart';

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
      AppHaptics.milestoneBloom();
      AppSounds.milestone();
      final center =
          origin ??
          Offset(
            MediaQuery.sizeOf(context).width / 2,
            MediaQuery.sizeOf(context).height - 80,
          );
      wipeHost.triggerReveal(
        origin: center,
        duration: const Duration(milliseconds: 520),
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
                      child: _step == 0
                          ? _buildStep1(sc, rec, useImperial)
                          : _buildStep2(sc, rec),
                    ),
                  ),
                  _buildFooter(sc, rec, daysLeft),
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

  Widget _buildStep1(
    SiqueColors sc,
    CheckInRecommendationV2 rec,
    bool useImperial,
  ) {
    final daysLeft = rec.daysUntilNextCheckIn;
    final delta = rec.calorieDelta;
    final isIncrease = delta > 0;
    final isZero = delta.abs() < 0.5;

    return SingleChildScrollView(
      key: const ValueKey('checkin_step_1'),
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_isReadOnlyPreview) ...[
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
          // Expenditure & Plain-English Takeaway Card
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
              isReadOnly: _isReadOnlyPreview,
              onToggle: (kind) {
                setState(() {
                  _frozenRec = _frozenRec.toggleModification(kind);
                });
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStep2(SiqueColors sc, CheckInRecommendationV2 rec) {
    return SingleChildScrollView(
      key: const ValueKey('checkin_step_2'),
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _isReadOnlyPreview
                ? 'Proposed challenges for your next check-in.'
                : 'Coach picked 3 challenges for your week. Swap any slot that does not fit.',
            style: TextStyle(
              fontSize: 13,
              color: sc.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          if (_selectedChallenges.isEmpty)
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
            for (var i = 0; i < _selectedChallenges.length; i++) ...[
              _buildChallengeSlotCard(sc, i, _selectedChallenges[i]),
              if (i < _selectedChallenges.length - 1)
                const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  Widget _buildChallengeSlotCard(
    SiqueColors sc,
    int slotIndex,
    WeeklyChallengeModel challenge,
  ) {
    final canSwap =
        !_isReadOnlyPreview &&
        _eligibleAlternativesForSlot(slotIndex).isNotEmpty;
    final showNoOptions = !_isReadOnlyPreview && !canSwap;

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
              if (!_isReadOnlyPreview)
                TextButton.icon(
                  key: Key('checkin_swap_slot_$slotIndex'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    foregroundColor: canSwap ? sc.textPrimary : sc.textMuted,
                  ),
                  onPressed: canSwap ? () => _swapSlot(slotIndex) : null,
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

  Widget _buildFooter(
    SiqueColors sc,
    CheckInRecommendationV2 rec,
    int daysLeft,
  ) {
    return SiqueFrostedChrome(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: SafeArea(
        top: false,
        child: _step == 0
            ? SiqueBouncy(
                key: const Key('checkin_continue_step2_btn'),
                scaleDown: 0.97,
                onTap: _goToStep2,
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
            : _buildStep2Footer(sc, rec, daysLeft),
      ),
    );
  }

  Widget _buildStep2Footer(
    SiqueColors sc,
    CheckInRecommendationV2 rec,
    int daysLeft,
  ) {
    if (_isReadOnlyPreview) {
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

    if (rec.isManualMode) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SiqueBouncy(
            key: const Key('checkin_manual_rollover_btn'),
            scaleDown: 0.97,
            enabled: !_isCommitting,
            onTap: _isCommitting
                ? null
                : () => _commitAction(
                    celebrate: true,
                    apply: () => ref
                        .read(weeklyMacroProgramProvider.notifier)
                        .rolloverManualChallengesCheckIn(_frozenRec),
                    snackMessage: 'Weekly challenges rolled over!',
                  ),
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
            onPressed: _isCommitting
                ? null
                : () => _commitAction(
                    apply: () => ref
                        .read(weeklyMacroProgramProvider.notifier)
                        .skipManualChallengesCheckIn(_frozenRec),
                    snackMessage: 'Skipped this week’s check-in.',
                  ),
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
            enabled: !_isCommitting,
            onTap: _isCommitting
                ? null
                : () => _commitAction(
                    celebrate: true,
                    origin: SiqueContainerRoute.rectOf(btnCtx)?.center,
                    apply: () => ref
                        .read(weeklyMacroProgramProvider.notifier)
                        .applyCheckInV2(_frozenRec),
                    snackMessage: 'Weekly targets and challenges updated!',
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
          onPressed: _isCommitting
              ? null
              : () => _commitAction(
                  apply: () => ref
                      .read(weeklyMacroProgramProvider.notifier)
                      .declineCheckInV2(_frozenRec),
                  snackMessage:
                      'Kept current targets and started selected challenges.',
                ),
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
