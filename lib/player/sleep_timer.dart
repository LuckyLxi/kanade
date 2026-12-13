import 'dart:async';

import '../src/rust/api/music.dart' as api;

/// 定时关闭：到点就暂停；开了 [afterSong] 时先把当前这首放完，由控制器在放完时停下。
class SleepTimer {
  SleepTimer({required this.playing, required this.pause});

  final bool Function() playing;
  final void Function() pause;

  static const _afterSongKey = 'sleep_after_song';

  /// 定时关闭时间；仅存于内存，等待当前歌曲结束时可以早于现在。
  DateTime? at;

  /// 定时到了先把当前这首放完再停。
  bool afterSong = api.getPref(key: _afterSongKey) == 'true';

  Timer? _timer;

  /// 已经到点，在等当前这首放完。
  bool pending = false;

  /// [d] 之后停止播放，null 关闭定时。
  void set(Duration? d) {
    clear();
    if (d != null) {
      at = DateTime.now().add(d);
      _timer = Timer(d, _fire);
    }
  }

  void setAfterSong(bool v) {
    afterSong = v;
    api.setPref(key: _afterSongKey, value: '$v');
    // 正在等这首放完时关掉开关，就不再等了
    if (!v && pending) {
      clear();
      pause();
    }
  }

  void clear() {
    _timer?.cancel();
    _timer = null;
    pending = false;
    at = null;
  }

  void _fire() {
    _timer = null;
    if (afterSong && playing()) {
      pending = true;
      return;
    }
    clear();
    pause();
  }

  void dispose() => _timer?.cancel();
}
