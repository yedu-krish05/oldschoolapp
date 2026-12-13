import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/remote_config/domain/remote_app_config.dart';
import 'package:the_notebook_club/features/remote_config/domain/remote_app_policy.dart';

void main() {
  final now = DateTime.utc(2026, 12, 13, 12);
  final expires = DateTime.utc(2027, 1, 1);
  final futureReturn = DateTime.utc(2026, 12, 20, 8);
  final pastReturn = DateTime.utc(2026, 12, 1, 8);

  RemoteAppConfig buildConfig({
    int schemaVersion = 1,
    bool maintenanceEnabled = false,
    String maintenanceMessage = 'Scheduled maintenance',
    DateTime? maintenanceReturnAt,
    String latestVersionName = '2.0.0',
    int latestVersionCode = 20,
    int minSupportedVersionCode = 10,
    DateTime? policyExpiresAt,
    String apkUrl = 'https://example.com/app-release.apk',
    String? updateMessage,
  }) {
    return RemoteAppConfig(
      schemaVersion: schemaVersion,
      maintenanceEnabled: maintenanceEnabled,
      maintenanceMessage: maintenanceMessage,
      maintenanceReturnAt: maintenanceReturnAt,
      latestVersionName: latestVersionName,
      latestVersionCode: latestVersionCode,
      minSupportedVersionCode: minSupportedVersionCode,
      policyExpiresAt: policyExpiresAt ?? expires,
      apkUrl: apkUrl,
      updateMessage: updateMessage,
      updatedAt: DateTime.utc(2026, 12, 1),
    );
  }

  RemotePolicyResult evaluate(
    RemoteAppConfig? config,
    int installed, {
    DateTime? at,
    bool cached = false,
  }) {
    return evaluateRemotePolicy(
      config: config,
      installedVersionCode: installed,
      now: at ?? now,
      isCachedConfig: cached,
    );
  }

  group('evaluateRemotePolicy outcomes', () {
    test('missing config allows normal use (fresh and cached)', () {
      expect(evaluate(null, 1).decision, RemotePolicyDecision.allow);
      expect(
        evaluate(null, 1, cached: true).decision,
        RemotePolicyDecision.allow,
      );
    });

    test('unsupported schema versions fail open', () {
      for (final schema in [0, 2, 99]) {
        final result = evaluate(
          buildConfig(
            schemaVersion: schema,
            maintenanceEnabled: true,
            minSupportedVersionCode: 10,
          ),
          1,
        );
        expect(
          result.decision,
          RemotePolicyDecision.allow,
          reason: 'schema $schema must fail open',
        );
        expect(result.isBlocking, isFalse);
      }
    });

    test('invalid version ranges fail open', () {
      expect(
        evaluate(
          buildConfig(latestVersionCode: 0, minSupportedVersionCode: 0),
          0,
        ).decision,
        RemotePolicyDecision.allow,
      );
      expect(
        evaluate(
          buildConfig(latestVersionCode: 10, minSupportedVersionCode: 20),
          1,
        ).decision,
        RemotePolicyDecision.allow,
      );
      expect(
        evaluate(buildConfig(minSupportedVersionCode: 0), 0).decision,
        RemotePolicyDecision.allow,
      );
    });

    test('current or newer installed versions allow normally', () {
      expect(evaluate(buildConfig(), 20).decision, RemotePolicyDecision.allow);
      expect(evaluate(buildConfig(), 21).decision, RemotePolicyDecision.allow);
      expect(
        evaluate(buildConfig(), 9999).decision,
        RemotePolicyDecision.allow,
      );
    });

    test('optional update between minimum (inclusive) and latest', () {
      // Boundary: exactly at minimum is supported, but outdated.
      expect(
        evaluate(buildConfig(), 10).decision,
        RemotePolicyDecision.optionalUpdate,
      );
      expect(
        evaluate(buildConfig(), 19).decision,
        RemotePolicyDecision.optionalUpdate,
      );
      final result = evaluate(buildConfig(), 10);
      expect(result.isBlocking, isFalse);
      expect(result.hasValidApkUrl, isTrue);
      expect(result.config, isNotNull);
    });

    test('mandatory update below the minimum supported version', () {
      // Boundary: one below the minimum.
      final atNine = evaluate(buildConfig(), 9);
      expect(atNine.decision, RemotePolicyDecision.mandatoryUpdate);
      expect(atNine.isBlocking, isTrue);
      expect(
        evaluate(buildConfig(), 1).decision,
        RemotePolicyDecision.mandatoryUpdate,
      );
    });

    test('maintenance takes precedence over mandatory update', () {
      final result = evaluate(
        buildConfig(
          maintenanceEnabled: true,
          maintenanceReturnAt: futureReturn,
        ),
        1, // below minimum: would otherwise be mandatory
      );
      expect(result.decision, RemotePolicyDecision.maintenance);
      expect(result.isBlocking, isTrue);
    });

    test('indefinite maintenance (no return time) blocks while valid', () {
      final result = evaluate(
        buildConfig(maintenanceEnabled: true),
        20, // up to date: maintenance still wins
      );
      expect(result.decision, RemotePolicyDecision.maintenance);
    });

    test('elapsed maintenance return time ends maintenance', () {
      final config = buildConfig(
        maintenanceEnabled: true,
        maintenanceReturnAt: pastReturn,
      );
      expect(evaluate(config, 20).decision, RemotePolicyDecision.allow);
      expect(
        evaluate(config, 15).decision,
        RemotePolicyDecision.optionalUpdate,
      );
      expect(
        evaluate(config, 5).decision,
        RemotePolicyDecision.mandatoryUpdate,
      );
    });

    test('maintenance return boundary: exactly at return time has ended', () {
      final config = buildConfig(
        maintenanceEnabled: true,
        maintenanceReturnAt: futureReturn,
      );
      expect(
        evaluate(config, 20, at: futureReturn).decision,
        RemotePolicyDecision.allow,
      );
      expect(
        evaluate(
          config,
          20,
          at: futureReturn.subtract(const Duration(seconds: 1)),
        ).decision,
        RemotePolicyDecision.maintenance,
      );
    });
  });

  group('evaluateRemotePolicy expiry', () {
    test('expired policy does not enforce maintenance or mandatory', () {
      final after = expires.add(const Duration(seconds: 1));
      final maintenance = buildConfig(
        maintenanceEnabled: true,
        maintenanceReturnAt: futureReturn.add(const Duration(days: 30)),
      );
      expect(
        evaluate(maintenance, 20, at: after).decision,
        RemotePolicyDecision.allow,
      );
      // Below minimum but expired: downgrades to optional (still outdated).
      expect(
        evaluate(buildConfig(), 5, at: after).decision,
        RemotePolicyDecision.optionalUpdate,
      );
    });

    test('expiry boundary: exactly at policyExpiresAt is expired', () {
      final config = buildConfig(maintenanceEnabled: true);
      expect(
        evaluate(config, 20, at: expires).decision,
        RemotePolicyDecision.allow,
      );
      expect(
        evaluate(
          config,
          20,
          at: expires.subtract(const Duration(seconds: 1)),
        ).decision,
        RemotePolicyDecision.maintenance,
      );
      expect(
        evaluate(buildConfig(), 5, at: expires).decision,
        RemotePolicyDecision.optionalUpdate,
      );
    });

    test('optional update survives policy expiry', () {
      final after = expires.add(const Duration(days: 7));
      expect(
        evaluate(buildConfig(), 15, at: after).decision,
        RemotePolicyDecision.optionalUpdate,
      );
      expect(
        evaluate(buildConfig(), 20, at: after).decision,
        RemotePolicyDecision.allow,
      );
    });
  });

  group('evaluateRemotePolicy APK URL handling', () {
    test('invalid or empty APK URL never crashes and is flagged', () {
      for (final url in ['', 'http://example.com/app.apk', 'not a url']) {
        final mandatory = evaluate(buildConfig(apkUrl: url), 5);
        expect(
          mandatory.decision,
          RemotePolicyDecision.mandatoryUpdate,
          reason: 'url "$url"',
        );
        expect(mandatory.hasValidApkUrl, isFalse, reason: 'url "$url"');

        final optional = evaluate(buildConfig(apkUrl: url), 15);
        expect(
          optional.decision,
          RemotePolicyDecision.optionalUpdate,
          reason: 'url "$url"',
        );
        expect(optional.hasValidApkUrl, isFalse, reason: 'url "$url"');

        final current = evaluate(buildConfig(apkUrl: url), 20);
        expect(
          current.decision,
          RemotePolicyDecision.allow,
          reason: 'url "$url"',
        );
        expect(current.hasValidApkUrl, isFalse, reason: 'url "$url"');
      }
    });

    test('valid APK URL is flagged on every outcome', () {
      expect(evaluate(buildConfig(), 20).hasValidApkUrl, isTrue);
      expect(evaluate(buildConfig(), 5).hasValidApkUrl, isTrue);
      expect(evaluate(null, 5).hasValidApkUrl, isFalse);
    });
  });

  group('evaluateRemotePolicy cached vs fresh', () {
    test('cached and fresh configurations produce identical decisions', () {
      final scenarios = <(RemoteAppConfig?, int, DateTime)>[
        (null, 1, now),
        (buildConfig(), 20, now),
        (buildConfig(), 10, now),
        (buildConfig(), 9, now),
        (
          buildConfig(
            maintenanceEnabled: true,
            maintenanceReturnAt: futureReturn,
          ),
          1,
          now,
        ),
        (
          buildConfig(
            maintenanceEnabled: true,
            maintenanceReturnAt: pastReturn,
          ),
          5,
          now,
        ),
        (buildConfig(schemaVersion: 2), 1, now),
        (buildConfig(), 5, expires),
        (buildConfig(), 15, expires.add(const Duration(days: 1))),
      ];

      for (final (config, installed, at) in scenarios) {
        final fresh = evaluate(config, installed, at: at);
        final cached = evaluate(config, installed, at: at, cached: true);
        expect(
          cached.decision,
          fresh.decision,
          reason: 'installed=$installed at=$at cached=$cached',
        );
        expect(cached.isBlocking, fresh.isBlocking);
        expect(cached.hasValidApkUrl, fresh.hasValidApkUrl);
        expect(cached.isCachedConfig, isTrue);
        expect(fresh.isCachedConfig, isFalse);
      }
    });

    test('cached expired mandatory policy is not enforced', () {
      final after = expires.add(const Duration(hours: 1));
      expect(
        evaluate(buildConfig(), 1, at: after, cached: true).decision,
        RemotePolicyDecision.optionalUpdate,
      );
    });
  });
}
