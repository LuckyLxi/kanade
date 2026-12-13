import 'dart:async';

import 'package:flutter/foundation.dart';

import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';
import 'smart_shuffle.dart' show smartShuffleEarlySkipSecs;

/// 正在放的这首，换歌或放完时记进播放记录。
class PlayLogEntry {
  PlayLogEntry(
    this.song,
    this.token, {
    required this.picked,
    required this.shuffle,
  });

  final Song song;
  final int token;
  final bool picked;
  final bool shuffle;
  final int at = DateTime.now().millisecondsSinceEpoch ~/ 1000;

  /// 真的放起来了；取不到音源被跳过的不记。
  bool started = false;

  /// 实际放了多久，拖进度跳过的那段不算。
  Duration heard = Duration.zero;
  Duration? _last;

  void advance(Duration p) {
    final last = _last;
    _last = p;
    if (last == null) return;
    final d = p - last;
    // 正常播放每次进度只走一小段，拖进度会一下跳很远
    if (d > Duration.zero && d < const Duration(seconds: 2)) heard += d;
  }
}

/// 播放记录：给智能随机打分用。记哪首、什么时候结束由 PlayerController 决定，
/// [counts] 为 false 的歌不记。
class PlayLogRecorder {
  PlayLogRecorder({required this.counts});

  final bool Function(Song song) counts;

  PlayLogEntry? _current;
  PlayLogEntry? get current => _current;

  /// 刚才连着切掉的几首，从早到晚。按上一首退回去时，那次切歌不算。
  /// 暂停过就不算“马上退回去”了，暂停时 [clearSkips]。
  final _skips = <({String mid, int at, Future<void> saved})>[];

  PlayLogEntry begin(
    Song song,
    int token, {
    required bool picked,
    required bool shuffle,
  }) => _current = PlayLogEntry(song, token, picked: picked, shuffle: shuffle);

  void advance(int token, Duration p) {
    if (_current?.token == token) _current!.advance(p);
  }

  void markStarted(int token) {
    if (_current?.token == token) _current!.started = true;
  }

  void clearSkips() => _skips.clear();

  /// 把正在放的这首记进播放记录。没真正放起来的不记。
  /// [interrupted]：退出、清空队列、换列表时停的，没听多久也不当成切掉，直接不记。
  Future<void> finish({
    bool completed = false,
    bool interrupted = false,
  }) async {
    final log = _current;
    _current = null;
    if (log == null || !log.started || !counts(log.song)) return;
    if (interrupted &&
        !completed &&
        log.heard.inSeconds < smartShuffleEarlySkipSecs) {
      return;
    }
    final saved = Future.sync(
      () => api.recordPlay(
        record: PlayRecord(
          at: log.at,
          mid: log.song.mid,
          singerMids: [
            for (final s in log.song.singers)
              if (s.mid.isNotEmpty) s.mid,
          ],
          genre: log.song.genre,
          listenedSecs: log.heard.inSeconds,
          completed: completed,
          shuffle: log.shuffle,
          picked: log.picked,
        ),
      ),
    );
    if (!completed && log.heard.inSeconds < smartShuffleEarlySkipSecs) {
      _skips.add((mid: log.song.mid, at: log.at, saved: saved));
      if (_skips.length > 20) _skips.removeAt(0);
    } else {
      _skips.clear();
    }
    try {
      await saved;
    } catch (e) {
      debugPrint('play log not saved: $e');
    }
  }

  /// 按上一首回到 [mid]：它要是刚被切掉的，删掉那条记录。
  void forgetSkip(String mid) {
    final last = _skips.isEmpty ? null : _skips.removeLast();
    if (last == null || last.mid != mid) {
      _skips.clear();
      return;
    }
    // 写进去之前删就删不到；没写进去的不用删，那边已经报过错
    unawaited(
      last.saved.then(
        (_) => api
            .forgetPlay(at: last.at, mid: mid)
            .catchError((Object e) => debugPrint('play log not removed: $e')),
        onError: (_) {},
      ),
    );
  }
}
