import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Source of the installed app version (Android `versionCode` /
/// `versionName`). Implementations must fail soft: return null instead
/// of throwing when the information is unavailable, so callers can
/// fail open.
abstract interface class InstalledVersionSource {
  Future<int?> loadVersionCode();
  Future<String?> loadVersionName();
}

/// [InstalledVersionSource] backed by `package_info_plus`, which reads
/// the built APK/AAB manifest values on Android.
class PackageInfoInstalledVersionSource implements InstalledVersionSource {
  PackageInfo? _info;
  bool _loadAttempted = false;

  Future<PackageInfo?> _load() async {
    if (_loadAttempted) return _info;
    _loadAttempted = true;
    try {
      _info = await PackageInfo.fromPlatform();
    } catch (e) {
      debugPrint('InstalledVersionSource: PackageInfo unavailable: $e');
      _info = null;
    }
    return _info;
  }

  @override
  Future<int?> loadVersionCode() async {
    final info = await _load();
    if (info == null) return null;
    return int.tryParse(info.buildNumber);
  }

  @override
  Future<String?> loadVersionName() async {
    final info = await _load();
    final version = info?.version.trim();
    return (version == null || version.isEmpty) ? null : version;
  }
}
