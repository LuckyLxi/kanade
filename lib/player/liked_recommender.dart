import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/data_ext.dart';
import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';
import 'liked_recommend.dart';
import 'smart_shuffle.dart';

/// 在我喜欢里插推荐：数听了几首喜欢的歌，到数了挑几首推荐。
/// 插进队列、什么时候作废由 PlayerController 决定；[queue]、[recent]、[scores] 用到时才读。
class LikedRecommender {
  LikedRecommender({
    required this.isLiked,
    required this.queue,
    required this.recent,
    required this.scores,
    required this._random,
  });

  final bool Function(Song) isLiked;
  final List<Song> Function() queue;

  /// 刚放过的几首和正在放的，从早到晚。这些歌的歌手不推。
  final List<Song> Function() recent;
  final Future<ShuffleScores> Function() scores;
  final Random _random;

  /// 还要听几首喜欢的歌才插下一批推荐；0 是还没定，数下一首时随机定 1–3。
  int _until = 0;

  /// 这次打开应用后推过的，不再推。
  final _pushed = <String>{};

  /// 听完了一首喜欢的歌；到数了返回 true。
  bool listened() {
    if (_until <= 0) _until = 1 + _random.nextInt(3);
    return --_until <= 0;
  }

  void reset() => _until = 0;

  void markPushed(Iterable<Song> songs) =>
      _pushed.addAll(songs.map((s) => s.mid));

  /// 按 [seed] 挑 1–2 首。[scored]（智能随机开着）时按播放记录排，否则在相似歌曲里随机挑。
  Future<List<Song>> pick(Song seed, {required bool scored}) {
    final count = 1 + _random.nextInt(2);
    return scored ? _scored(seed, count) : _similar(seed, count);
  }

  Future<List<Song>> _similarTo(Song seed) async {
    if (isLocalSong(seed)) return const [];
    try {
      return await api.getSimilarSongs(songId: seed.id);
    } catch (e) {
      debugPrint('similar songs unavailable: $e');
      return const [];
    }
  }

  Future<List<Song>> _guessYouLike() async {
    try {
      return await api.getGuessYouLike();
    } catch (e) {
      debugPrint('guess you like unavailable: $e');
      return const [];
    }
  }

  bool Function(Song) _recommendable() => recommendable(
    queue: queue(),
    pushed: _pushed,
    recent: recent(),
    isLiked: isLiked,
  );

  Future<List<Song>> _similar(Song seed, int count) async {
    final ok = _recommendable();
    final picks = similarPicks(await _similarTo(seed), ok, count, _random);
    if (picks.length < count) {
      takeDistinctSingers(picks, (await _guessYouLike()).where(ok), count);
    }
    return picks;
  }

  Future<List<Song>> _scored(Song seed, int count) async {
    final (similar, guess, scored) = await (
      _similarTo(seed),
      _guessYouLike(),
      scores(),
    ).wait;
    return scoredPicks(
      similar: similar,
      guess: guess,
      scores: scored,
      ok: _recommendable(),
      recent: recent(),
      count: count,
      random: _random,
    );
  }
}
