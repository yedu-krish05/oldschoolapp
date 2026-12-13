import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_notebook_club/features/remote_config/domain/remote_app_config.dart';
import 'package:the_notebook_club/features/remote_config/domain/release_note.dart';

/// Where a [RemoteAppConfig] returned by the repository came from.
enum RemoteConfigSource { network, cache, none }

/// Outcome of a remote-configuration load/refresh attempt.
///
/// Exactly one of: a network-fetched config, the last valid cached
/// config, or no config at all ([RemoteConfigSource.none]). Policy
/// evaluation (including expiry) is the caller's job via
/// `evaluateRemotePolicy`; this type only reports provenance.
class RemoteConfigFetchResult extends Equatable {
  const RemoteConfigFetchResult({
    required this.config,
    required this.source,
    this.fetchedAt,
    this.errorMessage,
  });

  final RemoteAppConfig? config;
  final RemoteConfigSource source;

  /// When this configuration was fetched from the network (for
  /// [RemoteConfigSource.cache] results: the cache entry's fetch time).
  final DateTime? fetchedAt;

  /// Human-readable reason a network refresh did not produce a fresh
  /// configuration, when applicable. Never contains credentials.
  final String? errorMessage;

  @override
  List<Object?> get props => [config, source, fetchedAt, errorMessage];
}

/// Fetches the public `appConfig/remote` document from Firestore and
/// maintains a validated on-device cache of the last good configuration.
///
/// Seeded synchronously from cache at construction (before any network
/// attempt), explicit [refresh] performs the network fetch with a strict
/// timeout, and every failure mode falls back to the cached config.
/// Malformed or unsupported remote data never overwrites a valid cache.
/// Corrupt cache entries are cleared (only this feature's key).
///
/// A null [firestore] yields the safe disabled behavior: cache-only
/// results, no network access, no crash.
class RemoteConfigRepository {
  RemoteConfigRepository({
    FirebaseFirestore? firestore,
    SharedPreferences? prefs,
    DateTime Function()? clock,
    this.fetchTimeout = defaultFetchTimeout,
  }) : _firestore = firestore,
       _prefs = prefs,
       _clock = clock ?? DateTime.now {
    _seedFromCache();
  }

  static const String cacheKey = 'nb_remote_config_v1';
  static const String collectionPath = 'appConfig';
  static const String documentId = 'remote';
  static const Duration defaultFetchTimeout = Duration(seconds: 4);

  final FirebaseFirestore? _firestore;
  final SharedPreferences? _prefs;
  final DateTime Function() _clock;
  final Duration fetchTimeout;

  RemoteAppConfig? _cachedConfig;
  int? _cachedFetchedAtMs;

  /// The last valid configuration (seeded from cache, updated only by
  /// successful network fetches). Null when no valid cache exists.
  RemoteAppConfig? get cachedConfig => _cachedConfig;

  DateTime? get cachedFetchedAt => _cachedFetchedAtMs == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(_cachedFetchedAtMs!, isUtc: true);

  bool get hasCachedConfig => _cachedConfig != null;

  /// Initial load: state is already seeded from cache (see constructor);
  /// this performs the first network refresh attempt.
  Future<RemoteConfigFetchResult> loadInitial() => refresh();

  /// Explicit network refresh with timeout. Falls back to the cached
  /// configuration on any failure (timeout, offline, missing or
  /// malformed/unsupported document, Firebase disabled).
  Future<RemoteConfigFetchResult> refresh() async {
    final firestore = _firestore;
    if (firestore == null) {
      return _cacheFallback();
    }

    try {
      final snap = await firestore
          .collection(collectionPath)
          .doc(documentId)
          .get()
          .timeout(fetchTimeout);

      if (!snap.exists) {
        return _cacheFallback(errorMessage: 'Remote config not published');
      }

      final parsed = RemoteAppConfig.tryParse(snap.data());
      if (parsed == null || !parsed.isSupportedSchema) {
        debugPrint(
          'RemoteConfigRepository: ignoring malformed/unsupported '
          'remote document; keeping cache',
        );
        return _cacheFallback(
          errorMessage: 'Malformed or unsupported remote configuration',
        );
      }

      final nowMs = _clock().millisecondsSinceEpoch;
      _cachedConfig = parsed;
      _cachedFetchedAtMs = nowMs;
      await _writeCache(parsed, nowMs);
      return RemoteConfigFetchResult(
        config: parsed,
        source: RemoteConfigSource.network,
        fetchedAt: DateTime.fromMillisecondsSinceEpoch(nowMs, isUtc: true),
      );
    } catch (e) {
      debugPrint('RemoteConfigRepository: fetch failed, using cache: $e');
      return _cacheFallback(errorMessage: 'Remote config unavailable');
    }
  }

  /// Fetches published release notes, newest first.
  ///
  /// Intended to be called only when the release-notes screen opens
  /// (never during startup or widget rebuilds). Malformed documents are
  /// skipped; network/timeout/unavailable failures are thrown for the
  /// caller to render as an error state.
  Future<List<ReleaseNote>> fetchReleaseNotes({int limit = 10}) async {
    final firestore = _firestore;
    if (firestore == null) {
      throw StateError('Firebase is not initialized');
    }
    final snap = await firestore
        .collection(collectionPath)
        .doc(documentId)
        .collection('releaseNotes')
        .orderBy('releaseDate', descending: true)
        .limit(limit)
        .get()
        .timeout(fetchTimeout);

    final notes = <ReleaseNote>[];
    for (final doc in snap.docs) {
      final parsed = ReleaseNote.tryParse(doc.data(), documentId: doc.id);
      if (parsed != null) notes.add(parsed);
    }
    notes.sort((a, b) => b.releaseDate.compareTo(a.releaseDate));
    return List.unmodifiable(notes);
  }

  RemoteConfigFetchResult _cacheFallback({String? errorMessage}) {
    final cached = _cachedConfig;
    if (cached == null) {
      return RemoteConfigFetchResult(
        config: null,
        source: RemoteConfigSource.none,
        errorMessage: errorMessage,
      );
    }
    return RemoteConfigFetchResult(
      config: cached,
      source: RemoteConfigSource.cache,
      fetchedAt: cachedFetchedAt,
      errorMessage: errorMessage,
    );
  }

  void _seedFromCache() {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      final raw = prefs.getString(cacheKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const FormatException('cache envelope is not an object');
      }
      final envelope = Map<String, dynamic>.from(decoded);
      final configMap = envelope['config'];
      final fetchedAtMs = envelope['fetchedAtMs'];
      final envelopeSchema = envelope['schemaVersion'];
      if (configMap is! Map || fetchedAtMs is! num) {
        throw const FormatException('cache envelope missing fields');
      }
      final parsed = RemoteAppConfig.tryParse(
        Map<String, dynamic>.from(configMap),
      );
      if (parsed == null ||
          !parsed.isSupportedSchema ||
          envelopeSchema is! int ||
          envelopeSchema != parsed.schemaVersion) {
        throw const FormatException('cache schema mismatch');
      }
      _cachedConfig = parsed;
      _cachedFetchedAtMs = fetchedAtMs.toInt();
    } catch (e) {
      debugPrint('RemoteConfigRepository: clearing corrupt cache: $e');
      _cachedConfig = null;
      _cachedFetchedAtMs = null;
      unawaited(_prefs?.remove(cacheKey) ?? Future.value());
    }
  }

  Future<void> _writeCache(RemoteAppConfig config, int fetchedAtMs) async {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await prefs.setString(
        cacheKey,
        jsonEncode({
          'config': config.toMap(),
          'fetchedAtMs': fetchedAtMs,
          'schemaVersion': config.schemaVersion,
        }),
      );
    } catch (e) {
      // Cache persistence is best-effort; the in-memory config still
      // applies for this session.
      debugPrint('RemoteConfigRepository: cache write failed: $e');
    }
  }
}
