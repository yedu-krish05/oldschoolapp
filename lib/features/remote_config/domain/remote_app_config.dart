import 'package:equatable/equatable.dart';

/// Immutable snapshot of the remotely published app configuration
/// (`appConfig/remote` in Firestore, Phase 17.1 schema).
///
/// This is a pure domain model: it performs no network, Firestore,
/// persistence, or platform access. A future repository layer converts
/// Firestore `Timestamp` values to [DateTime] before parsing (or relies on
/// the duck-typed handling in [RemoteAppConfig.tryParse]).
///
/// `updatedBy` from the document is intentionally not modeled here; it is
/// enforced by security rules at write time and is not needed for policy
/// evaluation.
class RemoteAppConfig extends Equatable {
  const RemoteAppConfig({
    required this.schemaVersion,
    required this.maintenanceEnabled,
    required this.maintenanceMessage,
    required this.maintenanceReturnAt,
    required this.latestVersionName,
    required this.latestVersionCode,
    required this.minSupportedVersionCode,
    required this.policyExpiresAt,
    required this.apkUrl,
    this.updateMessage,
    required this.updatedAt,
  });

  /// The only schema version this build understands. Anything else must
  /// fail open (see `evaluateRemotePolicy`).
  static const int supportedSchemaVersion = 1;

  // Bounds mirroring the Phase 17.1 Firestore validation rules.
  static const int maxMaintenanceMessageLength = 300;
  static const int maxLatestVersionNameLength = 32;
  static const int maxUpdateMessageLength = 300;
  static const int maxApkUrlLength = 500;

  final int schemaVersion;
  final bool maintenanceEnabled;
  final String maintenanceMessage;

  /// When maintenance is scheduled to end, or null for indefinite
  /// maintenance (while the policy itself is valid).
  final DateTime? maintenanceReturnAt;

  final String latestVersionName;
  final int latestVersionCode;
  final int minSupportedVersionCode;

  /// After this instant the policy must no longer be enforced (maintenance
  /// and mandatory updates stop; optional update offers may continue).
  final DateTime policyExpiresAt;

  /// Raw APK URL as published. May be empty or malformed in a broken
  /// document; use [hasValidHttpsApkUrl] before offering any download.
  final String apkUrl;

  final String? updateMessage;
  final DateTime updatedAt;

  bool get isSupportedSchema => schemaVersion == supportedSchemaVersion;

  bool get hasValidHttpsApkUrl => isValidHttpsApkUrl(apkUrl);

  /// Structural validity of an APK URL: an `https://` URL with a non-empty
  /// host within the length bound. Never throws.
  static bool isValidHttpsApkUrl(String value) {
    if (value.isEmpty || value.length < 10 || value.length > maxApkUrlLength) {
      return false;
    }
    if (value.contains(RegExp(r'\s'))) return false;
    if (!RegExp(
      r'^https://[A-Za-z0-9][A-Za-z0-9.-]*[A-Za-z0-9](:[0-9]+)?(/\S*)?$',
    ).hasMatch(value)) {
      return false;
    }
    if (!value.startsWith('https://')) return false;
    final uri = Uri.tryParse(value);
    return uri != null && uri.host.isNotEmpty;
  }

  /// Parses [map] (Firestore document data or cached JSON) into a config,
  /// returning null when required fields are missing or malformed.
  ///
  /// Timestamps may be [DateTime] instances, epoch-millisecond integers,
  /// or duck-typed timestamp objects exposing `millisecondsSinceEpoch`
  /// (e.g. Firestore `Timestamp` without importing it here).
  ///
  /// Unknown extra keys are ignored for forward compatibility. Range
  /// checks that make a *policy* invalid (e.g. min version greater than
  /// latest) are left to the policy evaluator, which fails open.
  static RemoteAppConfig? tryParse(Map<String, dynamic>? map) {
    if (map == null) return null;

    final schemaVersion = _asInt(map['schemaVersion']);
    final maintenanceEnabled = _asBool(map['maintenanceEnabled']);
    final maintenanceMessage = _asString(
      map['maintenanceMessage'],
      maxLength: maxMaintenanceMessageLength,
    );
    final maintenanceReturnAt = _asNullableDateTime(
      map['maintenanceReturnAt'],
      present: map.containsKey('maintenanceReturnAt'),
    );
    final latestVersionName = _asString(
      map['latestVersionName'],
      minLength: 1,
      maxLength: maxLatestVersionNameLength,
    );
    final latestVersionCode = _asInt(map['latestVersionCode']);
    final minSupportedVersionCode = _asInt(map['minSupportedVersionCode']);
    final policyExpiresAt = _asDateTime(map['policyExpiresAt']);
    final apkUrl = _asString(map['apkUrl'], maxLength: maxApkUrlLength);
    final updateMessage = map.containsKey('updateMessage')
        ? _asString(map['updateMessage'], maxLength: maxUpdateMessageLength)
        : null;
    final updatedAt = _asDateTime(map['updatedAt']);

    if (schemaVersion == null ||
        maintenanceEnabled == null ||
        maintenanceMessage == null ||
        latestVersionName == null ||
        latestVersionCode == null ||
        minSupportedVersionCode == null ||
        policyExpiresAt == null ||
        apkUrl == null ||
        updatedAt == null) {
      return null;
    }
    // Sentinel distinction: a present-but-malformed updateMessage must
    // reject the document; an absent one is fine.
    if (map.containsKey('updateMessage') && updateMessage == null) {
      return null;
    }
    // A present maintenanceReturnAt must be null or a valid timestamp.
    if (map.containsKey('maintenanceReturnAt') &&
        map['maintenanceReturnAt'] != null &&
        maintenanceReturnAt == null) {
      return null;
    }

    return RemoteAppConfig(
      schemaVersion: schemaVersion,
      maintenanceEnabled: maintenanceEnabled,
      maintenanceMessage: maintenanceMessage,
      maintenanceReturnAt: maintenanceReturnAt,
      latestVersionName: latestVersionName,
      latestVersionCode: latestVersionCode,
      minSupportedVersionCode: minSupportedVersionCode,
      policyExpiresAt: policyExpiresAt,
      apkUrl: apkUrl,
      updateMessage: updateMessage,
      updatedAt: updatedAt,
    );
  }

  /// Strict variant of [tryParse] for trusted internal data.
  factory RemoteAppConfig.fromMap(Map<String, dynamic> map) {
    final parsed = tryParse(map);
    if (parsed == null) {
      throw FormatException('Malformed RemoteAppConfig document: $map');
    }
    return parsed;
  }

  Map<String, dynamic> toMap() => {
    'schemaVersion': schemaVersion,
    'maintenanceEnabled': maintenanceEnabled,
    'maintenanceMessage': maintenanceMessage,
    'maintenanceReturnAt': maintenanceReturnAt?.millisecondsSinceEpoch,
    'latestVersionName': latestVersionName,
    'latestVersionCode': latestVersionCode,
    'minSupportedVersionCode': minSupportedVersionCode,
    'policyExpiresAt': policyExpiresAt.millisecondsSinceEpoch,
    'apkUrl': apkUrl,
    if (updateMessage != null) 'updateMessage': updateMessage,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  static const Object _unset = Object();

  RemoteAppConfig copyWith({
    int? schemaVersion,
    bool? maintenanceEnabled,
    String? maintenanceMessage,
    Object? maintenanceReturnAt = _unset,
    String? latestVersionName,
    int? latestVersionCode,
    int? minSupportedVersionCode,
    DateTime? policyExpiresAt,
    String? apkUrl,
    Object? updateMessage = _unset,
    DateTime? updatedAt,
  }) {
    return RemoteAppConfig(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      maintenanceEnabled: maintenanceEnabled ?? this.maintenanceEnabled,
      maintenanceMessage: maintenanceMessage ?? this.maintenanceMessage,
      maintenanceReturnAt: identical(maintenanceReturnAt, _unset)
          ? this.maintenanceReturnAt
          : maintenanceReturnAt as DateTime?,
      latestVersionName: latestVersionName ?? this.latestVersionName,
      latestVersionCode: latestVersionCode ?? this.latestVersionCode,
      minSupportedVersionCode:
          minSupportedVersionCode ?? this.minSupportedVersionCode,
      policyExpiresAt: policyExpiresAt ?? this.policyExpiresAt,
      apkUrl: apkUrl ?? this.apkUrl,
      updateMessage: identical(updateMessage, _unset)
          ? this.updateMessage
          : updateMessage as String?,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    schemaVersion,
    maintenanceEnabled,
    maintenanceMessage,
    maintenanceReturnAt,
    latestVersionName,
    latestVersionCode,
    minSupportedVersionCode,
    policyExpiresAt,
    apkUrl,
    updateMessage,
    updatedAt,
  ];
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num && value == value.truncateToDouble()) {
    return value.toInt();
  }
  return null;
}

bool? _asBool(Object? value) => value is bool ? value : null;

String? _asString(Object? value, {int minLength = 0, required int maxLength}) {
  if (value is! String) return null;
  if (value.length < minLength || value.length > maxLength) return null;
  return value;
}

DateTime? _asDateTime(Object? value) {
  if (value is DateTime) return value;
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true);
  }
  // Duck-typed Firestore Timestamp (millisecondsSinceEpoch getter).
  try {
    final dynamic dyn = value;
    final ms = dyn.millisecondsSinceEpoch;
    if (ms is num) {
      return DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true);
    }
  } catch (_) {
    // Not a timestamp-like value.
  }
  return null;
}

DateTime? _asNullableDateTime(Object? value, {required bool present}) {
  if (!present || value == null) return null;
  return _asDateTime(value);
}
