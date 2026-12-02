import 'package:flutter_test/flutter_test.dart';
import 'package:kanade/player/liked_recommend.dart';
import 'package:kanade/src/rust/api/types.dart';

Song _song(int id, {String singer = ''}) => Song(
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
  genre: 0,
);

List<String> _mids(List<Song> songs) => [for (final s in songs) s.mid];

bool _never(Song _) => false;

void main() {
  // m1 m2 [r3 r4] m5 m6，正在放 m2（下标 1），r3 r4 是刚插的推荐
  final queue = [for (var i = 1; i <= 6; i++) _song(i)];
  final recs = {'m3', 'm4'};

  test('pinnedRecommendations counts the batch right after index', () {
    expect(pinnedRecommendations(queue, 1, recs), 2);
    expect(pinnedRecommendations(queue, 2, recs), 1);
    expect(pinnedRecommendations(queue, 4, recs), 0);
  });

  group('dropRecommendations', () {
    test('moving into the batch keeps it pinned', () {
      final r = dropRecommendations(
        queue: queue,
        index: 1,
        recommended: recs,
        target: 2,
        pinnedNext: 0,
        keep: false,
        isLiked: _never,
      );
      expect(_mids(r.queue), _mids(queue));
      expect(r.target, 2);
      expect(r.pinnedNext, 1);
      expect(r.recommended, recs);
    });

    test('skipping past the batch drops the skipped songs', () {
      final r = dropRecommendations(
        queue: queue,
        index: 1,
        recommended: recs,
        target: 4,
        pinnedNext: 0,
        keep: false,
        isLiked: _never,
      );
      expect(_mids(r.queue), ['m1', 'm2', 'm5', 'm6']);
      expect(r.target, 2);
      expect(r.recommended, isEmpty);
    });

    test('picking another song drops the upcoming batch', () {
      final r = dropRecommendations(
        queue: queue,
        index: 1,
        recommended: recs,
        target: 0,
        pinnedNext: 0,
        keep: false,
        isLiked: _never,
      );
      expect(_mids(r.queue), ['m1', 'm2', 'm5', 'm6']);
      expect(r.target, 0);
      expect(r.recommended, isEmpty);
    });

    test('keep leaves every recommendation in place', () {
      final r = dropRecommendations(
        queue: queue,
        index: 1,
        recommended: recs,
        target: 0,
        pinnedNext: 0,
        keep: true,
        isLiked: _never,
      );
      expect(_mids(r.queue), _mids(queue));
      expect(r.recommended, recs);
    });

    test('liked recommendations stay as normal songs', () {
      final r = dropRecommendations(
        queue: queue,
        index: 1,
        recommended: recs,
        target: 4,
        pinnedNext: 0,
        keep: false,
        isLiked: (s) => s.mid == 'm3',
      );
      expect(_mids(r.queue), ['m1', 'm2', 'm3', 'm5', 'm6']);
      expect(r.target, 3);
      expect(r.recommended, isEmpty);
    });

    test('no recommendations returns the same queue', () {
      final r = dropRecommendations(
        queue: queue,
        index: 1,
        recommended: const {},
        target: 4,
        pinnedNext: 2,
        keep: false,
        isLiked: _never,
      );
      expect(identical(r.queue, queue), isTrue);
      expect(r.target, 4);
      expect(r.pinnedNext, 2);
    });
  });

  group('removeRecommendations', () {
    test('drops upcoming and earlier ones, shifts index and pinned', () {
      // r1 m2 [r3] m4 r5，正在放 m2，r3 插队
      final q = [for (var i = 1; i <= 5; i++) _song(i)];
      final r = removeRecommendations(
        queue: q,
        index: 1,
        pinnedNext: 1,
        recommended: {'m1', 'm3', 'm5'},
        isLiked: _never,
      );
      expect(_mids(r.queue), ['m2', 'm4']);
      expect(r.index, 0);
      expect(r.pinnedNext, 0);
      expect(r.recommended, isEmpty);
    });

    test('the playing recommendation stays until it ends', () {
      final r = removeRecommendations(
        queue: queue,
        index: 2,
        pinnedNext: 1,
        recommended: recs,
        isLiked: _never,
      );
      expect(_mids(r.queue), ['m1', 'm2', 'm3', 'm5', 'm6']);
      expect(r.index, 2);
      expect(r.pinnedNext, 0);
      expect(r.recommended, {'m3'});
    });
  });

  test('takeDistinctSingers skips a second song by the same singer', () {
    final picks = <Song>[];
    takeDistinctSingers(picks, [
      _song(1, singer: 'a'),
      _song(2, singer: 'a'),
      _song(3, singer: 'b'),
      _song(4, singer: 'c'),
    ], 2);
    expect(_mids(picks), ['m1', 'm3']);
  });

  test('recommendable rejects queued, pushed, liked and recent singers', () {
    final ok = recommendable(
      queue: [_song(1)],
      pushed: {'m2'},
      recent: [_song(9, singer: 'a')],
      isLiked: (s) => s.mid == 'm3',
    );
    expect(ok(_song(1)), isFalse);
    expect(ok(_song(2)), isFalse);
    expect(ok(_song(3)), isFalse);
    expect(ok(_song(4, singer: 'a')), isFalse);
    expect(ok(_song(5, singer: 'b')), isTrue);
  });
}
