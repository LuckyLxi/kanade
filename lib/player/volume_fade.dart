import 'dart:async';
import 'dart:math';

import 'package:media_kit/media_kit.dart';

/// 乘在用户音量上的两层渐变：按进度的开头渐强、结尾渐弱和手动切歌淡出，
/// 以及暂停、继续时的渐变。[fade] 是设置里的播放过渡时长，[volume] 是用户设的音量，都在用时才读。
class VolumeFade {
  VolumeFade(this._player, {required this.fade, required this.volume});

  final Player _player;
  final Duration Function() fade;
  final double Function() volume;

  /// 手动切歌时旧歌淡出最多这么久，免得点了下一首要等太久。
  static const _manualFadeOut = Duration(seconds: 1);

  /// 淡入淡出乘在 [volume] 上的系数（0–1），不改用户设的音量。
  double _gain = 1;

  /// 手动切歌正在淡出，或淡出完还没换上新歌：这时音量不再跟着进度走。
  bool _holdGain = false;
  Future<void>? _fadingOut;

  bool get holding => _holdGain;

  /// 按进度算淡入淡出系数：开头渐强，结尾渐弱。
  double _gainAt(Duration pos) {
    final f = fade().inMilliseconds;
    if (f == 0) return 1;
    final total = _player.state.duration.inMilliseconds;
    final ms = pos.inMilliseconds;
    final left = total > 0 ? total - ms : f;
    return (min(ms, left) / f).clamp(0.0, 1.0);
  }

  void _setGain(double g) {
    if (g == _gain) return;
    _gain = g;
    _applyVolume();
  }

  /// mpv 报进度的间隔比较稀，只在报进度时调音量会一级一级地跳。
  /// 淡入淡出区间里按上次报的进度加上经过的时间，每 16ms 算一次。
  Duration _fadePos = Duration.zero;
  final _fadeClock = Stopwatch()..start();
  Timer? _fadeTick;

  /// 播放器报了新进度。
  void onPosition(Duration v) {
    _fadePos = v;
    _fadeClock.reset();
    _setGain(_gainAt(v));
    _startFadeTick();
  }

  void _startFadeTick() {
    if (_fadeTick != null || _gain >= 1 || !_player.state.playing) return;
    _fadeTick = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (_holdGain || !_player.state.playing || _player.state.buffering) {
        _stopFadeTick();
        return;
      }
      // 卡住不报进度时最多往前推 0.5 秒，免得音量自己走完
      final ahead = _fadeClock.elapsed < const Duration(milliseconds: 500)
          ? _fadeClock.elapsed
          : const Duration(milliseconds: 500);
      final g = _gainAt(_fadePos + ahead);
      _setGain(g);
      if (g >= 1) _stopFadeTick();
    });
  }

  void _stopFadeTick() {
    _fadeTick?.cancel();
    _fadeTick = null;
  }

  /// 暂停、继续时的渐变系数（0–1），和按进度算的 [_gain] 分开乘，互不打乱。
  double _pauseGain = 1;

  /// 每次开始新的暂停/继续渐变就加一，旧的渐变看到不一样就停下。
  int _pauseRamp = 0;

  void _applyVolume() => unawaited(apply());

  Future<void> apply() => _player.setVolume(volume() * _gain * _pauseGain);

  /// 新歌就要打开：暂停淡到一半也不再接着淡，从 [start] 处按进度重新算，开头是静音。
  void startSong(Duration start) {
    _pauseRamp++;
    _pauseGain = 1;
    _stopFadeTick();
    _fadePos = start;
    _fadeClock.reset();
    _gain = _gainAt(_fadePos);
    _applyVolume();
  }

  /// 从暂停开始放：先静音，再用 [rampPause] 升上去。
  void startFromSilence() {
    _pauseRamp++;
    _pauseGain = 0;
    _applyVolume();
  }

  /// 停下正在进行的暂停/继续渐变。
  void cancelPauseRamp() => _pauseRamp++;

  /// 把 [_pauseGain] 渐变到 [to]，时长跟着播放过渡设置、最多 1 秒，关闭时立刻到位。
  /// 中途被新的渐变打断时返回 false。
  Future<bool> rampPause(double to) async {
    final ramp = ++_pauseRamp;
    final from = _pauseGain;
    final total =
        (fade() < _manualFadeOut ? fade() : _manualFadeOut) * (to - from).abs();
    final clock = Stopwatch()..start();
    while (clock.elapsed < total) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      if (ramp != _pauseRamp) return false;
      final t = (clock.elapsedMicroseconds / total.inMicroseconds).clamp(
        0.0,
        1.0,
      );
      _pauseGain = from + (to - from) * t;
      _applyVolume();
    }
    _pauseGain = to;
    _applyVolume();
    return true;
  }

  /// 手动切歌前把正在放的歌淡出。连着点几首时共用同一次淡出。
  Future<void> fadeOut({required bool playing}) {
    if (!playing || fade() == Duration.zero || _gain == 0) {
      return Future.value();
    }
    _holdGain = true;
    return _fadingOut ??= () async {
      final from = _gain;
      final total = (fade() < _manualFadeOut ? fade() : _manualFadeOut) * from;
      final clock = Stopwatch()..start();
      do {
        await Future<void>.delayed(const Duration(milliseconds: 16));
        _setGain(
          from *
              (1 - clock.elapsedMicroseconds / total.inMicroseconds).clamp(
                0.0,
                1.0,
              ),
        );
      } while (clock.elapsed < total);
      _fadingOut = null;
    }();
  }

  /// 新歌打开了，旧歌的淡出不再压着音量。
  void endHold() => _holdGain = false;

  /// 淡出后新歌没换成：音量重新跟着旧歌的进度走。之前确实压着时返回 true。
  bool release() {
    if (!_holdGain) return false;
    _holdGain = false;
    _setGain(_gainAt(_player.state.position));
    return true;
  }

  /// 过渡时长改了，从当前进度起按新的算。
  void follow() {
    if (!_holdGain) _setGain(_gainAt(_player.state.position));
  }

  void dispose() => _stopFadeTick();
}
