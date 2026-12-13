import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

/// 浮点输出、音量均衡和均衡器，都是 mpv 里带 `@kanade` 标签的设置。
/// 开关的当前值从 [float]、[eqEnabled]、[eqBands] 读，真正执行时才读，连着改几次只按最后的值改。
/// 改失败时通过 [onFloatFailed]、[onEqFailed] 告诉调用方实际生效的状态。
class MpvAudioEffects {
  MpvAudioEffects(
    this._player, {
    required this.float,
    required this.eqEnabled,
    required this.eqBands,
    required this.eqFrequencies,
    required this.onFloatFailed,
    required this.onEqFailed,
  });

  final Player _player;
  final bool Function() float;
  final bool Function() eqEnabled;
  final List<double> Function() eqBands;
  final List<int> eqFrequencies;
  final void Function(bool applied) onFloatFailed;
  final void Function(bool applied) onEqFailed;

  /// 依次改浮点滤镜；开新歌前等它改完，免得音频输出按旧格式建起来。
  Future<void> _floatFilter = Future.value();
  bool _floatFilterOn = false;
  bool _aoReloadPending = false;

  void queueFloat({bool reload = false}) =>
      _floatFilter = _floatFilter.then((_) => _applyFloat(reload: reload));

  /// 开新歌前调用：等浮点滤镜改完，有留到换歌时的音频输出重建就做掉。
  Future<void> beforeOpen() async {
    await _floatFilter;
    if (_aoReloadPending) await _reloadAo();
  }

  // 不用 audio-format：设成 float 后再也改不回自动。
  // 只加减带标签的这一个滤镜，不动 af 里别的。
  Future<void> _applyFloat({bool reload = false}) async {
    final native = _player.platform;
    final on = float();
    if (native is! NativePlayer || on == _floatFilterOn) return;
    try {
      await native.command(
        on
            ? ['af', 'add', '@kanadefloat:format=format=float']
            : ['af', 'remove', '@kanadefloat'],
      );
      _floatFilterOn = on;
    } catch (e) {
      debugPrint('float output filter failed: $e');
      onFloatFailed(_floatFilterOn);
      return;
    }
    if (!reload) return;
    // 已经开着的音频输出会沿用原来的格式，要重建一次才换过来；
    // 正在放就留到换歌时再重建，免得当场断音
    if (_player.state.playing) {
      _aoReloadPending = true;
    } else {
      await _reloadAo();
    }
  }

  // mpv 默认不读回放增益标签，这时 replaygain-fallback 就是固定要调的分贝数，改了当场生效。
  // 不用 af 滤镜：这个 libmpv 里没有 ffmpeg 的 volume。
  Future<void> applyGain(double db) async {
    final native = _player.platform;
    if (native is! NativePlayer) return;
    try {
      await native.setProperty('replaygain-fallback', db.toStringAsFixed(2));
    } catch (e) {
      debugPrint('volume normalize failed: $e');
    }
  }

  Future<void> _eqFilter = Future.value();

  /// af 里现在的均衡器滤镜图，没加是 null。
  String? _eqGraphApplied;

  void queueEq() => _eqFilter = _eqFilter.then((_) => _applyEq());

  Timer? _eqThrottle;

  /// 拖动均衡器滑条时每帧都会调。放着歌每换一次滤镜都可能顿一下，
  /// 拖动时最多 0.1 秒换一次，停手后再补上最后的值。
  void throttleEq() {
    if (_eqThrottle != null) return;
    queueEq();
    _eqThrottle = Timer(const Duration(milliseconds: 100), () {
      _eqThrottle = null;
      queueEq();
    });
  }

  void dispose() => _eqThrottle?.cancel();

  // 十段放在一个 lavfi 滤镜图里：拆成十个 mpv 滤镜时，s16 的歌到第三段就因声道布局出错被停用。
  // af-command 会发给图里每个滤镜，没法只改一段，所以改了就用同标签的 af add 把整个图换掉。
  // 这个 ffmpeg 没有 aresample，图里转不了格式，先用 mpv 的 format 转成滤镜要的平面浮点。
  Future<void> _applyEq() async {
    final native = _player.platform;
    if (native is! NativePlayer) return;
    final bands = eqBands();
    final graph = eqEnabled()
        ? '@kanadeeq:lavfi=[${[for (var i = 0; i < bands.length; i++) 'equalizer=f=${eqFrequencies[i]}:t=o:w=1'
                ':g=${bands[i].toStringAsFixed(1)}:r=f32'].join(',')}]'
        : null;
    if (graph == _eqGraphApplied) return;
    try {
      await native.command(switch ((graph, _eqGraphApplied)) {
        (null, _) => ['af', 'remove', '@kanadeeqfmt,@kanadeeq'],
        (final g?, null) => [
          'af',
          'add',
          '@kanadeeqfmt:format=format=floatp,$g',
        ],
        (final g?, _) => ['af', 'add', g],
      });
      _eqGraphApplied = graph;
    } catch (e) {
      debugPrint('equalizer filter failed: $e');
      // 开关跟着 af 里实际有没有均衡器走，免得显示开着却没声音变化
      onEqFailed(_eqGraphApplied != null);
    }
  }

  Future<void> _reloadAo() async {
    _aoReloadPending = false;
    final native = _player.platform;
    if (native is! NativePlayer) return;
    try {
      await native.command(['ao-reload']);
    } catch (e) {
      debugPrint('ao-reload failed: $e');
    }
  }
}
