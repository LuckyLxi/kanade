import 'dart:math';

import '../src/rust/api/types.dart';
import 'smart_shuffle.dart';

/// [index] 后面紧跟着的推荐歌有几首。
int pinnedRecommendations(
  List<Song> queue,
  int index,
  Set<String> recommended,
) {
  var end = index + 1;
  while (end < queue.length && recommended.contains(queue[end].mid)) {
    end++;
  }
  return end - index - 1;
}

/// 能推的：没收藏、不在队列里、这次没推过，也不和 [recent] 同歌手。
bool Function(Song) recommendable({
  required List<Song> queue,
  required Set<String> pushed,
  required List<Song> recent,
  required bool Function(Song) isLiked,
}) {
  final known = {for (final s in queue) s.mid, ...pushed};
  final singers = {
    for (final s in recent)
      for (final g in s.singers)
        if (g.mid.isNotEmpty) g.mid,
  };
  return (s) =>
      !known.contains(s.mid) &&
      !isLiked(s) &&
      !s.singers.any((g) => singers.contains(g.mid));
}

/// 从 [from] 里按顺序取够 [count] 首，两首推荐也不同歌手。
void takeDistinctSingers(List<Song> picks, Iterable<Song> from, int count) {
  for (final s in from) {
    if (picks.length >= count) return;
    if (picks.any(
      (p) =>
          p.mid == s.mid ||
          p.singers.any(
            (g) => g.mid.isNotEmpty && s.singers.any((h) => h.mid == g.mid),
          ),
    )) {
      continue;
    }
    picks.add(s);
  }
}

/// 只开推荐：相似歌曲前 5 首里随机挑。不够时调用方再用猜你喜欢补。
List<Song> similarPicks(
  List<Song> similar,
  bool Function(Song) ok,
  int count,
  Random random,
) {
  final pool = similar.where(ok).take(5).toList()..shuffle(random);
  final picks = <Song>[];
  takeDistinctSingers(picks, pool, count);
  return picks;
}

/// 智能随机也开着：相似歌曲和猜你喜欢合在一起，按播放记录排一遍取前面的。
List<Song> scoredPicks({
  required List<Song> similar,
  required List<Song> guess,
  required ShuffleScores scores,
  required bool Function(Song) ok,
  required List<Song> recent,
  required int count,
  required Random random,
}) {
  final seen = <String>{};
  final pool = [
    for (final s in [...similar, ...guess])
      if (ok(s) && seen.add(s.mid)) s,
  ];
  final picks = <Song>[];
  takeDistinctSingers(
    picks,
    shuffleRound(pool, scores, recent: recent, random: random),
    count,
  );
  return picks;
}

/// 放过的推荐歌从队列里拿掉，[target] 前面跳过的也拿掉。换到的不是推荐歌、不在“下一首播放”里、
/// 后面也没紧跟着推荐时，后面没轮到的也拿掉：那是点了别的歌，这批推荐作废。[keep]（退回上一首）时
/// 都留着，退回去可能绕到了队尾。收藏了的留下当普通的歌。返回 [target] 的新下标和它后面插队的首数：紧跟在它后面的
/// 推荐是它那一批，也算插队。
({List<Song> queue, Set<String> recommended, int target, int pinnedNext})
dropRecommendations({
  required List<Song> queue,
  required int index,
  required Set<String> recommended,
  required int target,
  required int pinnedNext,
  required bool keep,
  required bool Function(Song) isLiked,
}) {
  if (recommended.isEmpty) {
    return (
      queue: queue,
      recommended: recommended,
      target: target,
      pinnedNext: pinnedNext,
    );
  }
  final end = target + 1 + pinnedRecommendations(queue, target, recommended);
  final dropUpcoming =
      !keep &&
      pinnedNext == 0 &&
      end == target + 1 &&
      !recommended.contains(queue[target].mid);
  final kept = <Song>[];
  final left = <String>{};
  var t = target;
  var batch = 0;
  for (var j = 0; j < queue.length; j++) {
    final s = queue[j];
    if (j == target || !recommended.contains(s.mid) || isLiked(s)) {
      kept.add(s);
    } else if (keep || (j > target && j != index && !dropUpcoming)) {
      kept.add(s);
      left.add(s.mid);
    } else {
      if (j < target) t--;
      continue;
    }
    if (j > target && j < end) batch++;
  }
  final next = queue[target];
  if (recommended.contains(next.mid) && !isLiked(next)) left.add(next.mid);
  return (
    queue: kept.length != queue.length ? kept : queue,
    recommended: left,
    target: t,
    pinnedNext: pinnedNext > 0 ? pinnedNext : batch,
  );
}

/// 关掉推荐时拿掉没轮到的推荐歌，收藏了的留下；正在放的放完再拿掉。
({List<Song> queue, int index, int pinnedNext, Set<String> recommended})
removeRecommendations({
  required List<Song> queue,
  required int index,
  required int pinnedNext,
  required Set<String> recommended,
  required bool Function(Song) isLiked,
}) {
  final playing = index >= 0 && index < queue.length ? queue[index].mid : null;
  var before = 0;
  var pinned = 0;
  final keep = <Song>[];
  for (var j = 0; j < queue.length; j++) {
    final s = queue[j];
    if (j == index || !recommended.contains(s.mid) || isLiked(s)) {
      keep.add(s);
    } else if (j < index) {
      before++;
    } else if (j <= index + pinnedNext) {
      pinned++;
    }
  }
  return (
    queue: keep,
    index: index - before,
    pinnedNext: pinnedNext - pinned,
    recommended: {
      if (playing != null && recommended.contains(playing)) playing,
    },
  );
}
