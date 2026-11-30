import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanade/player/smart_shuffle.dart';
import 'package:kanade/src/rust/api/types.dart';

final _now = DateTime(2026, 11, 28, 20);
int _ago(Duration d) => _now.subtract(d).millisecondsSinceEpoch ~/ 1000;

Song _song(int id, {String singer = '', int genre = 0}) => Song(
  id: id,
  mid: 'm$id',
  name: 'song$id',
  singers: [if (singer.isNotEmpty) Singer(mid: singer, name: singer)],
  albumMid: '',
  albumName: '',
  durationSecs: 200,
  mediaMid: 'm$id',
  coverUrl: '',
  vip: false,
  hasHq: false,
  hasFlac: false,
  mvVid: '',
  genre: genre,
);

PlayRecord _play(
  Song s,
  Duration ago, {
  bool completed = true,
  int listened = 200,
  bool shuffle = true,
  bool picked = false,
}) => PlayRecord(
  at: _ago(ago),
  mid: s.mid,
  singerMids: [for (final g in s.singers) g.mid],
  genre: s.genre,
  listenedSecs: listened,
  completed: completed,
  shuffle: shuffle,
  picked: picked,
);

PlayRecord _skip(Song s, Duration ago) =>
    _play(s, ago, completed: false, listened: 5);

void main() {
  test('a round holds every song exactly once', () {
    final songs = [for (var i = 0; i < 30; i++) _song(i, singer: 's${i % 4}')];
    final order = shuffleRound(
      songs,
      ShuffleScores(const [], now: _now),
      random: Random(1),
    );
    expect(order.map((s) => s.mid).toSet(), songs.map((s) => s.mid).toSet());
    expect(order, hasLength(songs.length));
  });

  test('songs by the same singer are spaced out', () {
    final songs = [
      for (var i = 0; i < 4; i++) _song(i, singer: 'jay'),
      for (var i = 4; i < 20; i++) _song(i, singer: 'other$i'),
    ];
    for (var seed = 0; seed < 20; seed++) {
      final order = shuffleRound(
        songs,
        ShuffleScores(const [], now: _now),
        random: Random(seed),
      );
      final at = [
        for (var i = 0; i < order.length; i++)
          if (order[i].singers.first.mid == 'jay') i,
      ];
      for (var i = 1; i < at.length; i++) {
        expect(at[i] - at[i - 1], greaterThanOrEqualTo(3), reason: '$at');
      }
    }
  });

  test('a singer just played is not right at the start of the next round', () {
    final songs = [
      for (var i = 0; i < 3; i++) _song(i, singer: 'jay'),
      for (var i = 3; i < 20; i++) _song(i, singer: 'other$i'),
    ];
    for (var seed = 0; seed < 20; seed++) {
      final order = shuffleRound(
        songs,
        ShuffleScores(const [], now: _now),
        recent: [_song(99, singer: 'jay')],
        random: Random(seed),
      );
      final first = order.indexWhere((s) => s.singers.first.mid == 'jay');
      expect(first, greaterThanOrEqualTo(3), reason: '$seed');
    }
  });

  test('a singer just played is held back only a few songs', () {
    final order = [
      _song(0, singer: 'jay'),
      for (var i = 1; i < 300; i++) _song(i, singer: 'other$i'),
    ];
    final spread = spreadSingers(order, recent: [_song(999, singer: 'jay')]);
    expect(spread.indexWhere((s) => s.mid == 'm0'), inInclusiveRange(1, 6));
  });

  test('the end of the last round does not start the next one', () {
    final songs = [for (var i = 0; i < 30; i++) _song(i)];
    final avoid = {'m0', 'm1', 'm2'};
    for (var seed = 0; seed < 20; seed++) {
      final order = shuffleRound(
        songs,
        ShuffleScores(const [], now: _now),
        avoidFirst: avoid,
        random: Random(seed),
      );
      expect(order.take(5).where((s) => avoid.contains(s.mid)), isEmpty);
    }
  });

  test('liked and finished songs score higher, skipped ones lower', () {
    final liked = _song(1);
    final finished = _song(2);
    final skipped = _song(3);
    final plain = _song(4);
    final scores = ShuffleScores(
      [
        _play(finished, const Duration(days: 10)),
        _play(finished, const Duration(days: 9)),
        _skip(skipped, const Duration(days: 10)),
        _skip(skipped, const Duration(days: 9)),
      ],
      now: _now,
      isLiked: (s) => s.mid == liked.mid,
    );
    expect(scores.score(liked), greaterThan(scores.score(plain)));
    expect(scores.score(finished), greaterThan(scores.score(plain)));
    expect(scores.score(skipped), lessThan(scores.score(plain)));
  });

  test('a song just played cools down and recovers in a couple of days', () {
    final song = _song(1);
    double after(Duration ago) =>
        ShuffleScores([_play(song, ago)], now: _now).score(song);
    expect(after(const Duration(minutes: 5)), lessThan(-1));
    expect(after(const Duration(days: 3)), greaterThan(0));
  });

  test('skipping right after the same singer is not held against the song', () {
    final first = _song(1, singer: 'jay');
    final second = _song(2, singer: 'jay');
    final other = _song(3, singer: 'eason');
    final afterSameSinger = ShuffleScores([
      _play(first, const Duration(days: 5, minutes: 4)),
      _skip(second, const Duration(days: 5)),
    ], now: _now);
    final afterOther = ShuffleScores([
      _play(other, const Duration(days: 5, minutes: 4)),
      _skip(second, const Duration(days: 5)),
    ], now: _now);
    expect(
      afterSameSinger.score(second),
      greaterThan(afterOther.score(second)),
    );
  });

  test('a singer heard a lot lately is held back, then comes back', () {
    final song = _song(9, singer: 'jay');
    final history = [for (var i = 1; i <= 8; i++) _song(i, singer: 'jay')];
    double scoreWith(Duration ago) => ShuffleScores([
      for (final s in history) _play(s, ago),
    ], now: _now).score(song);
    final weeksAgo = scoreWith(const Duration(days: 20));
    expect(weeksAgo, greaterThan(0));
    expect(scoreWith(const Duration(hours: 3)), lessThan(weeksAgo));
  });

  test('genres follow the finish rate, not how many songs they have', () {
    final rap = _song(1, genre: 34);
    final pop = _song(2, genre: 1);
    final unknown = _song(3);
    final scores = ShuffleScores([
      for (var i = 10; i < 20; i++)
        _skip(_song(i, genre: 34), Duration(days: i)),
      for (var i = 20; i < 40; i++)
        _play(_song(i, genre: 1), Duration(days: i)),
    ], now: _now);
    expect(scores.score(rap), lessThan(scores.score(unknown)));
    expect(scores.score(pop), greaterThan(scores.score(unknown)));
  });

  test('plays outside shuffle do not move the genre score', () {
    final pop = _song(2, genre: 1);
    final unknown = _song(3);
    final scores = ShuffleScores([
      for (var i = 20; i < 40; i++)
        _play(_song(i, genre: 1), Duration(days: i), shuffle: false),
      for (var i = 40; i < 50; i++)
        _play(_song(i, genre: 1), Duration(days: i), picked: true),
    ], now: _now);
    expect(scores.score(pop), scores.score(unknown));
  });

  test('higher scores tend to come earlier', () {
    final songs = [for (var i = 0; i < 20; i++) _song(i)];
    final scores = ShuffleScores(const [], now: _now, isLiked: (s) => s.id < 5);
    var liked = 0.0, others = 0.0;
    for (var seed = 0; seed < 200; seed++) {
      final order = shuffleRound(songs, scores, random: Random(seed));
      for (var i = 0; i < order.length; i++) {
        if (order[i].id < 5) {
          liked += i / 5;
        } else {
          others += i / 15;
        }
      }
    }
    expect(liked, lessThan(others));
  });
}
