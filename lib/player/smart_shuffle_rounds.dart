import 'dart:math';

import '../src/rust/api/types.dart';
import 'smart_shuffle.dart';

/// 智能随机的“一轮”：按播放记录排好顺序，放完一轮再排下一轮。
/// 排好的结果算不算数（切了歌、换了模式）由 PlayerController 判断；依赖都在用到时才读。
class SmartShuffleRounds {
  SmartShuffleRounds({
    required this.queue,
    required this.index,
    required this.history,
    required this.recentPlayed,
    required this.scores,
    required this._random,
  });

  final List<Song> Function() queue;
  final int Function() index;

  /// 放过的歌（mid），从早到晚。
  final List<String> Function() history;

  /// 刚放过的 2 首，从早到晚。
  final List<Song> Function() recentPlayed;
  final Future<ShuffleScores> Function() scores;
  final Random _random;

  /// 这一轮还没放到的歌（mid），按顺序取；取空了再排一轮。
  final _round = <String>[];

  /// 正在排的下一轮。排的时候又切歌就等同一个；排好前被 [reset] 作废的不用。
  Future<List<String>>? _build;

  Song? get _current {
    final q = queue();
    final i = index();
    return i >= 0 && i < q.length ? q[i] : null;
  }

  void reset() {
    _round.clear();
    _build = null;
  }

  /// 存进会话，重启后接着放完这一轮。
  List<String>? get session => _round.isEmpty ? null : _round;

  void addAll(Iterable<String> mids) => _round.addAll(mids);

  void remove(String mid) => _round.remove(mid);

  /// 插队的歌也放进这一轮：手动点了别的歌、插队不算数了，它还能轮到。
  void insertRandom(String mid) {
    if (_round.isNotEmpty && !_round.contains(mid)) {
      _round.insert(_random.nextInt(_round.length + 1), mid);
    }
  }

  /// 这首没怎么听就退回去了，再按下一首还是它。
  void putFirst(String mid) {
    if (!_round.contains(mid)) _round.insert(0, mid);
  }

  /// 按这一轮的顺序取下一首的下标，跳过已经不在队列里的；这一轮取空了返回 null。
  int? take() {
    final q = queue();
    final playing = index();
    while (_round.isNotEmpty) {
      final mid = _round.removeAt(0);
      final i = q.indexWhere((s) => s.mid == mid);
      if (i >= 0 && i != playing) return i;
    }
    return null;
  }

  /// 排下一轮，不含正在放的和 [skip]（推荐歌）。
  /// 这次排好的放进了这一轮才返回 true；同时切歌的另一次已经放进去了，或者排的时候被作废了，返回 false。
  Future<bool> refill({required Set<String> skip}) async {
    final playing = _current?.mid;
    final build = _build ??= this.build([
      for (final s in queue())
        if (s.mid != playing && !skip.contains(s.mid)) s,
    ]);
    final order = await build;
    if (_build != build) return false;
    _build = null;
    final now = _current?.mid;
    _round.addAll(order.where((m) => m != now));
    return true;
  }

  /// 把 [songs] 按播放记录排成新的一轮。
  Future<List<String>> build(List<Song> songs) async {
    final scored = await scores();
    final last = history().reversed.take(5).toList().reversed;
    final order = shuffleRound(
      songs,
      scored,
      avoidFirst: last.toSet(),
      recent: _recentWith(_lastPlayed(5)),
      random: _random,
    );
    return [for (final s in order) s.mid];
  }

  /// 刚放过的 [n] 首，从早到晚，不含正在放的。
  List<Song> _lastPlayed(int n) {
    final byMid = {for (final s in queue()) s.mid: s};
    return [
      for (final mid in history().reversed.take(n).toList().reversed)
        ?byMid[mid],
    ];
  }

  /// [earlier] 加上 [recentPlayed] 和正在放的，从早到晚，给隔开同歌手用。
  List<Song> _recentWith(List<Song> earlier) {
    final recent = recentPlayed();
    final last = {for (final s in recent) s.mid};
    return [
      for (final s in earlier)
        if (!last.contains(s.mid)) s,
      ...recent,
      ?_current,
    ];
  }
}
