import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/repositories/firebase_auth_repository.dart';
import 'package:sique/data/services/crashlytics_telemetry.dart';
import 'package:sique/data/services/home_widget_sync_service.dart';
import 'package:sique/domain/models/user_account.dart';
import 'package:sique/domain/repositories/auth_repository.dart';
import 'package:sique/presentation/providers/cloud_sync_providers.dart';
import 'package:sique/presentation/providers/core_providers.dart';
import 'package:sique/presentation/providers/notification_providers.dart';
import 'package:sique/presentation/providers/user_provider_invalidation.dart';

/// Sealed state hierarchy representing authentication status.
@immutable
sealed class AuthState {
  const AuthState({required this.user});

  /// The active user account (authenticated user or UserAccount.guest).
  final UserAccount user;

  /// Convenience getter indicating whether the user is an authenticated user.
  bool get isAuthenticated => user.isAuthenticated;

  /// Convenience getter for display name.
  String get displayName => user.displayName;

  /// Convenience getter for email.
  String get email => user.email;

  /// Convenience getter for profile photo URL.
  String? get photoUrl => user.photoUrl;
}

/// Unauthenticated guest state.
final class AuthUnauthenticated extends AuthState {
  AuthUnauthenticated({UserAccount? guestUser})
    : super(user: guestUser ?? UserAccount.guest);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthUnauthenticated && user == other.user;

  @override
  int get hashCode => user.hashCode ^ 0x11;

  @override
  String toString() => 'AuthUnauthenticated(id: ${user.id})';
}

/// Transient loading state during authentication operations.
final class AuthLoading extends AuthState {
  const AuthLoading({required super.user});

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is AuthLoading && user == other.user;

  @override
  int get hashCode => user.hashCode ^ 0x22;

  @override
  String toString() => 'AuthLoading(id: ${user.id})';
}

/// Successfully authenticated account state.
final class AuthAuthenticated extends AuthState {
  const AuthAuthenticated(UserAccount user) : super(user: user);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthAuthenticated && user == other.user;

  @override
  int get hashCode => user.hashCode ^ 0x33;

  @override
  String toString() =>
      'AuthAuthenticated(id: ${user.id}, provider: ${user.authProvider.name})';
}

/// Error state when authentication or session operation fails.
final class AuthError extends AuthState {
  const AuthError({required super.user, required this.message});

  final String message;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthError && user == other.user && message == other.message;

  @override
  int get hashCode => Object.hash(user, message);

  @override
  String toString() => 'AuthError(message: "$message", id: ${user.id})';
}

/// Notifier managing authentication lifecycle, offline session persistence, and credential providers.
class AuthNotifier extends Notifier<AuthState> {
  late AppDatabase _db;
  late AuthRepository _authRepo;
  StreamSubscription<UserAccount?>? _authSub;
  bool _explicitTransitionInProgress = false;

  Future<void> _authTransitionQueue = Future<void>.value();
  int _authEpoch = 0;

  Future<T> _runSerializedAuth<T>(Future<T> Function(int epoch) action) {
    final completer = Completer<T>();
    _authTransitionQueue = _authTransitionQueue.then(
      (_) async {
        final epoch = ++_authEpoch;
        try {
          completer.complete(await action(epoch));
        } catch (e, st) {
          completer.completeError(e, st);
        }
      },
      onError: (_) async {
        final epoch = ++_authEpoch;
        try {
          completer.complete(await action(epoch));
        } catch (e, st) {
          completer.completeError(e, st);
        }
      },
    );
    return completer.future;
  }

  @override
  AuthState build() {
    _db = ref.watch(databaseProvider);
    _authRepo = ref.watch(authRepositoryProvider);
    var sawAuthenticatedEvent = false;
    _authSub = _authRepo.authStateChanges.listen((session) {
      if (!ref.mounted) return;
      if (session != null && session.isAuthenticated) {
        sawAuthenticatedEvent = true;
        return;
      }
      if (sawAuthenticatedEvent &&
          session == null &&
          !_explicitTransitionInProgress &&
          state is AuthAuthenticated &&
          _authRepo.isConfigured) {
        unawaited(
          _runSerializedAuth<void>((epoch) async {
            if (!ref.mounted ||
                epoch != _authEpoch ||
                _explicitTransitionInProgress ||
                state is! AuthAuthenticated) {
              return;
            }
            ref.read(cloudSyncStateProvider.notifier).resetState();
            await _resetLocalUserSession();
            if (!ref.mounted || epoch != _authEpoch) return;
            state = AuthUnauthenticated();
          }),
        );
      }
    });
    ref.onDispose(() {
      _authSub?.cancel();
      _authSub = null;
    });
    Future<void>.microtask(checkCurrentUser);
    return _loadInitialState(_db);
  }

  DateTime _now() => ref.read(clockProvider)();

  /// Loads cached session from SQLite on app startup.
  static AuthState _loadInitialState(AppDatabase db) {
    try {
      final session = db.getAccountSession();
      if (session != null && session.isAuthenticated) {
        if (session.id.isNotEmpty && session.id != 'guest') {
          db.migrateDefaultUserDataTo(session.id);
          db.setUserId(session.id);
        }
        return AuthAuthenticated(session);
      }
    } on Exception catch (e, st) {
      developer.log(
        'Failed to read account session from SQLite on startup',
        name: 'AuthProviders',
        error: e,
        stackTrace: st,
      );
    }
    return AuthUnauthenticated();
  }

  /// Checks current authentication status silently on startup.
  Future<void> checkCurrentUser() async {
    return _runSerializedAuth<void>((epoch) async {
      try {
        final currentUser = await _authRepo.getCurrentUser();
        if (!ref.mounted || epoch != _authEpoch) return;
        if (currentUser != null) {
          _db.saveAccountSession(currentUser);
          final migratedGuestData = _db.migrateDefaultUserDataTo(
            currentUser.id,
          );
          _db.setUserId(currentUser.id);
          await ref
              .read(cloudSyncStateProvider.notifier)
              .hydrateForSignIn(currentUser.id);
          if (!ref.mounted || epoch != _authEpoch) return;
          unawaited(CrashlyticsTelemetry.bindUser(currentUser.id));
          CrashlyticsTelemetry.logBreadcrumb('auth:session_restored');
          state = AuthAuthenticated(currentUser);
          if (migratedGuestData) {
            unawaited(
              ref
                  .read(cloudSyncStateProvider.notifier)
                  .pushLocalCacheForUser(currentUser.id),
            );
          }
        } else if (state.isAuthenticated && _authRepo.isConfigured) {
          ref.read(cloudSyncStateProvider.notifier).resetState();
          unawaited(CrashlyticsTelemetry.bindUser(null));
          await _resetLocalUserSession();
          if (!ref.mounted || epoch != _authEpoch) return;
          state = AuthUnauthenticated();
        }
      } on PlatformException catch (e, st) {
        developer.log(
          'PlatformException checking current user (preserving offline state)',
          name: 'AuthProviders',
          error: e,
          stackTrace: st,
        );
      } on Exception catch (e, st) {
        developer.log(
          'Exception checking current user (preserving offline state)',
          name: 'AuthProviders',
          error: e,
          stackTrace: st,
        );
      }
    });
  }

  /// Initiates interactive Google Sign-In.
  Future<bool> signInWithGoogle() async {
    return _runSerializedAuth<bool>((epoch) async {
      final previousUser = state.user;
      _explicitTransitionInProgress = true;
      state = AuthLoading(user: previousUser);
      try {
        final user = await _authRepo.signInWithGoogle();
        if (!ref.mounted || epoch != _authEpoch) return false;
        _db.saveAccountSession(user);
        final migratedGuestData = _db.migrateDefaultUserDataTo(user.id);
        _db.setUserId(user.id);
        await ref
            .read(cloudSyncStateProvider.notifier)
            .hydrateForSignIn(user.id);
        if (!ref.mounted || epoch != _authEpoch) return true;
        unawaited(CrashlyticsTelemetry.bindUser(user.id));
        CrashlyticsTelemetry.logBreadcrumb('auth:sign_in_ok');
        state = AuthAuthenticated(user);
        if (migratedGuestData) {
          unawaited(
            ref
                .read(cloudSyncStateProvider.notifier)
                .pushLocalCacheForUser(user.id),
          );
        }
        return true;
      } catch (e) {
        if (!ref.mounted || epoch != _authEpoch) return false;
        final cleanMessage = e.toString().replaceFirst(
          RegExp(r'^(Exception|AuthException|ArgumentError|StateError):\s*'),
          '',
        );
        state = AuthError(
          user: previousUser,
          message: cleanMessage.isEmpty
              ? 'Google Sign-In failed'
              : cleanMessage,
        );
        return false;
      } finally {
        _explicitTransitionInProgress = false;
      }
    });
  }

  /// Permanently deletes the active account, wipes Firestore user subtree
  /// only after Firebase re-authentication succeeds, and wipes local session data.
  Future<bool> deleteAccount() async {
    return _runSerializedAuth<bool>((epoch) async {
      final currentUser = state.user;
      _explicitTransitionInProgress = true;
      state = AuthLoading(user: currentUser);
      ref.read(cloudSyncStateProvider.notifier).resetState();
      try {
        Future<void> wipeCloudData() async {
          if (currentUser.isAuthenticated &&
              currentUser.id.isNotEmpty &&
              currentUser.id != 'guest') {
            await ref
                .read(userCloudRepositoryProvider)
                .deleteAllUserData(uid: currentUser.id);
          }
        }

        final authRepo = _authRepo;
        if (authRepo is FirebaseAuthRepository) {
          await authRepo.deleteAccount(beforeDelete: wipeCloudData);
        } else {
          await authRepo.deleteAccount();
          await wipeCloudData();
        }
        await _resetLocalUserSession();
        await ref.read(userCloudRepositoryProvider).clearLocalPersistence();
        ref.read(cloudSyncStateProvider.notifier).resetState();
        unawaited(CrashlyticsTelemetry.bindUser(null));
        CrashlyticsTelemetry.logBreadcrumb('auth:account_deleted');
        if (!ref.mounted || epoch != _authEpoch) return true;
        state = AuthUnauthenticated();
        return true;
      } catch (e) {
        if (!ref.mounted || epoch != _authEpoch) return false;
        final cleanMessage = e.toString().replaceFirst(
          RegExp(r'^(Exception|AuthException|ArgumentError|StateError):\s*'),
          '',
        );
        state = AuthError(
          user: currentUser,
          message: cleanMessage.isEmpty
              ? 'Account deletion failed'
              : cleanMessage,
        );
        return false;
      } finally {
        _explicitTransitionInProgress = false;
      }
    });
  }

  /// Clears all local user data, resets every user-scoped Riverpod provider,
  /// deletes residual export files, and clears the Android home widget.
  Future<void> _resetLocalUserSession() async {
    try {
      _db.clearAllData();
      _db.setUserId('default_user');
    } on Exception catch (e, st) {
      developer.log(
        'Failed to clear SQLite user data during session reset',
        name: 'AuthNotifier',
        error: e,
        stackTrace: st,
      );
    }
    _invalidateUserDataProviders();
    Future<void> cancelNotifications() async {
      try {
        await ref.read(notificationServiceProvider).cancelAll();
      } catch (e, st) {
        developer.log(
          'Notification cancellation skipped during session reset',
          name: 'AuthNotifier',
          error: e,
          stackTrace: st,
        );
      }
    }

    try {
      await Future.wait([
        _wipeExportResidualFiles(),
        HomeWidgetSyncService.clearMacros(),
        cancelNotifications(),
      ]).timeout(const Duration(milliseconds: 500));
    } on TimeoutException catch (e) {
      developer.log(
        'Session cleanup timed out; continuing reset',
        name: 'AuthNotifier',
        error: e,
      );
    }
  }

  void _invalidateUserDataProviders() {
    invalidateAllUserDataProviders(ref);
    try {
      ref.invalidate(selectedDateProvider);
    } catch (_) {}
  }

  Future<void> _wipeExportResidualFiles() async {
    try {
      final dirs = <Directory>[
        Directory(
          p.join((await getApplicationDocumentsDirectory()).path, 'exports'),
        ),
        Directory(
          p.join((await getTemporaryDirectory()).path, 'sique_exports'),
        ),
      ];
      for (final dir in dirs) {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      }
    } on MissingPluginException {
      // Safe no-op in headless unit tests without platform path_provider plugins
    } catch (e, st) {
      developer.log(
        'Failed to wipe residual export files',
        name: 'AuthNotifier',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Authenticates using a Demo Athlete profile for debug/local testing only.
  Future<void> signInWithDemoAthlete({
    String displayName = 'Athlete (Demo)',
    String email = 'athlete.demo@sique.local',
  }) async {
    if (!kDebugMode) return;
    final demoUser = UserAccount(
      id: 'active_session',
      googleUserId: 'demo_athlete_001',
      displayName: displayName,
      email: email,
      photoUrl: null,
      healthConnectEnabled: true,
      authProvider: AuthProviderType.google,
      createdAt: _now(),
      updatedAt: _now(),
      isAuthenticated: true,
    );
    try {
      _db.saveAccountSession(demoUser);
      _db.setUserId(demoUser.id);
    } on Exception catch (e, st) {
      developer.log(
        'Failed to save demo athlete session to DB',
        name: 'AuthProviders',
        error: e,
        stackTrace: st,
      );
    }
    state = AuthAuthenticated(demoUser);
  }

  /// Non-destructive cloud sign-out: signs out of Firebase/Google and wipes
  /// local cache, providers, export temp files, Firestore persistence cache, and
  /// home widget cache while preserving Firestore cloud data.
  Future<void> signOut() async {
    return _runSerializedAuth<void>((epoch) async {
      final currentUser = state.user;
      _explicitTransitionInProgress = true;
      state = AuthLoading(user: currentUser);
      ref.read(cloudSyncStateProvider.notifier).resetState();
      try {
        await _authRepo.signOut();
      } catch (e, st) {
        developer.log(
          'Error during remote signOut',
          name: 'AuthProviders',
          error: e,
          stackTrace: st,
        );
      } finally {
        await _resetLocalUserSession();
        await ref.read(userCloudRepositoryProvider).clearLocalPersistence();
        ref.read(cloudSyncStateProvider.notifier).resetState();
        unawaited(CrashlyticsTelemetry.bindUser(null));
        CrashlyticsTelemetry.logBreadcrumb('auth:sign_out_ok');
        _explicitTransitionInProgress = false;
        if (ref.mounted && epoch == _authEpoch) {
          state = AuthUnauthenticated();
        }
      }
    });
  }

  /// Updates Health Connect enablement flag for both authenticated and guest sessions.
  void setHealthConnectEnabled(bool enabled) {
    _db.setSetting('hc_sync_enabled', enabled ? 'true' : 'false');
    final current = state.user;
    if (!current.isAuthenticated) {
      final updatedGuest = current.copyWith(
        healthConnectEnabled: enabled,
        updatedAt: _now(),
      );
      if (state is AuthUnauthenticated || !state.isAuthenticated) {
        state = AuthUnauthenticated(guestUser: updatedGuest);
      }
      return;
    }
    final updated = current.copyWith(
      healthConnectEnabled: enabled,
      updatedAt: _now(),
    );
    try {
      _db.saveAccountSession(updated);
    } on Exception catch (e, st) {
      developer.log(
        'Failed to save updated Health Connect enablement to session DB',
        name: 'AuthProviders',
        error: e,
        stackTrace: st,
      );
    }
    if (state is AuthAuthenticated) {
      state = AuthAuthenticated(updated);
    }
  }

  /// Updates the last health sync timestamp on authenticated sessions.
  void updateLastHealthSync(DateTime syncTime) {
    final current = state.user;
    if (!current.isAuthenticated) return;
    final updated = current.copyWith(
      lastHealthSyncTime: syncTime,
      updatedAt: _now(),
    );
    try {
      _db.saveAccountSession(updated);
    } on Exception catch (e, st) {
      developer.log(
        'Failed to update last health sync timestamp in session DB',
        name: 'AuthProviders',
        error: e,
        stackTrace: st,
      );
    }
    if (state is AuthAuthenticated) {
      state = AuthAuthenticated(updated);
    }
  }

  /// Resets an active AuthError back to normal state.
  void clearError() {
    if (state is AuthError) {
      if (state.user.isAuthenticated) {
        state = AuthAuthenticated(state.user);
      } else {
        state = AuthUnauthenticated(guestUser: state.user);
      }
    }
  }
}

/// Provider for AuthRepository abstraction.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final db = ref.watch(databaseProvider);
  final repo = FirebaseAuthRepository(db: db);
  ref.onDispose(repo.dispose);
  return repo;
});

/// Riverpod NotifierProvider for authentication state.
final authNotifierProvider = NotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);

/// Convenience provider returning the active [UserAccount].
final currentUserProvider = Provider<UserAccount>((ref) {
  return ref.watch(authNotifierProvider).user;
});
