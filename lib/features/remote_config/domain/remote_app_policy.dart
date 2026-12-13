import 'package:equatable/equatable.dart';

import 'package:the_notebook_club/features/remote_config/domain/remote_app_config.dart';

/// Outcome of evaluating a [RemoteAppConfig] against the installed app.
enum RemotePolicyDecision {
  /// Normal app use (no gate).
  allow,

  /// Maintenance mode is active and the policy is still valid.
  maintenance,

  /// Installed version is below the minimum supported version and the
  /// policy is still valid.
  mandatoryUpdate,

  /// A newer version exists but the installed version is still supported.
  optionalUpdate,
}

/// Typed result of [evaluateRemotePolicy].
///
/// [config] echoes the evaluated configuration (null when none was
/// supplied) so callers can render messages/URLs without re-fetching.
/// [hasValidApkUrl] reports whether [RemoteAppConfig.apkUrl] is a usable
/// HTTPS URL; an update decision with an invalid URL means “update
/// required/offered, but no usable download link was published” — callers
/// must show a message instead of attempting a download, and must never
/// synthesize a URL.
class RemotePolicyResult extends Equatable {
  const RemotePolicyResult({
    required this.decision,
    this.config,
    this.isCachedConfig = false,
    this.hasValidApkUrl = false,
  });

  final RemotePolicyDecision decision;
  final RemoteAppConfig? config;

  /// Whether [config] came from the on-device cache rather than a fresh
  /// fetch. Informational only: cached and fresh configurations follow
  /// exactly the same expiry and enforcement rules.
  final bool isCachedConfig;

  final bool hasValidApkUrl;

  /// True when the app must not proceed normally (maintenance or a
  /// mandatory update with a still-valid policy).
  bool get isBlocking =>
      decision == RemotePolicyDecision.maintenance ||
      decision == RemotePolicyDecision.mandatoryUpdate;

  @override
  List<Object?> get props => [decision, config, isCachedConfig, hasValidApkUrl];
}

/// Pure, deterministic policy evaluation. No I/O, no clocks besides the
/// injected [now], never throws for malformed configuration (fail open).
///
/// Rules, in order:
/// 1. Missing config, unsupported `schemaVersion`, or invalid version
///    ranges (`minSupportedVersionCode` outside `1..latestVersionCode`)
///    → [RemotePolicyDecision.allow].
/// 2. Expired policy (`now >= policyExpiresAt`) → maintenance and
///    mandatory updates are **not** enforced; an optional update may
///    still be offered when a newer version exists.
/// 3. Maintenance (while the policy is valid and the optional return
///    time has not elapsed) takes precedence over update prompts.
/// 4. Installed below `minSupportedVersionCode` → mandatory update.
/// 5. Installed below `latestVersionCode` → optional update.
/// 6. Otherwise → allow.
///
/// Cached configurations follow identical expiry/enforcement rules to
/// freshly fetched ones; [isCachedConfig] is carried through for
/// observability only.
RemotePolicyResult evaluateRemotePolicy({
  required RemoteAppConfig? config,
  required int installedVersionCode,
  required DateTime now,
  required bool isCachedConfig,
}) {
  RemotePolicyResult result(RemotePolicyDecision decision) {
    return RemotePolicyResult(
      decision: decision,
      config: config,
      isCachedConfig: isCachedConfig,
      hasValidApkUrl: config?.hasValidHttpsApkUrl ?? false,
    );
  }

  if (config == null) {
    return result(RemotePolicyDecision.allow);
  }
  if (!config.isSupportedSchema) {
    return result(RemotePolicyDecision.allow);
  }
  if (config.latestVersionCode < 1 ||
      config.minSupportedVersionCode < 1 ||
      config.minSupportedVersionCode > config.latestVersionCode) {
    return result(RemotePolicyDecision.allow);
  }

  final policyExpired = !now.isBefore(config.policyExpiresAt);

  if (!policyExpired && config.maintenanceEnabled) {
    final returnAt = config.maintenanceReturnAt;
    if (returnAt == null || now.isBefore(returnAt)) {
      return result(RemotePolicyDecision.maintenance);
    }
    // Return time has elapsed: maintenance is over, fall through to
    // update evaluation.
  }

  if (!policyExpired && installedVersionCode < config.minSupportedVersionCode) {
    return result(RemotePolicyDecision.mandatoryUpdate);
  }
  if (installedVersionCode < config.latestVersionCode) {
    return result(RemotePolicyDecision.optionalUpdate);
  }
  return result(RemotePolicyDecision.allow);
}
