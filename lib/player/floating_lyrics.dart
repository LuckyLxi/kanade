import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../settings/locale_controller.dart';
import '../settings/lyric_settings.dart';
import '../settings/lyrics_window_settings.dart';
import 'lyrics_feed.dart';
import 'player_controller.dart';

/// Android 悬浮歌词，把设置、歌词和进度推给原生的悬浮窗（FloatingLyrics.kt）。
/// 设置和 Windows 桌面歌词是同一份 [LyricsWindowSettings]。
class FloatingLyrics {
  FloatingLyrics._(this._p, this._settings, this._lyricSettings, this._locale) {
    _channel.setMethodCallHandler(_onCall);
    _p.addListener(_feed.push);
    _lyricSettings.addListener(_feed.push);
    _p.position.addListener(_feed.sync);
    _settings.addListener(_onSettings);
    _onSettings();
  }

  static const _channel = MethodChannel('kanade/lyrics');

  final PlayerController _p;
  final LyricsWindowSettings _settings;
  final LyricSettings _lyricSettings;
  final LocaleController _locale;
  late final _feed = LyricsFeed(_channel, _p, _lyricSettings, _locale);
  String? _config;

  static void attach(
    PlayerController p,
    LyricsWindowSettings settings,
    LyricSettings lyricSettings,
    LocaleController locale,
  ) {
    if (Platform.isAndroid) {
      FloatingLyrics._(p, settings, lyricSettings, locale);
    }
  }

  void _onSettings() {
    final config = _settings.lyricsConfig;
    final json = jsonEncode(config);
    if (json != _config) {
      _config = json;
      unawaited(_channel.invokeMethod('lyricsConfig', config));
    }
    _feed.push();
  }

  Future<void> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'lyricsState':
        _settings.applyLyricsState(call.arguments as Map);
      case 'action':
        switch (call.arguments as String) {
          case 'previous':
            await _p.previous();
          case 'toggle':
            await _p.toggle();
          case 'next':
            await _p.next();
        }
    }
  }
}
