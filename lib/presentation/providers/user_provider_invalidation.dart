import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:sique/presentation/providers/core_providers.dart';
import 'package:sique/presentation/providers/food_log_providers.dart';
import 'package:sique/presentation/providers/health_sync_providers.dart';
import 'package:sique/presentation/providers/plate_staging_provider.dart';
import 'package:sique/presentation/providers/profile_providers.dart';
import 'package:sique/presentation/providers/recipes_providers.dart';
import 'package:sique/presentation/providers/strategy_providers.dart';
import 'package:sique/presentation/providers/weight_providers.dart';
import 'package:sique/presentation/providers/workout_providers.dart';

/// Invalidates and bumps every user-scoped Riverpod provider so UI state stays
/// consistent after sign-in/out, cloud hydration, or backup restore.
void invalidateAllUserDataProviders(Ref ref) {
  _invalidateWith(
    bumpEpoch: () => ref.read(userDataEpochProvider.notifier).bump(),
    invalidate: ref.invalidate,
  );
}

/// WidgetRef variant for screens such as `DataExportScreen` that trigger
/// full local state reloads after backup restore.
void invalidateAllUserDataProvidersFromWidget(WidgetRef ref) {
  _invalidateWith(
    bumpEpoch: () => ref.read(userDataEpochProvider.notifier).bump(),
    invalidate: ref.invalidate,
  );
}

void _invalidateWith({
  required void Function() bumpEpoch,
  required void Function(ProviderOrFamily) invalidate,
}) {
  try {
    bumpEpoch();
    invalidate(userProfileProvider);
    invalidate(dayCompletionsProvider);
    invalidate(foodLogsRevisionProvider);
    invalidate(foodLogSettingsRevisionProvider);
    invalidate(expenditureSettingsRevisionProvider);
    invalidate(biometricsRevisionProvider);
    invalidate(challengeSettingsRevisionProvider);
    invalidate(weightLogsProvider);
    invalidate(workoutSessionsProvider);
    invalidate(healthConnectSyncProvider);
    invalidate(plateStagingProvider);
    invalidate(fastingSessionProvider);
    invalidate(weeklyMacroProgramProvider);
    invalidate(weeklyChallengesProvider);
    invalidate(bodyMeasurementsProvider);
    invalidate(customRecipesProvider);
    invalidate(useImperialUnitsProvider);
    invalidate(coachingCheckInHistoryProvider);
    invalidate(dailyMicronutrientsProvider);
    invalidate(themeModeProvider);
    invalidate(soundEffectsEnabledProvider);
    invalidate(hapticsEnabledProvider);
  } catch (e, st) {
    developer.log(
      'Provider invalidation notice during user session refresh',
      name: 'UserProviderInvalidation',
      error: e,
      stackTrace: st,
    );
  }
}
