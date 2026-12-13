import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/features/remote_config/domain/remote_app_config.dart';

class _FakeTimestamp {
  const _FakeTimestamp(this.millisecondsSinceEpoch);
  final int millisecondsSinceEpoch;
}

void main() {
  final updatedAt = DateTime.utc(2026, 12, 1, 10, 30);
  final expires = DateTime.utc(2027, 1, 1);
  final returnAt = DateTime.utc(2026, 12, 20, 8);

  Map<String, dynamic> validMap() => {
    'schemaVersion': 1,
    'maintenanceEnabled': false,
    'maintenanceMessage': 'Scheduled maintenance',
    'maintenanceReturnAt': returnAt.millisecondsSinceEpoch,
    'latestVersionName': '1.2.0',
    'latestVersionCode': 120,
    'minSupportedVersionCode': 100,
    'policyExpiresAt': expires.millisecondsSinceEpoch,
    'apkUrl': 'https://example.com/app-release.apk',
    'updateMessage': 'Bug fixes and polish',
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  group('RemoteAppConfig parsing', () {
    test('parses a complete valid document', () {
      final config = RemoteAppConfig.tryParse(validMap());
      expect(config, isNotNull);
      expect(config!.schemaVersion, 1);
      expect(config.isSupportedSchema, isTrue);
      expect(config.maintenanceEnabled, isFalse);
      expect(config.maintenanceReturnAt, returnAt);
      expect(config.latestVersionCode, 120);
      expect(config.minSupportedVersionCode, 100);
      expect(config.policyExpiresAt, expires);
      expect(config.updateMessage, 'Bug fixes and polish');
      expect(config.updatedAt, updatedAt);
      expect(config.hasValidHttpsApkUrl, isTrue);
    });

    test('round-trips through toMap with optional fields present', () {
      final config = RemoteAppConfig.tryParse(validMap())!;
      expect(RemoteAppConfig.tryParse(config.toMap()), config);
    });

    test('round-trips with null return time and no update message', () {
      final map = validMap()
        ..['maintenanceReturnAt'] = null
        ..remove('updateMessage');
      final config = RemoteAppConfig.tryParse(map)!;
      expect(config.maintenanceReturnAt, isNull);
      expect(config.updateMessage, isNull);
      expect(RemoteAppConfig.tryParse(config.toMap()), config);
    });

    test('accepts DateTime and duck-typed timestamp values', () {
      final map = validMap()
        ..['policyExpiresAt'] = expires
        ..['updatedAt'] = _FakeTimestamp(updatedAt.millisecondsSinceEpoch)
        ..['maintenanceReturnAt'] = _FakeTimestamp(
          returnAt.millisecondsSinceEpoch,
        );
      final config = RemoteAppConfig.tryParse(map);
      expect(config, isNotNull);
      expect(config!.policyExpiresAt, expires);
      expect(config.updatedAt, updatedAt);
      expect(config.maintenanceReturnAt, returnAt);
    });

    test('ignores unknown extra keys', () {
      final map = validMap()..['futureField'] = {'anything': true};
      expect(RemoteAppConfig.tryParse(map), isNotNull);
    });

    test('fromMap throws FormatException on malformed documents', () {
      expect(
        () => RemoteAppConfig.fromMap({'schemaVersion': 'one'}),
        throwsFormatException,
      );
      expect(RemoteAppConfig.fromMap(validMap()).schemaVersion, 1);
    });

    test('rejects null and incomplete documents', () {
      expect(RemoteAppConfig.tryParse(null), isNull);
      for (final key in [
        'schemaVersion',
        'maintenanceEnabled',
        'maintenanceMessage',
        'latestVersionName',
        'latestVersionCode',
        'minSupportedVersionCode',
        'policyExpiresAt',
        'apkUrl',
        'updatedAt',
      ]) {
        final map = validMap()..remove(key);
        expect(
          RemoteAppConfig.tryParse(map),
          isNull,
          reason: 'missing $key must be malformed',
        );
      }
    });

    test('rejects wrongly typed fields', () {
      final cases = <String, Object?>{
        'schemaVersion': '1',
        'maintenanceEnabled': 'false',
        'maintenanceMessage': 42,
        'latestVersionName': 120,
        'latestVersionCode': 1.5,
        'minSupportedVersionCode': true,
        'policyExpiresAt': 'tomorrow',
        'apkUrl': 42,
        'updatedAt': 'yesterday',
        'maintenanceReturnAt': 'soon',
        'updateMessage': 7,
      };
      for (final entry in cases.entries) {
        final map = validMap()..[entry.key] = entry.value;
        expect(
          RemoteAppConfig.tryParse(map),
          isNull,
          reason: '${entry.key} (${entry.value}) must be malformed',
        );
      }
    });

    test('present-but-null optional updateMessage is malformed', () {
      final map = validMap()..['updateMessage'] = null;
      expect(RemoteAppConfig.tryParse(map), isNull);
    });

    test('enforces rules-mirroring length bounds', () {
      final tooLongMessage = validMap()..['maintenanceMessage'] = 'x' * 301;
      expect(RemoteAppConfig.tryParse(tooLongMessage), isNull);

      final atLimitMessage = validMap()..['maintenanceMessage'] = 'x' * 300;
      expect(RemoteAppConfig.tryParse(atLimitMessage), isNotNull);

      final longName = validMap()..['latestVersionName'] = 'v' * 33;
      expect(RemoteAppConfig.tryParse(longName), isNull);

      final emptyName = validMap()..['latestVersionName'] = '';
      expect(RemoteAppConfig.tryParse(emptyName), isNull);

      final longUpdate = validMap()..['updateMessage'] = 'u' * 301;
      expect(RemoteAppConfig.tryParse(longUpdate), isNull);

      final longUrl = validMap()
        ..['apkUrl'] = 'https://example.com/${'a' * 500}';
      expect(RemoteAppConfig.tryParse(longUrl), isNull);
    });

    test('copyWith can set and clear nullable fields', () {
      final config = RemoteAppConfig.tryParse(validMap())!;
      final cleared = config.copyWith(
        maintenanceReturnAt: null,
        updateMessage: null,
      );
      expect(cleared.maintenanceReturnAt, isNull);
      expect(cleared.updateMessage, isNull);
      expect(cleared.latestVersionCode, config.latestVersionCode);

      final later = DateTime.utc(2027, 2, 1);
      final changed = cleared.copyWith(
        maintenanceReturnAt: later,
        updateMessage: 'Now with notes',
        maintenanceEnabled: true,
      );
      expect(changed.maintenanceReturnAt, later);
      expect(changed.updateMessage, 'Now with notes');
      expect(changed.maintenanceEnabled, isTrue);
    });
  });

  group('RemoteAppConfig.isValidHttpsApkUrl', () {
    test('accepts well-formed HTTPS URLs', () {
      expect(
        RemoteAppConfig.isValidHttpsApkUrl(
          'https://github.com/owner/repo/releases/download/v1.2.0/app-release.apk',
        ),
        isTrue,
      );
      expect(
        RemoteAppConfig.isValidHttpsApkUrl('https://example.com/a.apk'),
        isTrue,
      );
      expect(
        RemoteAppConfig.isValidHttpsApkUrl('https://example.com:8443/a.apk'),
        isTrue,
      );
    });

    test('rejects missing, insecure, or hostless values without throwing', () {
      for (final value in [
        '',
        'http://example.com/app.apk',
        'https://',
        'https://exa mple.com/app.apk',
        'https://exa_mple.com/app.apk',
        'https://-bad.example.com/app.apk',
        'ws://example.com/app.apk',
        'example.com/app.apk',
      ]) {
        expect(
          RemoteAppConfig.isValidHttpsApkUrl(value),
          isFalse,
          reason: '"$value" must be invalid',
        );
      }
    });
  });
}
