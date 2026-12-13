import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum NotebookSfx { penTap, paperFlip, winChime, errorBuzz }

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.light,
    this.soundEnabled = true,
    this.hapticsEnabled = true,
    this.reducedMotion = false,
  });

  final ThemeMode themeMode;
  final bool soundEnabled;
  final bool hapticsEnabled;
  final bool reducedMotion;

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? soundEnabled,
    bool? hapticsEnabled,
    bool? reducedMotion,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
      reducedMotion: reducedMotion ?? this.reducedMotion,
    );
  }
}

class SettingsNotifier extends StateNotifier<AppSettings> {
  SettingsNotifier(this._prefs) : super(_load(_prefs));

  final SharedPreferences? _prefs;

  static const _kTheme = 'nb_theme_mode';
  static const _kSound = 'nb_sound_enabled';
  static const _kHaptics = 'nb_haptics_enabled';
  static const _kReducedMotion = 'nb_reduced_motion';

  static AppSettings _load(SharedPreferences? prefs) {
    if (prefs == null) return const AppSettings();
    final themeStr = prefs.getString(_kTheme) ?? 'light';
    final themeMode = ThemeMode.values.firstWhere(
      (e) => e.name == themeStr,
      orElse: () => ThemeMode.light,
    );
    return AppSettings(
      themeMode: themeMode,
      soundEnabled: prefs.getBool(_kSound) ?? true,
      hapticsEnabled: prefs.getBool(_kHaptics) ?? true,
      reducedMotion: prefs.getBool(_kReducedMotion) ?? false,
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await _prefs?.setString(_kTheme, mode.name);
  }

  Future<void> setSoundEnabled(bool enabled) async {
    state = state.copyWith(soundEnabled: enabled);
    await _prefs?.setBool(_kSound, enabled);
  }

  Future<void> setHapticsEnabled(bool enabled) async {
    state = state.copyWith(hapticsEnabled: enabled);
    await _prefs?.setBool(_kHaptics, enabled);
  }

  Future<void> setReducedMotion(bool enabled) async {
    state = state.copyWith(reducedMotion: enabled);
    await _prefs?.setBool(_kReducedMotion, enabled);
  }
}

final sharedPreferencesProvider = Provider<SharedPreferences?>((ref) => null);

final settingsProvider =
    StateNotifierProvider<SettingsNotifier, AppSettings>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return SettingsNotifier(prefs);
});

class FeedbackService {
  FeedbackService(this._ref);

  final Ref _ref;
  AudioPlayer? _player;

  AudioPlayer _ensurePlayer() {
    return _player ??= AudioPlayer()..setReleaseMode(ReleaseMode.stop);
  }

  Future<void> playTap() async {
    await _play(NotebookSfx.penTap);
    await hapticLight();
  }

  Future<void> playFlip() async {
    await _play(NotebookSfx.paperFlip);
    await hapticLight();
  }

  Future<void> playWin() async {
    await _play(NotebookSfx.winChime);
    await hapticMedium();
  }

  Future<void> playError() async {
    await _play(NotebookSfx.errorBuzz);
    await hapticHeavy();
  }

  Future<void> _play(NotebookSfx sfx) async {
    final settings = _ref.read(settingsProvider);
    if (!settings.soundEnabled) return;
    final asset = switch (sfx) {
      NotebookSfx.penTap => 'sounds/pen_tap.wav',
      NotebookSfx.paperFlip => 'sounds/paper_flip.wav',
      NotebookSfx.winChime => 'sounds/win_chime.wav',
      NotebookSfx.errorBuzz => 'sounds/error_buzz.wav',
    };
    try {
      await _ensurePlayer().play(AssetSource(asset), volume: 0.45);
    } catch (_) {
      // Ignore audio errors on headless test environments or muted web contexts.
    }
  }

  Future<void> hapticLight() async {
    if (!_ref.read(settingsProvider).hapticsEnabled) return;
    try {
      await HapticFeedback.lightImpact();
    } catch (_) {}
  }

  Future<void> hapticMedium() async {
    if (!_ref.read(settingsProvider).hapticsEnabled) return;
    try {
      await HapticFeedback.mediumImpact();
    } catch (_) {}
  }

  Future<void> hapticHeavy() async {
    if (!_ref.read(settingsProvider).hapticsEnabled) return;
    try {
      await HapticFeedback.heavyImpact();
    } catch (_) {}
  }

  void dispose() {
    _player?.dispose();
  }
}

final feedbackServiceProvider = Provider<FeedbackService>((ref) {
  final service = FeedbackService(ref);
  ref.onDispose(service.dispose);
  return service;
});
