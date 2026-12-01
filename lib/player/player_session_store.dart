import 'dart:convert';
import 'dart:math';

import '../data/song_json.dart';
import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';

/// 播放会话的存储格式；播放模式由控制器解释。
/// 队列单独存一份，只在换了队列时重写：切歌只改位置，长队列不用每次都整个写一遍。
class PlayerSessionStore {
  static const _key = 'last_session';
  static const _queueKey = 'last_session_queue';
  static const _roundKey = 'last_session_round';

  /// 上次写进去（或读出来）的队列。控制器改队列总是换一个新列表，同一个就不用再写。
  List<Song>? _written;

  /// 上次写进去（或读出来）的一轮。切歌只从前面取走，剩下的还是它的结尾，只记剩几首。
  List<String> _writtenRound = const [];

  ({
    List<Song> queue,
    int index,
    String? mode,
    Map<String, dynamic>? radio,
    List<String> round,
    bool liked,
    Set<String> recommended,
  })?
  read() {
    final raw = api.getPref(key: _key);
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      // 旧版本把队列和位置存在一起
      final list = m['queue'] ?? jsonDecode(api.getPref(key: _queueKey)!);
      final songs = [
        for (final s in list as List) songFromJson(s as Map<String, dynamic>),
      ];
      final index = m['index'] as int;
      if (index < 0 || index >= songs.length) return null;
      // 队列和位置分两次写，中间退出时两边对不上
      if (m['mid'] case final String mid when songs[index].mid != mid) {
        return null;
      }
      if (m['queue'] == null) _written = songs;
      return (
        queue: songs,
        index: index,
        mode: m['mode'] is String ? m['mode'] as String : null,
        radio: m['radio'] as Map<String, dynamic>?,
        round: m['round'] is int ? _readRound(m['round'] as int) : const [],
        liked: m['liked'] == true,
        recommended: m['recommended'] is List
            ? Set<String>.from(m['recommended'] as List)
            : const {},
      );
    } catch (_) {
      return null;
    }
  }

  /// 那一轮读不出来只丢这一轮，队列照样恢复。
  List<String> _readRound(int left) {
    if (left <= 0) return const [];
    try {
      final all = List<String>.from(
        jsonDecode(api.getPref(key: _roundKey)!) as List,
      );
      _writtenRound = all;
      return all.sublist(max(0, all.length - left));
    } catch (_) {
      return const [];
    }
  }

  /// 队列删空了：下次启动不再恢复。读的时候解析失败就当没有会话。
  void clear() {
    _written = null;
    api.setPref(key: _key, value: '');
  }

  void write(
    List<Song> queue,
    int index,
    String mode, {
    Map<String, Object?>? radio,
    List<String>? round,
    bool liked = false,
    Set<String> recommended = const {},
  }) {
    if (!identical(queue, _written)) {
      api.setPref(
        key: _queueKey,
        value: jsonEncode([for (final song in queue) songToJson(song)]),
      );
      _written = queue;
    }
    if (round != null && !_endsWith(_writtenRound, round)) {
      api.setPref(key: _roundKey, value: jsonEncode(round));
      _writtenRound = List.of(round);
    }
    api.setPref(
      key: _key,
      value: jsonEncode({
        'index': index,
        'mid': index >= 0 && index < queue.length ? queue[index].mid : null,
        'mode': mode,
        'radio': ?radio,
        'round': ?round?.length,
        if (liked) 'liked': true,
        if (recommended.isNotEmpty) 'recommended': recommended.toList(),
      }),
    );
  }
}

bool _endsWith(List<String> list, List<String> tail) {
  final start = list.length - tail.length;
  if (start < 0) return false;
  for (var i = 0; i < tail.length; i++) {
    if (list[start + i] != tail[i]) return false;
  }
  return true;
}
