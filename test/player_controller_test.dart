import 'dart:async';
import 'dart:convert';

import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanade/auth/auth_controller.dart';
import 'package:kanade/library/library_controller.dart';
import 'package:kanade/player/player_controller.dart';
import 'package:kanade/player/player_error.dart';
import 'package:kanade/player/player_session_store.dart';
import 'package:kanade/player/smart_shuffle.dart'
    show smartShuffleEarlySkipSecs;
import 'package:kanade/settings/audio_settings.dart';
import 'package:kanade/src/rust/api/types.dart';
import 'package:kanade/src/rust/frb_generated.dart';
import 'package:media_kit/media_kit.dart';

Song _song(int id) => Song(
  id: id,
  mid: 'm$id',
  name: 'song$id',
  singers: [],
  albumMid: '',
  albumName: '',
  durationSecs: 200,
  mediaMid: 'media$id',
  coverUrl: '',
  vip: false,
  hasHq: true,
  hasFlac: true,
  mvVid: '',
);

class _Api implements RustLibApi {
  final prefs = <String, String>{};
  final lyrics = <int, Completer<Lyric>>{};
  final choruses = <int, Completer<ChorusRange?>>{};
  final qualities = <String, Completer<List<QualityOption>>>{};
  final requests = <int>[];
  final unavailable = <String>{};
  final audioRequests = <String>[];
  UserInfo? user;
  @override
  UserInfo? crateApiMusicCurrentUser() => user;
  @override
  Future<void> crateApiMusicLogout() async {}
  @override
  Future<void> crateApiMusicClearCache() async {}
  @override
  String? crateApiMusicGetPref({required String key}) => prefs[key];
  @override
  void crateApiMusicSetPref({required String key, required String value}) {
    prefs[key] = value;
  }

  @override
  void crateApiMusicActivateAudio({required String source}) {}

  @override
  Future<Lyric> crateApiMusicGetLyric({required String mid, required int id}) =>
      (lyrics[id] ??= Completer<Lyric>()).future;
  @override
  Future<ChorusRange?> crateApiMusicGetSongChorus({required int id}) {
    requests.add(id);
    return (choruses[id] ??= Completer<ChorusRange?>()).future;
  }

  @override
  Future<List<QualityOption>> crateApiMusicGetSongQualities({
    required String mid,
  }) => (qualities[mid] ??= Completer<List<QualityOption>>()).future;
  @override
  String? crateApiMusicGetCachedAudio({
    required String mid,
    required Quality quality,
  }) => unavailable.contains(mid) ? null : 'C:/test/$mid.mp3';
  @override
  Future<SongUrl> crateApiMusicGetSongUrl({
    required String mid,
    required String mediaMid,
    required Quality quality,
  }) async {
    audioRequests.add(mid);
    throw StateError('Unavailable audio: $mid');
  }

  @override
  CachedAudio? crateApiMusicGetAnyCachedAudio({required String mid}) => null;

  @override
  CachedAudio? crateApiMusicGetDownloadedAudio({required String mid}) => null;
  final radarPages = <int>[];
  @override
  Future<List<Song>> crateApiMusicGetRadarSongs({
    required Int64List seed,
    required int page,
  }) async {
    radarPages.add(page);
    return [_song(2), _song(3)];
  }

  final similar = <int, List<Song>>{};
  List<Song> guess = [];
  @override
  Future<List<Song>> crateApiMusicGetSimilarSongs({
    required int songId,
  }) async => similar[songId] ?? [];
  @override
  Future<List<Song>> crateApiMusicGetGuessYouLike() async => guess;
  @override
  Future<void> crateApiMusicReportPlay({required int songId}) async {}

  final playLog = <PlayRecord>[];
  @override
  Future<List<PlayRecord>> crateApiMusicGetPlayLog({
    required int since,
  }) async => List.of(playLog);
  @override
  Future<List<String>> crateApiMusicGetDownloadsSince({
    required int since,
  }) async => [];
  @override
  Future<void> crateApiMusicRecordPlay({required PlayRecord record}) async {
    if (failRecord) throw StateError('db locked');
    playLog.add(record);
  }

  @override
  Future<void> crateApiMusicSetSongLiked({
    required int songId,
    required bool liked,
  }) async {}

  /// 设了就当作拉到的红心列表，没设就当拉取失败。
  List<int>? likedSongIds;

  /// 设了就等它完成才回红心列表。
  Completer<void>? likedReply;
  @override
  Future<Int64List> crateApiMusicGetLikedSongIds() async {
    await likedReply?.future;
    return Int64List.fromList(likedSongIds ?? (throw StateError('offline')));
  }

  bool failRecord = false;
  int forgets = 0;
  @override
  Future<void> crateApiMusicForgetPlay({
    required int at,
    required String mid,
  }) async {
    forgets++;
    playLog.removeWhere((r) => r.at == at && r.mid == mid);
  }

  void complete(int id) {
    lyrics[id]!.complete(Lyric(lines: const [], plain: 'lyric$id'));
    choruses[id]!.complete(
      ChorusRange(startMs: id * 1000, endMs: id * 1000 + 500),
    );
    qualities['m$id']!.complete(const [
      QualityOption(quality: Quality.high, available: true),
    ]);
  }

  void reset() {
    prefs.clear();
    lyrics.clear();
    choruses.clear();
    qualities.clear();
    requests.clear();
    unavailable.clear();
    audioRequests.clear();
    radarPages.clear();
    playLog.clear();
    user = null;
    similar.clear();
    guess = [];
    failRecord = false;
    forgets = 0;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Streams implements PlayerStream {
  _Streams(this._engine);
  final _Engine _engine;
  @override
  Stream<bool> get playing => _engine.playingEvents.stream;
  @override
  Stream<bool> get buffering => const Stream.empty();
  @override
  Stream<bool> get completed => const Stream.empty();
  @override
  Stream<Duration> get position => _engine.positionEvents.stream;
  @override
  Stream<Duration> get duration => _engine.durationEvents.stream;
  @override
  Stream<String> get error => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine implements Player {
  final opened = <Playable>[];
  bool disposed = false;
  final playingEvents = StreamController<bool>.broadcast(sync: true);
  final durationEvents = StreamController<Duration>.broadcast(sync: true);
  final positionEvents = StreamController<Duration>.broadcast(sync: true);
  @override
  PlayerState state = const PlayerState();
  @override
  PlayerStream get stream => _Streams(this);

  /// 当成这首已经加载好、放起来了。
  void start() {
    state = const PlayerState(duration: Duration(seconds: 200));
    durationEvents.add(state.duration);
    playingEvents.add(true);
  }

  /// 一秒一秒地放了 [secs] 秒，再拖回开头。
  void listen(int secs) {
    for (var s = 0; s <= secs; s++) {
      positionEvents.add(Duration(seconds: s));
    }
    positionEvents.add(Duration.zero);
  }

  @override
  Future<void> pause() async {}

  @override
  PlatformPlayer? get platform => null;
  @override
  Future<void> open(Playable media, {bool play = true}) async {
    opened.add(media);
  }

  final volumes = <double>[];
  @override
  Future<void> setVolume(double volume) async => volumes.add(volume);
  @override
  Future<void> dispose() async {
    disposed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final api = _Api();
  setUpAll(() => RustLib.initMock(api: api));
  setUp(api.reset);

  late AuthController auth;
  late PlayerController player;
  late _Engine engine;
  void create() {
    auth = AuthController(watchSession: false);
    engine = _Engine();
    player = PlayerController(auth, audio: AudioSettings(), player: engine);
  }

  void close() {
    player.dispose();
    auth.dispose();
  }

  testWidgets('playAt selects the requested index', (tester) async {
    create();
    addTearDown(close);
    await player.playList([_song(1), _song(2)], 0);
    await player.playAt(1);
    expect((engine.opened.last as Media).uri, contains('m2.mp3'));
    expect(player.current?.mid, 'm2');
    expect(player.index, 1);
  });

  testWidgets('restore loads metadata without playing', (tester) async {
    PlayerSessionStore().write([_song(1)], 0, 'shuffle');
    create();
    expect(player.mode, PlayMode.shuffle);
    expect(api.requests, [1]);
    api.complete(1);
    await tester.pump();
    expect(player.lyric?.plain, 'lyric1');
    expect(player.chorus?.startMs, 1000);
    expect(engine.opened, isEmpty);
    expect(player.playing, isFalse);
    close();
  });

  testWidgets('restored radio keeps fetching from the next page', (
    tester,
  ) async {
    PlayerSessionStore().write(
      [_song(1), _song(2)],
      1,
      'sequence',
      radio: {
        'kind': 'radar',
        'seed': [1],
        'id': null,
        'pages': 1,
      },
    );
    create();
    addTearDown(close);
    await player.play();
    await tester.pump();
    expect(api.radarPages, [2]);
    expect(player.queue.map((s) => s.mid), ['m1', 'm2', 'm3']);
  });

  testWidgets('sleep timer pauses, or waits for the song when asked', (
    tester,
  ) async {
    create();
    addTearDown(close);
    await player.playList([_song(1)], 0);
    engine.start();
    player.setSleepTimer(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    expect(player.playing, isFalse);
    expect(player.sleepAt, isNull);

    engine.start();
    player.setSleepAfterSong(true);
    expect(api.prefs['sleep_after_song'], 'true');
    player.setSleepTimer(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    expect(player.playing, isTrue);
    expect(player.sleepAt, isNotNull);
    // 等这首放完时关掉开关，当场停
    player.setSleepAfterSong(false);
    expect(player.playing, isFalse);
    expect(player.sleepAt, isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a restored smart round carries on in its order', (tester) async {
    api.prefs['play_mode'] = 'shuffle';
    api.prefs['smart_shuffle'] = 'true';
    PlayerSessionStore().write(
      [for (var i = 1; i <= 4; i++) _song(i)],
      0,
      'shuffle',
      round: ['m3', 'm2', 'm4'],
    );
    create();
    addTearDown(close);
    final played = <String>[];
    for (var i = 0; i < 3; i++) {
      await player.next();
      played.add(player.current!.mid);
    }
    expect(played, ['m3', 'm2', 'm4']);
    expect(
      jsonDecode(api.prefs['last_session']!)['round'],
      isNull,
      reason: 'the round is used up',
    );
  });

  testWidgets('restored recommendations right after play next', (tester) async {
    PlayerSessionStore().write(
      [for (var i = 1; i <= 5; i++) _song(i)],
      0,
      'shuffle',
      liked: true,
      recommended: {'m2', 'm3'},
    );
    create();
    addTearDown(close);
    await player.next();
    expect(player.current!.mid, 'm2');
    await player.next();
    expect(player.current!.mid, 'm3');
  });

  testWidgets('restored recommendations further on are not pinned', (
    tester,
  ) async {
    PlayerSessionStore().write(
      [for (var i = 1; i <= 6; i++) _song(i)],
      1,
      'sequence',
      liked: true,
      recommended: {'m5'},
    );
    create();
    addTearDown(close);
    await player.next();
    expect(player.current!.mid, 'm3');
    expect(player.queue.map((s) => s.mid), isNot(contains('m5')));
    expect(player.recommended, isEmpty);
  });

  testWidgets('seeking a restored song plays from there', (tester) async {
    PlayerSessionStore().write([_song(1)], 0, 'sequence');
    create();
    addTearDown(close);
    await player.seek(const Duration(seconds: 42));
    expect((engine.opened.single as Media).start, const Duration(seconds: 42));
  });

  testWidgets('switching clears chorus and discards stale metadata', (
    tester,
  ) async {
    create();
    await player.playList([_song(1)], 0);
    await player.playList([_song(2)], 0);
    expect(player.chorus, isNull);
    api.complete(2);
    await tester.pump();
    api.complete(1);
    await tester.pump();
    expect(api.requests, [1, 2]);
    expect(player.lyric?.plain, 'lyric2');
    expect(player.chorus?.startMs, 2000);
    expect(player.qualityOptions, hasLength(1));
    await player.playList([], -1);
    expect(player.current, isNull);
    expect(player.lyric, isNull);
    expect(player.chorus, isNull);
    expect(player.qualityOptions, isEmpty);
    close();
  });

  testWidgets('empty queue invalidates pending requests', (tester) async {
    create();
    await player.playList([_song(1)], 0);
    await player.playList([], -1);
    api.complete(1);
    await tester.pump();
    expect(player.chorus, isNull);
    expect(player.lyric, isNull);
    expect(player.qualityOptions, isEmpty);
    expect(player.qualitiesLoading, isFalse);
    close();
  });

  testWidgets('disposal invalidates pending requests', (tester) async {
    create();
    await player.playList([_song(1)], 0);
    close();
    api.complete(1);
    await tester.pump();
    expect(player.chorus, isNull);
    expect(player.lyric, isNull);
    expect(engine.disposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('library drops a liked list fetched for the previous account', (
    tester,
  ) async {
    api
      ..likedSongIds = [2, 3]
      ..likedReply = Completer();
    addTearDown(() {
      api
        ..likedSongIds = null
        ..likedReply = null;
    });
    final auth = AuthController(watchSession: false)
      ..user = const UserInfo(uin: '1', nickname: '', avatarUrl: '');
    final library = LibraryController(auth);
    addTearDown(() {
      library.dispose();
      auth.dispose();
    });
    await auth.logout();
    api.likedReply!.complete();
    await tester.pump();
    expect(library.likedCount, 0);
  });

  testWidgets('failed songs are skipped once and manual selection retries', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final engine = _Engine();
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: engine,
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    api.unavailable.addAll(['m1', 'm2', 'm3']);
    await player.playList([_song(1), _song(2), _song(3)], 0);
    expect(api.audioRequests, ['m1', 'm2', 'm3']);
    expect(engine.opened, isEmpty);
    expect(player.loading, isFalse);
    expect(player.playing, isFalse);
    expect(player.error, isA<PlaybackFailed>());

    api.unavailable.remove('m2');
    await player.playAt(0);
    expect(api.audioRequests, ['m1', 'm2', 'm3', 'm1']);
    expect(player.current?.mid, 'm2');
    expect(engine.opened, hasLength(1));
    expect(player.error, isNull);
    expect(player.loading, isFalse);
  });

  testWidgets('shuffle consumes next songs in insertion order', (tester) async {
    final auth = AuthController(watchSession: false);
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: _Engine(),
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    await player.playList([_song(1), _song(2)], 0);
    player.setMode(PlayMode.shuffle);
    player.playNext(_song(3));
    player.playNext(_song(4));
    await player.next();
    expect(player.current?.mid, 'm4');
    await player.next();
    expect(player.current?.mid, 'm3');
  });

  testWidgets('a failed next song keeps the rest playing next', (tester) async {
    final auth = AuthController(watchSession: false);
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: _Engine(),
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    await player.playList([for (var i = 1; i <= 6; i++) _song(i)], 0);
    player.setMode(PlayMode.shuffle);
    player.playNext(_song(10));
    player.playNext(_song(11));
    player.playNext(_song(12));
    api.unavailable.add('m12');
    await player.next();
    expect(player.current?.mid, 'm11');
    await player.next();
    expect(player.current?.mid, 'm10');
  });

  testWidgets('the later of two smart shuffle plays wins', (tester) async {
    final auth = AuthController(watchSession: false);
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: _Engine(),
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    player.setMode(PlayMode.shuffle);
    player.setSmartShuffle(true);
    final first = player.playList([
      for (var i = 1; i <= 4; i++) _song(i),
    ], null);
    final second = player.playList([
      for (var i = 11; i <= 14; i++) _song(i),
    ], null);
    await Future.wait([first, second]);
    expect(player.queue.first.mid, 'm11');
    expect(int.parse(player.current!.mid.substring(1)), greaterThan(10));
  });

  testWidgets('smart shuffle skips failed songs along the round', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    addTearDown(auth.dispose);
    // 顺着列表跳的话，放不了的那几首一定是连到 m11 的一串连号；按这一轮跳，偶尔才会这样
    var sequential = 0;
    const trials = 10;
    for (var t = 0; t < trials; t++) {
      api.reset();
      final player = PlayerController(
        auth,
        audio: AudioSettings(),
        player: _Engine(),
        loadDisplayMetadata: false,
      );
      await player.playList([for (var i = 1; i <= 12; i++) _song(i)], 0);
      player.setMode(PlayMode.shuffle);
      player.setSmartShuffle(true);
      api.unavailable.addAll([for (var i = 2; i <= 11; i++) 'm$i']);
      api.audioRequests.clear();
      await player.next();
      expect(player.current!.mid, 'm12');
      final tried = [
        for (final m in api.audioRequests) int.parse(m.substring(1)),
      ];
      expect(tried.toSet(), hasLength(tried.length));
      // 只记取不到缓存的，m12 不在里面
      if (tried.isEmpty ||
          tried.join() == [for (var i = tried.first; i <= 11; i++) i].join()) {
        sequential++;
      }
      player.dispose();
    }
    expect(sequential, lessThan(trials));
  });

  testWidgets('smart shuffle plays every song once per round', (tester) async {
    final auth = AuthController(watchSession: false);
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: _Engine(),
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    await player.playList([for (var i = 1; i <= 8; i++) _song(i)], 0);
    player.setMode(PlayMode.shuffle);
    player.setSmartShuffle(true);
    final played = {player.current!.mid};
    for (var i = 0; i < 7; i++) {
      await player.next();
      played.add(player.current!.mid);
    }
    expect(played, hasLength(8));
    final last = player.current!.mid;
    await player.next();
    expect(player.current!.mid, isNot(last));
  });

  group('recommendations in liked', () {
    late AuthController auth;
    late _Engine engine;
    late PlayerController player;
    final liked = [for (var i = 1; i <= 8; i++) _song(i)];
    bool isRec(String mid) => !liked.any((s) => s.mid == mid);
    final likedNow = <String>{};

    /// 当前这首放起来，听到 90%。
    void hear() {
      engine.start();
      engine.positionEvents.add(const Duration(seconds: 180));
    }

    /// 一首首往下放，直到当前这首后面插好了至少 [count] 首推荐。
    Future<void> untilRecs(WidgetTester tester, {int count = 1}) async {
      while (player.recommended.length < count || isRec(player.current!.mid)) {
        await player.next();
        hear();
        await tester.pump();
      }
    }

    // 要在测试里建，放在 setUp 里它的 Future 不归测试的假时钟管，会一直等不到
    void create() {
      api.user = const UserInfo(uin: '1', nickname: '', avatarUrl: '');
      for (var i = 1; i <= 8; i++) {
        api.similar[i] = [for (var j = 0; j < 6; j++) _song(100 * i + j)];
      }
      likedNow
        ..clear()
        ..addAll(liked.map((s) => s.mid));
      auth = AuthController(watchSession: false);
      engine = _Engine();
      player = PlayerController(
        auth,
        audio: AudioSettings(),
        player: engine,
        loadDisplayMetadata: false,
        isLiked: (s) => likedNow.contains(s.mid),
      );
      player.setRecommendInLiked(true);
      addTearDown(() {
        player.dispose();
        auth.dispose();
      });
    }

    testWidgets('one or two after every one to three liked songs', (
      tester,
    ) async {
      create();
      await player.playList(liked, 0, liked: true);
      hear();
      final played = [player.current!.mid];
      for (var n = 0; n < 40; n++) {
        await tester.pump();
        await player.next();
        hear();
        played.add(player.current!.mid);
        expect(player.queue.length, lessThanOrEqualTo(liked.length + 2));
      }
      final recs = played.where(isRec).toList();
      expect(recs, isNotEmpty);
      expect(recs.toSet(), hasLength(recs.length));
      var likedRun = 0;
      var recRun = 0;
      for (final mid in played) {
        if (isRec(mid)) {
          if (recRun == 0) expect(likedRun, inInclusiveRange(1, 3));
          recRun++;
          likedRun = 0;
          expect(recRun, lessThanOrEqualTo(2));
        } else {
          likedRun++;
          recRun = 0;
        }
      }
      // 推荐歌放过就从队列里拿掉
      expect(
        player.queue.where((s) => isRec(s.mid)).length,
        lessThanOrEqualTo(2),
      );
    });

    testWidgets('picked from the song heard to 90%', (tester) async {
      create();
      await player.playList(liked, 0, liked: true);
      hear();
      await tester.pump();
      await untilRecs(tester);
      final seed = player.current!;
      final rec = player.queue[player.index + 1];
      expect(api.similar[seed.id]!.map((s) => s.mid), contains(rec.mid));
    });

    testWidgets('songs skipped before 90% are not counted', (tester) async {
      create();
      await player.playList(liked, 0, liked: true);
      for (var n = 0; n < 12; n++) {
        engine.start();
        engine.positionEvents.add(const Duration(seconds: 170));
        await tester.pump();
        await player.next();
      }
      expect(player.recommended, isEmpty);
      expect(player.queue, hasLength(liked.length));
    });

    testWidgets('not in other lists', (tester) async {
      create();
      await player.playList(liked, 0);
      for (var n = 0; n < 10; n++) {
        await tester.pump();
        await player.next();
        expect(isRec(player.current!.mid), isFalse);
      }
      expect(player.queue, hasLength(liked.length));
    });

    testWidgets('kept out of the play log and dropped when turned off', (
      tester,
    ) async {
      create();
      await player.playList(liked, 0, liked: true);
      hear();
      while (!isRec(player.current!.mid)) {
        await tester.pump();
        await player.next();
        hear();
      }
      final rec = player.current!.mid;
      await player.next();
      await tester.pump();
      expect(api.playLog.map((r) => r.mid), isNot(contains(rec)));
      expect(api.playLog, isNotEmpty);
      // 等到下一批推荐插好、还没轮到
      await untilRecs(tester);
      player.setRecommendInLiked(false);
      expect(player.recommended, isEmpty);
      expect(player.queue.map((s) => s.mid), liked.map((s) => s.mid));
    });

    testWidgets('liked ones stay when turned off', (tester) async {
      create();
      await player.playList(liked, 0, liked: true);
      hear();
      await tester.pump();
      await untilRecs(tester);
      final rec = player.queue[player.index + 1].mid;
      likedNow.add(rec);
      player.setRecommendInLiked(false);
      expect(player.queue.map((s) => s.mid), contains(rec));
      expect(player.recommended, isEmpty);
    });

    testWidgets('go after songs queued to play next', (tester) async {
      create();
      await player.playList(liked, 0, liked: true);
      for (var n = 0; ; n++) {
        final queued = _song(900 + n);
        player.playNext(queued);
        hear();
        await tester.pump();
        if (player.recommended.isNotEmpty) {
          expect(player.queue[player.index + 1].mid, queued.mid);
          await player.next();
          expect(player.current!.mid, queued.mid);
          await player.next();
          expect(player.recommended, contains(player.current!.mid));
          return;
        }
        // 插队的歌不数，放完它再往下
        await player.next();
        hear();
        await tester.pump();
        await player.next();
      }
    });

    testWidgets('skipped-over ones are dropped', (tester) async {
      create();
      await player.playList(liked, 0, liked: true);
      hear();
      await tester.pump();
      await untilRecs(tester, count: 2);
      final i = player.index;
      final first = player.queue[i + 1].mid;
      final second = player.queue[i + 2].mid;
      await player.playAt(i + 2);
      expect(player.current!.mid, second);
      expect(player.queue.map((s) => s.mid), isNot(contains(first)));
      expect(player.recommended, {second});
    });

    testWidgets('dragged out of the play-next spot become ordinary songs', (
      tester,
    ) async {
      create();
      await player.playList(liked, 0, liked: true);
      hear();
      await tester.pump();
      await untilRecs(tester);
      final rec = player.queue[player.index + 1].mid;
      player.moveQueue(player.index + 1, 0);
      expect(player.recommended, isNot(contains(rec)));
      await player.next();
      await player.next();
      expect(player.queue.map((s) => s.mid), contains(rec));
    });

    testWidgets('going back keeps the batch', (tester) async {
      create();
      await player.playList(liked, 0, liked: true);
      hear();
      await tester.pump();
      await untilRecs(tester);
      final seed = player.current!.mid;
      final rec = player.queue[player.index + 1].mid;
      // 放到 90% 时按上一首只会回到开头
      engine.positionEvents.add(Duration.zero);
      await player.previous();
      expect(player.recommended, contains(rec));
      await player.next();
      expect(player.current!.mid, seed);
      await player.next();
      expect(player.current!.mid, rec);
    });

    testWidgets('removing the playing one keeps it out of the play log', (
      tester,
    ) async {
      create();
      await player.playList(liked, 0, liked: true);
      hear();
      while (!isRec(player.current!.mid)) {
        await tester.pump();
        await player.next();
        hear();
      }
      final rec = player.current!.mid;
      await player.removeAt(player.index);
      await tester.pump();
      expect(player.queue.map((s) => s.mid), isNot(contains(rec)));
      expect(api.playLog.map((r) => r.mid), isNot(contains(rec)));
    });

    testWidgets('liked while playing goes into the play log', (tester) async {
      create();
      await player.playList(liked, 0, liked: true);
      hear();
      while (!isRec(player.current!.mid)) {
        await tester.pump();
        await player.next();
        hear();
      }
      final rec = player.current!.mid;
      likedNow.add(rec);
      await player.next();
      await tester.pump();
      expect(api.playLog.map((r) => r.mid), contains(rec));
    });
  });

  testWidgets('smart shuffle play starts the round with its first song', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: _Engine(),
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    player.setMode(PlayMode.shuffle);
    player.setSmartShuffle(true);
    await player.playList([for (var i = 1; i <= 8; i++) _song(i)], null);
    final played = {player.current!.mid};
    for (var i = 0; i < 7; i++) {
      await player.next();
      played.add(player.current!.mid);
    }
    expect(played, hasLength(8));
  });

  testWidgets('leaving shuffle while a round is built follows the new mode', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: _Engine(),
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    await player.playList([for (var i = 1; i <= 8; i++) _song(i)], 2);
    player.setMode(PlayMode.shuffle);
    player.setSmartShuffle(true);
    final pending = player.next();
    player.setMode(PlayMode.sequence);
    await pending;
    expect(player.current!.mid, 'm4');
  });

  testWidgets('a smart shuffle next overtaken by a tap keeps the tapped song', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: _Engine(),
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    await player.playList([for (var i = 1; i <= 8; i++) _song(i)], 0);
    player.setMode(PlayMode.shuffle);
    player.setSmartShuffle(true);
    // 第一次下一首要先读播放记录排一轮，读的时候点了别的歌
    final pending = player.next();
    await player.playAt(5);
    await pending;
    expect(player.current!.mid, 'm6');
  });

  testWidgets('a play-next song stays in the smart round after a tap', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: _Engine(),
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    await player.playList([for (var i = 1; i <= 8; i++) _song(i)], 0);
    player.setMode(PlayMode.shuffle);
    player.setSmartShuffle(true);
    await player.next();
    player.playNext(_song(9));
    // 手动点了别的歌，插队不算数了；这一轮还剩 6 首，其中要有它
    await player.playAt(
      player.queue.indexWhere(
        (s) => s.mid != 'm9' && s.mid != 'm1' && s.mid != player.current!.mid,
      ),
    );
    final played = <String>{};
    for (var i = 0; i < 6; i++) {
      await player.next();
      played.add(player.current!.mid);
    }
    expect(played, contains('m9'));
  });

  testWidgets('shuffle previous walks back through played songs', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: _Engine(),
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    await player.playList([for (var i = 1; i <= 8; i++) _song(i)], 0);
    player.setMode(PlayMode.shuffle);
    final played = [player.current!.mid];
    for (var i = 0; i < 3; i++) {
      await player.next();
      played.add(player.current!.mid);
    }
    for (var i = played.length - 2; i >= 0; i--) {
      await player.previous();
      expect(player.current?.mid, played[i]);
    }
  });

  testWidgets('going back to a song just skipped forgets the skip', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final engine = _Engine();
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: engine,
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    await player.playList([_song(1), _song(2), _song(3)], 0);
    engine.start();
    await player.next();
    engine.start();
    await tester.pump();
    expect(api.playLog.map((r) => r.mid), ['m1']);
    await player.previous();
    await tester.pump();
    expect(player.current?.mid, 'm1');
    expect(api.playLog, isEmpty, reason: 'backing out of m2 is no skip either');
  });

  group('a skip stays recorded', () {
    late _Engine engine;
    late PlayerController player;

    /// 放 m1，切到 m2。播放器要在 testWidgets 里建，计时才走假时钟。
    Future<void> skipFirst(WidgetTester tester) async {
      final auth = AuthController(watchSession: false);
      engine = _Engine();
      player = PlayerController(
        auth,
        audio: AudioSettings(),
        player: engine,
        loadDisplayMetadata: false,
      );
      addTearDown(() {
        player.dispose();
        auth.dispose();
      });
      await player.playList([_song(1), _song(2), _song(3)], 0);
      engine.start();
      await player.next();
      engine.start();
      await tester.pump();
    }

    testWidgets('after the next song was really listened to', (tester) async {
      await skipFirst(tester);
      engine.listen(smartShuffleEarlySkipSecs);
      await player.previous();
      await tester.pump();
      expect(player.current?.mid, 'm1');
      expect(api.playLog.map((r) => r.mid), ['m1', 'm2']);
    });

    testWidgets('after a pause', (tester) async {
      await skipFirst(tester);
      await player.pause();
      await player.previous();
      await tester.pump();
      expect(player.current?.mid, 'm1');
      expect(api.playLog.map((r) => r.mid), ['m1']);
    });

    testWidgets('and nothing is removed when it was never saved', (
      tester,
    ) async {
      api.failRecord = true;
      await skipFirst(tester);
      await player.previous();
      await tester.pump();
      expect(player.current?.mid, 'm1');
      expect(api.forgets, 0);
    });
  });

  testWidgets('shuffle: going back along history forgets the skip', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final engine = _Engine();
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: engine,
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    await player.playList([for (var i = 1; i <= 6; i++) _song(i)], 0);
    player.setMode(PlayMode.shuffle);
    engine.start();
    await player.next();
    engine.start();
    await tester.pump();
    expect(api.playLog.map((r) => r.mid), ['m1']);
    await player.previous();
    await tester.pump();
    expect(player.current?.mid, 'm1');
    expect(api.playLog, isEmpty);
  });

  testWidgets('smart shuffle: the song backed out of comes next again', (
    tester,
  ) async {
    api.prefs['smart_shuffle'] = 'true';
    final auth = AuthController(watchSession: false);
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: _Engine(),
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    await player.playList([for (var i = 1; i <= 6; i++) _song(i)], 0);
    player.setMode(PlayMode.shuffle);
    await player.next();
    final left = player.current!.mid;
    await player.previous();
    expect(player.current?.mid, 'm1');
    await player.next();
    expect(player.current?.mid, left);
  });

  testWidgets('manual selection overrides pending next songs', (tester) async {
    final auth = AuthController(watchSession: false);
    final player = PlayerController(
      auth,
      audio: AudioSettings(),
      player: _Engine(),
      loadDisplayMetadata: false,
    );
    addTearDown(() {
      player.dispose();
      auth.dispose();
    });
    await player.playList([_song(1), _song(2)], 0);
    player.setMode(PlayMode.shuffle);
    player.playNext(_song(3));
    player.playNext(_song(4));
    await player.playAt(3);
    expect(player.current?.mid, 'm2');
    player.playNext(_song(5));
    await player.next();
    expect(player.current?.mid, 'm5');
  });

  testWidgets('volume reaches the engine without notifying the player', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final audio = AudioSettings();
    final engine = _Engine();
    final player = PlayerController(
      auth,
      audio: audio,
      player: engine,
      loadDisplayMetadata: false,
    );
    var notified = 0;
    player.addListener(() => notified++);
    addTearDown(() {
      player.dispose();
      audio.dispose();
      auth.dispose();
    });
    audio.setVolume(30);
    expect(engine.volumes.last, 30);
    expect(notified, 0);
  });
}
