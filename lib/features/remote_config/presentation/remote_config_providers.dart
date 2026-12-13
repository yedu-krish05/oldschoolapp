import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:firebase_core/firebase_core.dart' show Firebase;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/features/remote_config/data/app_update_launcher.dart';
import 'package:the_notebook_club/features/remote_config/data/installed_version_source.dart';
import 'package:the_notebook_club/features/remote_config/data/remote_config_repository.dart';
import 'package:the_notebook_club/features/remote_config/domain/remote_app_config.dart';
import 'package:the_notebook_club/features/remote_config/domain/remote_app_policy.dart';
import 'package:the_notebook_club/features/remote_config/domain/release_note.dart';

export 'package:the_notebook_club/features/remote_config/data/remote_config_repository.dart'
    show RemoteConfigFetchResult, RemoteConfigSource;

/// Repository following the project’s gated-provider pattern: when
/// Firebase is not initialized, the repository is constructed with a
/// null Firestore handle and behaves as a safe cache-only/disabled
/// implementation (never crashes, never touches the network).
final remoteConfigRepositoryProvider = Provider<RemoteConfigRepository>((ref) {
  final fb = ref.watch(firebaseStatusProvider);
  final prefs = ref.watch(sharedPreferencesProvider);
  final firestore = (fb.initialized && Firebase.apps.isNotEmpty)
      ? FirebaseFirestore.instance
      : null;
  return RemoteConfigRepository(firestore: firestore, prefs: prefs);
});

/// Holds the latest remote-configuration resolution, seeded immediately
/// from cache and then refreshed from the network in the background.
///
/// State is null until the first resolution completes without any cached
/// configuration; a cached configuration is exposed synchronously at
/// construction. Call [refresh] for explicit re-fetches (e.g. on app
/// resume in a later phase).
class RemoteConfigController extends StateNotifier<RemoteConfigFetchResult?> {
  RemoteConfigController(RemoteConfigRepository repo)
    : _repo = repo,
      super(_seededState(repo)) {
    unawaited(refresh());
  }

  final RemoteConfigRepository _repo;

  static RemoteConfigFetchResult? _seededState(RemoteConfigRepository repo) {
    final config = repo.cachedConfig;
    if (config == null) return null;
    return RemoteConfigFetchResult(
      config: config,
      source: RemoteConfigSource.cache,
      fetchedAt: repo.cachedFetchedAt,
    );
  }

  Future<RemoteConfigFetchResult> refresh() async {
    final result = await _repo.refresh();
    if (mounted) {
      state = result;
    }
    return result;
  }
}

final remoteConfigControllerProvider =
    StateNotifierProvider<RemoteConfigController, RemoteConfigFetchResult?>((
      ref,
    ) {
      final repo = ref.watch(remoteConfigRepositoryProvider);
      return RemoteConfigController(repo);
    });

final installedVersionSourceProvider = Provider<InstalledVersionSource>((ref) {
  return PackageInfoInstalledVersionSource();
});

/// Typed startup/policy status derived from the remote configuration.
///
/// UI phases consume this state; Phase 17.4 only produces it (no gating
/// screens yet).
enum RemotePolicyStatus {
  loading,
  allow,
  maintenance,
  mandatoryUpdate,
  optionalUpdate,
}

class RemotePolicyState extends Equatable {
  const RemotePolicyState({
    required this.status,
    this.evaluation,
    this.installedVersionCode,
    this.installedVersionName,
  });

  const RemotePolicyState.loading()
    : status = RemotePolicyStatus.loading,
      evaluation = null,
      installedVersionCode = null,
      installedVersionName = null;

  /// Fail-open state used when the installed version cannot be read.
  const RemotePolicyState.allow({
    this.installedVersionCode,
    this.installedVersionName,
  }) : status = RemotePolicyStatus.allow,
       evaluation = null;

  factory RemotePolicyState.fromEvaluation(
    RemotePolicyResult result, {
    int? installedVersionCode,
    String? installedVersionName,
  }) {
    final status = switch (result.decision) {
      RemotePolicyDecision.allow => RemotePolicyStatus.allow,
      RemotePolicyDecision.maintenance => RemotePolicyStatus.maintenance,
      RemotePolicyDecision.mandatoryUpdate =>
        RemotePolicyStatus.mandatoryUpdate,
      RemotePolicyDecision.optionalUpdate => RemotePolicyStatus.optionalUpdate,
    };
    return RemotePolicyState(
      status: status,
      evaluation: result,
      installedVersionCode: installedVersionCode,
      installedVersionName: installedVersionName,
    );
  }

  final RemotePolicyStatus status;
  final RemotePolicyResult? evaluation;
  final int? installedVersionCode;
  final String? installedVersionName;

  RemoteAppConfig? get config => evaluation?.config;

  bool get isBlocking =>
      status == RemotePolicyStatus.maintenance ||
      status == RemotePolicyStatus.mandatoryUpdate;

  @override
  List<Object?> get props => [
    status,
    evaluation,
    installedVersionCode,
    installedVersionName,
  ];
}

/// Orchestrates startup policy evaluation:
///
/// 1. loads the installed version once (fail-open on error),
/// 2. evaluates immediately from the repository's cached configuration,
/// 3. performs a background remote refresh and re-evaluates.
///
/// [refresh] is deduplicated: concurrent callers (startup + app resume)
/// share a single in-flight fetch. The clock is injectable for
/// deterministic tests.
class RemotePolicyController extends StateNotifier<RemotePolicyState> {
  RemotePolicyController({
    required RemoteConfigRepository repository,
    required InstalledVersionSource versionSource,
    DateTime Function()? clock,
  }) : _repo = repository,
       _versionSource = versionSource,
       _clock = clock ?? DateTime.now,
       super(const RemotePolicyState.loading()) {
    _current = state;
    unawaited(_initialize());
  }

  final RemoteConfigRepository _repo;
  final InstalledVersionSource _versionSource;
  final DateTime Function() _clock;

  int? _versionCode;
  String? _versionName;
  bool _versionLoadAttempted = false;
  bool _disposed = false;
  Future<RemotePolicyState>? _inFlight;
  late RemotePolicyState _current;

  Future<void> _initialize() async {
    await _loadVersionOnce();
    _evaluateAndEmit();
    await refresh();
  }

  Future<void> _loadVersionOnce() async {
    if (_versionLoadAttempted) return;
    _versionLoadAttempted = true;
    try {
      _versionCode = await _versionSource.loadVersionCode();
    } catch (_) {
      _versionCode = null;
    }
    try {
      _versionName = await _versionSource.loadVersionName();
    } catch (_) {
      _versionName = null;
    }
  }

  void _evaluateAndEmit() {
    if (_disposed || !mounted) return;
    final code = _versionCode;
    final RemotePolicyState next;
    if (code == null) {
      // Version unknown: fail open to normal app use.
      next = RemotePolicyState.allow(installedVersionName: _versionName);
    } else {
      next = RemotePolicyState.fromEvaluation(
        evaluateRemotePolicy(
          config: _repo.cachedConfig,
          installedVersionCode: code,
          now: _clock(),
          isCachedConfig: true,
        ),
        installedVersionCode: code,
        installedVersionName: _versionName,
      );
    }
    _current = next;
    state = next;
  }

  /// Explicit refresh (also used on app resume). Concurrent calls share
  /// the same in-flight future, so simultaneous resume events produce a
  /// single network fetch. After disposal this is a no-op returning the
  /// last emitted state.
  Future<RemotePolicyState> refresh() {
    if (_disposed) return Future.value(_current);
    final existing = _inFlight;
    if (existing != null) return existing;

    late final Future<RemotePolicyState> run;
    run = () async {
      try {
        await _loadVersionOnce();
        await _repo.refresh();
        _evaluateAndEmit();
        return _current;
      } finally {
        if (identical(_inFlight, run)) {
          _inFlight = null;
        }
      }
    }();
    _inFlight = run;
    return run;
  }

  /// App-resume entry point (wired from the existing lifecycle observer).
  Future<RemotePolicyState> onAppResumed() => refresh();

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    super.dispose();
  }
}

final remotePolicyControllerProvider =
    StateNotifierProvider<RemotePolicyController, RemotePolicyState>((ref) {
      final repo = ref.watch(remoteConfigRepositoryProvider);
      final versions = ref.watch(installedVersionSourceProvider);
      return RemotePolicyController(repository: repo, versionSource: versions);
    });

/// Opens published update URLs outside the app (see
/// [AppUpdateLauncher]); overridable in tests with a fake.
final appUpdateLauncherProvider = Provider<AppUpdateLauncher>((ref) {
  return const UrlLauncherAppUpdateLauncher();
});

/// Release notes fetched only when a watcher (the release-notes screen)
/// is alive; auto-disposed afterwards so reopening the screen re-checks,
/// while rebuilds within a visit never re-fetch.
final releaseNotesProvider = FutureProvider.autoDispose<List<ReleaseNote>>((
  ref,
) async {
  final repo = ref.watch(remoteConfigRepositoryProvider);
  return repo.fetchReleaseNotes();
});
