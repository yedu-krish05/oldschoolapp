import 'dart:async';

import 'package:firebase_core/firebase_core.dart' show Firebase;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/features/auth/domain/auth_user.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/profile/data/cloud_sync_repository.dart';
import 'package:the_notebook_club/features/profile/data/cloud_sync_service.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/data/profile_repository.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';
import 'package:the_notebook_club/features/profile/domain/sync_models.dart';

final localProfileStoreProvider = Provider<LocalProfileStore>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return createPlatformProfileStore(prefs);
});

final localProfileRepositoryProvider = Provider<LocalProfileRepository>((ref) {
  final store = ref.watch(localProfileStoreProvider);
  final fb = ref.watch(firebaseStatusProvider);
  final repo = LocalProfileRepository(
    store,
    enableCloudSyncQueue: AppConfig.enableFirebase || fb.initialized,
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final allLocalProfilesProvider = StreamProvider<List<PlayerProfile>>((ref) {
  return ref.watch(localProfileRepositoryProvider).watchAllProfiles();
});

/// Offline-first source of truth: SQLite (Android/IO) or SharedPreferences (Web).
/// Cloud sync merges remote records into the local store rather than bypassing it.
final currentProfileProvider = StreamProvider<PlayerProfile?>((ref) {
  return ref.watch(localProfileRepositoryProvider).watchActiveProfile();
});

final currentPrivateDataProvider = StreamProvider<Map<String, dynamic>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final cloudRepo = ref.watch(profileRepositoryProvider);
  if (user == null || cloudRepo == null) {
    return Stream.value(const {});
  }
  return cloudRepo.watchPrivateData(user.uid);
});

final unlockedAchievementsProvider = StreamProvider<Set<String>>((ref) {
  return ref.watch(localProfileRepositoryProvider).watchUnlockedAchievements();
});

final userMatchesProvider = StreamProvider<List<MatchSummary>>((ref) {
  return ref
      .watch(localProfileRepositoryProvider)
      .watchMatchesForActiveProfile();
});

final dailyChallengesProvider = Provider<List<DailyChallengeItem>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final repo = ref.watch(profileRepositoryProvider);
  final priv = ref.watch(currentPrivateDataProvider).valueOrNull ?? const {};
  if (user == null || repo == null) {
    return const [];
  }
  return repo.parseDailyChallenges(priv);
});

final cloudSyncRepositoryProvider = Provider<CloudSyncRepository?>((ref) {
  final fb = ref.watch(firebaseStatusProvider);
  if (!fb.initialized || Firebase.apps.isEmpty) return null;
  return CloudSyncRepository();
});

final cloudSyncServiceProvider = Provider<CloudSyncService>((ref) {
  final localRepo = ref.watch(localProfileRepositoryProvider);
  final cloudRepo = ref.watch(cloudSyncRepositoryProvider);
  final fb = ref.watch(firebaseStatusProvider);
  return CloudSyncService(
    localRepo: localRepo,
    cloudRepo: cloudRepo,
    firebaseEnabled: AppConfig.enableFirebase || fb.initialized,
  );
});

class CloudSyncController extends StateNotifier<CloudSyncUiState> {
  CloudSyncController({
    required CloudSyncService service,
    required LocalProfileRepository localRepo,
    required bool firebaseEnabled,
  })  : _service = service,
        _localRepo = localRepo,
        _firebaseEnabled = firebaseEnabled,
        super(
          CloudSyncUiState(
            status: firebaseEnabled ? SyncStatus.idle : SyncStatus.disabled,
          ),
        ) {
    _mutationSub = _localRepo.onLocalMutation.listen((_) {
      unawaited(syncIfAuthenticated(ignoreBackoff: false));
    });
  }

  final CloudSyncService _service;
  final LocalProfileRepository _localRepo;
  final bool _firebaseEnabled;
  StreamSubscription<String>? _mutationSub;
  AppUser? _currentUser;

  void onAuthChanged(AppUser? user) {
    _currentUser = user;
    if (!_firebaseEnabled) {
      if (mounted) {
        state = const CloudSyncUiState(status: SyncStatus.disabled);
      }
      return;
    }
    if (user == null) {
      unawaited(refreshPendingCount());
      return;
    }
    unawaited(syncNow(ignoreBackoff: false));
  }

  Future<void> refreshPendingCount() async {
    if (!_firebaseEnabled) {
      if (mounted) {
        state = const CloudSyncUiState(status: SyncStatus.disabled);
      }
      return;
    }
    final res = await _service.inspectPendingState();
    if (!mounted || _currentUser != null) return;
    state = CloudSyncUiState(
      status: res.pendingCount > 0 ? SyncStatus.pendingChanges : SyncStatus.idle,
      pendingCount: res.pendingCount,
      lastSyncedAt: state.lastSyncedAt,
    );
  }

  Future<SyncResult> syncIfAuthenticated({bool ignoreBackoff = false}) async {
    if (!_firebaseEnabled) {
      return const SyncResult(status: SyncStatus.disabled);
    }
    if (_currentUser == null) {
      await refreshPendingCount();
      return SyncResult(
        status: state.status,
        pendingCount: state.pendingCount,
      );
    }
    return syncNow(ignoreBackoff: ignoreBackoff);
  }

  Future<SyncResult> syncNow({bool ignoreBackoff = true}) async {
    if (!_firebaseEnabled) {
      if (mounted) {
        state = const CloudSyncUiState(status: SyncStatus.disabled);
      }
      return const SyncResult(status: SyncStatus.disabled);
    }
    if (mounted) {
      state = state.copyWith(
        status: SyncStatus.syncing,
        clearError: true,
      );
    }
    final result = await _service.syncNow(ignoreBackoff: ignoreBackoff);
    if (mounted) {
      state = CloudSyncUiState(
        status: result.status,
        pendingCount: result.pendingCount,
        lastSyncedAt: result.syncedAt ?? state.lastSyncedAt,
        errorMessage: result.errorMessage,
      );
    }
    return result;
  }

  Future<void> onConnectivityRestored() =>
      syncIfAuthenticated(ignoreBackoff: false);

  @override
  void dispose() {
    _mutationSub?.cancel();
    super.dispose();
  }
}

final cloudSyncControllerProvider =
    StateNotifierProvider<CloudSyncController, CloudSyncUiState>((ref) {
  final fb = ref.watch(firebaseStatusProvider);
  final service = ref.watch(cloudSyncServiceProvider);
  final localRepo = ref.watch(localProfileRepositoryProvider);
  final controller = CloudSyncController(
    service: service,
    localRepo: localRepo,
    firebaseEnabled: AppConfig.enableFirebase || fb.initialized,
  );

  final authAsync = ref.read(authStateProvider);
  final initialUser = authAsync.valueOrNull;
  if (initialUser != null) {
    unawaited(Future.microtask(() => controller.onAuthChanged(initialUser)));
  } else if (authAsync.hasValue) {
    unawaited(Future.microtask(() => controller.refreshPendingCount()));
  }

  ref.listen<AsyncValue<AppUser?>>(authStateProvider, (prev, next) {
    if (next.hasValue) {
      controller.onAuthChanged(next.valueOrNull);
    }
  });

  return controller;
});
