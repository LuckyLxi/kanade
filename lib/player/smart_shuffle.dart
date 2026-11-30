import 'dart:math';

import '../src/rust/api/types.dart';

/// 打分看多少天的播放记录。
const smartShuffleLookbackDays = 60;

/// 这么多天内下载的歌算刚下载。
const smartShuffleNewDownloadDays = 7;

/// 有这么大比例的歌不看分数，冷门的歌也有机会排到前面。
const _pureRandomShare = 0.25;

/// 前一首是同一歌手、隔得又不久时切掉，算是听腻了这个歌手，不记到这首歌头上。
const _sameSingerWindow = 3;
const _sameSingerGap = Duration(hours: 1);

/// 放了不到这么久就切掉，算不想听。
const smartShuffleEarlySkipSecs = 30;

class _Tally {
  double good = 0;
  double bad = 0;

  /// 最近播放的次数，按一天的时间常数衰减。
  double recent = 0;
  int lastAt = 0;
}

/// 按播放记录给歌、歌手和流派打分，[score] 越高越容易排到前面。
class ShuffleScores {
  ShuffleScores(
    List<PlayRecord> log, {
    required DateTime now,
    bool Function(Song)? isLiked,
    this.newDownloads = const {},
  }) : _now = now.millisecondsSinceEpoch ~/ 1000,
       _isLiked = isLiked ?? _never {
    for (var i = 0; i < log.length; i++) {
      final r = log[i];
      final days = (_now - r.at) / 86400;
      final long = pow(0.5, days / 30).toDouble();
      final short = exp(-days);
      final skipped =
          !r.completed &&
          r.listenedSecs < smartShuffleEarlySkipSecs &&
          r.shuffle &&
          !r.picked &&
          !_followsSameSinger(log, i);
      final good = (r.completed ? 1 : 0) + (r.picked ? 1.5 : 0);
      void add(_Tally t) {
        t.good += long * good;
        if (skipped) t.bad += long;
        if (!skipped) t.recent += short;
        t.lastAt = max(t.lastAt, r.at);
      }

      add(_songs.putIfAbsent(r.mid, _Tally.new));
      for (final s in r.singerMids) {
        add(_singers.putIfAbsent(s, _Tally.new));
      }
      // 流派只看随机放到的：顺序听整张专辑、自己点的都只会加分，算不出完播率
      if (r.genre != 0 && r.shuffle && !r.picked) {
        final t = _genres.putIfAbsent(r.genre, _Tally.new);
        if (r.completed) t.good += long;
        if (skipped) t.bad += long;
      }
    }
  }

  final int _now;
  final bool Function(Song) _isLiked;
  final Set<String> newDownloads;
  final _songs = <String, _Tally>{};
  final _singers = <String, _Tally>{};
  final _genres = <int, _Tally>{};

  static bool _never(Song _) => false;

  static bool _followsSameSinger(List<PlayRecord> log, int i) {
    final r = log[i];
    for (var j = i - 1; j >= 0 && j >= i - _sameSingerWindow; j--) {
      if (r.at - log[j].at > _sameSingerGap.inSeconds) break;
      if (log[j].singerMids.any(r.singerMids.contains)) return true;
    }
    return false;
  }

  static double _affinity(_Tally t, double scale) =>
      scale * (log(1 + t.good) - 1.5 * log(1 + t.bad));

  double score(Song song) =>
      _songScore(song) + _singerScore(song) + _genreScore(song);

  double _songScore(Song song) {
    var s = _isLiked(song) ? 0.7 : 0.0;
    if (newDownloads.contains(song.mid)) s += 0.5;
    final t = _songs[song.mid];
    if (t == null) return s;
    s += _affinity(t, 0.35).clamp(-1.5, 1.0);
    // 刚放过的先歇一阵，一两天后恢复
    final hours = (_now - t.lastAt) / 3600;
    return s - 2 * exp(-hours / 18);
  }

  /// 常听完的歌手加分；最近几天放得多就减分，少听几天自己恢复。
  double _singerScore(Song song) {
    final tallies = [for (final s in song.singers) ?_singers[s.mid]];
    if (tallies.isEmpty) return 0;
    var total = 0.0;
    for (final t in tallies) {
      total +=
          _affinity(t, 0.3).clamp(-1.0, 0.8) +
          (-0.35 * t.recent).clamp(-1.5, 0.0);
    }
    return total / tallies.length;
  }

  /// 流派按听完和切掉的比例算，不按次数：流行歌本来就多，不该因此一直加分或减分。
  double _genreScore(Song song) {
    final t = _genres[song.genre];
    if (song.genre == 0 || t == null) return 0;
    final rate = (t.good + 1) / (t.good + t.bad + 2);
    return (0.8 * (rate - 0.5)).clamp(-0.4, 0.4);
  }
}

/// 排一轮随机顺序：分数高的更容易靠前，同一歌手的歌尽量隔开，
/// [avoidFirst]（上一轮最后放的几首）不排在开头。
/// [recent] 是这一轮之前刚放过的歌（从早到晚），它们的歌手也要和这一轮开头隔开。
List<Song> shuffleRound(
  List<Song> songs,
  ShuffleScores scores, {
  Set<String> avoidFirst = const {},
  List<Song> recent = const [],
  Random? random,
}) {
  final rng = random ?? Random();
  // 按权重随机排序：每首抽一个指数分布的时间，权重越大越早到
  final keyed = [
    for (final s in songs)
      (
        s,
        -log(1 - rng.nextDouble()) *
            exp(rng.nextDouble() < _pureRandomShare ? 0 : -scores.score(s)),
      ),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  final order = [for (final (s, _) in keyed) s];
  final head = min(avoidFirst.length + 2, order.length ~/ 3);
  final late = [
    for (final s in order.take(head))
      if (avoidFirst.contains(s.mid)) s,
  ];
  if (late.isNotEmpty) {
    order.removeWhere(late.contains);
    order.insertAll(min(head, order.length), late);
  }
  return spreadSingers(order, recent: recent);
}

/// 尽量按顺序取，但同一歌手两首之间至少隔开“平均间隔的六成”。
/// 只往后看几首，找不到合适的就取隔得最开的那首，不至于把顺序打得太乱。
/// [recent] 当作排在 [order] 前面、已经放过的歌。
List<Song> spreadSingers(List<Song> order, {List<Song> recent = const []}) {
  const lookahead = 12;
  final left = <String, int>{};
  // 每个歌手的歌在 order 里的位置，从前往后
  final songsOf = <String, List<int>>{};
  for (var i = 0; i < order.length; i++) {
    for (final g in order[i].singers) {
      if (g.mid.isEmpty) continue;
      left[g.mid] = (left[g.mid] ?? 0) + 1;
      (songsOf[g.mid] ??= []).add(i);
    }
  }
  final gap = {
    for (final e in left.entries) e.key: max(1.0, order.length / e.value * 0.6),
  };
  // 按 order 的位置记哪些已经取走；head 是第一首还没取的
  final taken = List.filled(order.length, false);
  var head = 0;
  var remaining = order.length;
  final cursor = <String, int>{};
  final result = <Song>[];
  // 和刚放过的最多隔开 recentGap 首：照 gap 算，这一轮只有一首的歌手会被推到最后
  const recentGap = 6;
  final lastAt = <String, int>{
    for (var i = 0; i < recent.length; i++)
      for (final g in recent[i].singers)
        if (gap[g.mid] case final d?)
          g.mid: i - recent.length - (d - min(d, recentGap)).ceil(),
  };
  double room(Song s) {
    var r = double.infinity;
    for (final g in s.singers) {
      if (lastAt[g.mid] case final at?) {
        r = min(r, (result.length - at) / gap[g.mid]!);
      }
    }
    return r;
  }

  // 剩下的位置按间隔快放不下某个歌手的歌了：不先放它，最后就只能挤在一起。
  // 剩的首数不超过 dueAt 时就到了这一步；剩的首数每次少一、dueAt 只会变小，
  // 所以按 dueAt 分桶等着，不用每次把剩下的歌全看一遍
  int dueAt(String g) => ((left[g]! - 1) * gap[g]!).floor() + 1;
  final waiting = List.generate(order.length + 1, (_) => <String>[]);
  for (final g in left.keys) {
    waiting[min(dueAt(g), order.length)].add(g);
  }
  final due = <String>{};

  while (remaining > 0) {
    for (final g in waiting[remaining]) {
      if (left[g]! > 0 && dueAt(g) >= remaining) due.add(g);
    }
    var pick = -1;
    if (due.isNotEmpty) {
      // 剩下的歌里第一首放得下的、有到点歌手的歌：只看到点歌手自己的歌
      var first = order.length;
      for (final g in due) {
        // 这个歌手自己的间隔还不够，他的哪首歌都放不下
        if (lastAt[g] case final at? when (result.length - at) / gap[g]! < 1) {
          continue;
        }
        final list = songsOf[g]!;
        // 跳过已经取走的开头；到点的歌手一定还剩歌
        var c = cursor[g] ?? 0;
        while (taken[list[c]]) {
          c++;
        }
        cursor[g] = c;
        for (final i in list.skip(c)) {
          if (i >= first) break;
          if (!taken[i] && room(order[i]) >= 1) {
            first = i;
            break;
          }
        }
      }
      if (first < order.length) pick = first;
    }
    if (pick < 0) {
      var best = double.negativeInfinity;
      var seen = 0;
      for (var i = head; i < order.length && seen < lookahead; i++) {
        if (taken[i]) continue;
        seen++;
        final r = room(order[i]);
        if (r >= 1) {
          pick = i;
          break;
        }
        if (r > best) {
          best = r;
          pick = i;
        }
      }
    }
    taken[pick] = true;
    remaining--;
    while (head < order.length && taken[head]) {
      head++;
    }
    final song = order[pick];
    for (final g in song.singers) {
      if (g.mid.isEmpty) continue;
      lastAt[g.mid] = result.length;
      left[g.mid] = left[g.mid]! - 1;
      if (left[g.mid] == 0) {
        due.remove(g.mid);
      } else if (dueAt(g.mid) < remaining) {
        due.remove(g.mid);
        waiting[dueAt(g.mid)].add(g.mid);
      }
    }
    result.add(song);
  }
  return result;
}
