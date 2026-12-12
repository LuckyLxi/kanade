import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../src/rust/api/music.dart' as api;

/// 音量、播放过渡和音效设置。只存值，[PlayerController] 监听后交给播放器。
class AudioSettings extends ChangeNotifier {
  static const _volumeKey = 'volume';
  static const _fadeKey = 'song_fade_seconds';
  static const _floatOutputKey = 'audio_float_output';
  static const _normalizeVolumeKey = 'volume_normalize';
  static const _eqEnabledKey = 'eq_enabled';
  static const _eqBandsKey = 'eq_bands';

  /// 均衡器每段的中心频率（Hz），一段一个倍频程。
  static const eqFrequencies = [
    31,
    62,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000,
  ];
  static const eqMaxDb = 12.0;

  /// 音量 0–100，重启后恢复上次的值。
  double volume = (double.tryParse(api.getPref(key: _volumeKey) ?? '') ?? 100)
      .clamp(0, 100);

  /// 播放过渡时长；暂停和继续时的渐变最多 1 秒。
  Duration fade = Duration(
    seconds: int.tryParse(api.getPref(key: _fadeKey) ?? '') ?? 0,
  );

  /// 以 32 位浮点格式交给系统音频输出。Windows 共享模式本来就是浮点，只在 Android 上有用。
  bool floatOutput =
      Platform.isAndroid && api.getPref(key: _floatOutputKey) == 'true';

  /// 按 QQ 音乐给的响度修正值把每首歌调到差不多响，见 [Song.gainDb]。
  bool normalizeVolume = api.getPref(key: _normalizeVolumeKey) == 'true';

  bool eqEnabled = api.getPref(key: _eqEnabledKey) == 'true';

  /// 每段的增益（dB），和 [eqFrequencies] 一一对应。
  List<double> eqBands = _readEqBands();

  static List<double> _readEqBands() {
    final saved = api.getPref(key: _eqBandsKey)?.split(',');
    final bands = saved?.map(double.tryParse).toList();
    if (bands == null ||
        bands.length != eqFrequencies.length ||
        bands.contains(null)) {
      return List.filled(eqFrequencies.length, 0);
    }
    return [for (final b in bands) b!.clamp(-eqMaxDb, eqMaxDb)];
  }

  Timer? _volumeSave;
  Timer? _eqSave;

  void setVolume(double v) {
    volume = v.clamp(0, 100);
    // 拖动音量时每帧都会调到这里，停下来再写库
    _volumeSave?.cancel();
    _volumeSave = Timer(const Duration(milliseconds: 400), _saveVolume);
    notifyListeners();
  }

  void _saveVolume() {
    _volumeSave = null;
    api.setPref(key: _volumeKey, value: volume.toStringAsFixed(1));
  }

  void setFade(Duration d) {
    fade = d;
    api.setPref(key: _fadeKey, value: '${d.inSeconds}');
    notifyListeners();
  }

  void setFloatOutput(bool v) {
    floatOutput = v;
    api.setPref(key: _floatOutputKey, value: '$v');
    notifyListeners();
  }

  void setNormalizeVolume(bool v) {
    normalizeVolume = v;
    api.setPref(key: _normalizeVolumeKey, value: '$v');
    notifyListeners();
  }

  void setEqEnabled(bool v) {
    if (eqEnabled == v) return;
    eqEnabled = v;
    api.setPref(key: _eqEnabledKey, value: '$v');
    notifyListeners();
  }

  /// 拖动滑条时每帧都会调。
  void setEqBands(List<double> bands) {
    eqBands = List.of(bands);
    _eqSave?.cancel();
    _eqSave = Timer(const Duration(milliseconds: 400), _saveEqBands);
    notifyListeners();
  }

  void _saveEqBands() {
    _eqSave = null;
    api.setPref(
      key: _eqBandsKey,
      value: eqBands.map((b) => b.toStringAsFixed(1)).join(','),
    );
  }

  @override
  void dispose() {
    if (_volumeSave != null) {
      _volumeSave!.cancel();
      _saveVolume();
    }
    if (_eqSave != null) {
      _eqSave!.cancel();
      _saveEqBands();
    }
    super.dispose();
  }
}
