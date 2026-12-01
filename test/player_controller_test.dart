import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanade/auth/auth_controller.dart';
import 'package:kanade/data/song_json.dart';
import 'package:kanade/library/library_controller.dart';
import 'package:kanade/player/android_playback_connection.dart';
import 'package:kanade/player/playback_messages.dart';
import 'package:kanade/player/player_controller.dart';
import 'package:kanade/player/player_error.dart';
import 'package:kanade/player/player_session_store.dart';
import 'package:kanade/player/smart_shuffle.dart'
    show smartShuffleEarlySkipSecs;
import 'package:kanade/settings/locale_controller.dart';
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

  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> dispose() async {
    disposed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Socket implements Socket {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Connection implements AndroidPlaybackConnection {
  final _updates = StreamController<PlaybackMessage>.broadcast(sync: true);
  final _restarts = StreamController<void>.broadcast(sync: true);
  final calls = <(String, Object?)>[];

  /// 设了就等它完成才回复。
  Completer<void>? reply;

  /// 设了就以它失败回复。
  Object? failure;
  void update(PlaybackMessage message) => _updates.add(message);
  void restart() => _restarts.add(null);
  bool get listened => _updates.hasListener || _restarts.hasListener;
  @override
  Stream<PlaybackMessage> get state => _updates.stream;
  @override
  Stream<void> get restarts => _restarts.stream;
  @override
  Future<Socket> connect() async => _Socket();
  @override
  void setWatching(bool watching) {}
  @override
  Future<Object?> call(PlaybackOp op, [Object? argument]) async {
    calls.add((op.name, argument));
    await reply?.future;
    if (failure case final failure?) throw failure;
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PlaybackMessage _snapshot(List<Song> queue, int index) => {
  'queue': queue.map(songToJson).toList(),
  'index': index,
  'playing': false,
  'loading': false,
  'buffering': false,
  'duration': 200000,
  'defaultQuality': 'high',
  'quality': 'high',
  'actualQuality': null,
  'mode': 'sequence',
  'volume': 100,
  'fade': 0,
  'sleepAt': null,
  'sleepAfterSong': false,
  'floatOutput': false,
  'normalizeVolume': false,
  'smartShuffle': false,
  'recommendInLiked': false,
  'recommended': <String>[],
  'eqEnabled': false,
  // 过 JSON 后整数 dB 是 int
  'eqBands': List.filled(PlayerController.eqFrequencies.length, 0),
  'error': null,
};

void main() {
  final api = _Api();
  setUpAll(() => RustLib.initMock(api: api));
  setUp(api.reset);

  for (final remote in [false, true]) {
    late AuthController auth;
    late LibraryController library;
    late LocaleController locale;
    late PlayerController player;
    late _Engine engine;
    _Connection? connection;
    void create() {
      auth = AuthController(watchSession: false);
      library = LibraryController(auth);
      locale = LocaleController();
      engine = _Engine();
      player = remote
          ? PlayerController.android(
              auth,
              library,
              locale,
              connection = _Connection(),
            )
          : PlayerController(auth, player: engine);
    }

    void close() {
      player.dispose();
      library.dispose();
      locale.dispose();
      auth.dispose();
    }

    Future<void> select(List<Song> queue, int index) async {
      if (remote) {
        connection!.update(_snapshot(queue, index));
      } else {
        await player.playList(queue, index);
      }
    }

    testWidgets(
      '${remote ? "remote" : "local"}: playAt selects the requested index',
      (tester) async {
        create();
        addTearDown(close);
        await select([_song(1), _song(2)], 0);
        await player.playAt(1);
        if (remote) {
          expect(connection!.calls, [('playAt', 1)]);
          connection!.update(_snapshot([_song(1), _song(2)], 1));
          expect(engine.opened, isEmpty);
        } else {
          expect((engine.opened.last as Media).uri, contains('m2.mp3'));
        }
        expect(player.current?.mid, 'm2');
        expect(player.index, 1);
      },
    );

    testWidgets(
      '${remote ? "remote" : "local"}: restore loads metadata without playing',
      (tester) async {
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
      },
    );

    if (!remote) {
      testWidgets('local: restored position waits for play', (tester) async {
        PlayerSessionStore().write([_song(1)], 0, 'sequence');
        create();
        addTearDown(close);
        await player.restorePosition(const Duration(seconds: 42));
        expect(engine.opened, isEmpty);
        expect(player.position.value, const Duration(seconds: 42));
        await player.play();
        expect(
          (engine.opened.single as Media).start,
          const Duration(seconds: 42),
        );
      });

      testWidgets('local: restored radio keeps fetching from the next page', (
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

      testWidgets('local: a restored smart round carries on in its order', (
        tester,
      ) async {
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

      testWidgets('local: restored recommendations right after play next', (
        tester,
      ) async {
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

      testWidgets('local: restored recommendations further on are not pinned', (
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

      testWidgets('local: seeking a restored song plays from there', (
        tester,
      ) async {
        PlayerSessionStore().write([_song(1)], 0, 'sequence');
        create();
        addTearDown(close);
        await player.seek(const Duration(seconds: 42));
        expect(
          (engine.opened.single as Media).start,
          const Duration(seconds: 42),
        );
      });
    }

    testWidgets(
      '${remote ? "remote" : "local"}: switching clears chorus and discards stale metadata',
      (tester) async {
        create();
        await select([_song(1)], 0);
        await select([_song(2)], 0);
        expect(player.chorus, isNull);
        api.complete(2);
        await tester.pump();
        api.complete(1);
        await tester.pump();
        expect(api.requests, [1, 2]);
        expect(player.lyric?.plain, 'lyric2');
        expect(player.chorus?.startMs, 2000);
        expect(player.qualityOptions, hasLength(1));
        await select([], -1);
        expect(player.current, isNull);
        expect(player.lyric, isNull);
        expect(player.chorus, isNull);
        expect(player.qualityOptions, isEmpty);
        close();
      },
    );

    testWidgets(
      '${remote ? "remote" : "local"}: empty queue invalidates pending requests',
      (tester) async {
        create();
        await select([_song(1)], 0);
        await select([], -1);
        api.complete(1);
        await tester.pump();
        expect(player.chorus, isNull);
        expect(player.lyric, isNull);
        expect(player.qualityOptions, isEmpty);
        expect(player.qualitiesLoading, isFalse);
        close();
      },
    );

    testWidgets(
      '${remote ? "remote" : "local"}: disposal invalidates pending requests',
      (tester) async {
        create();
        await select([_song(1)], 0);
        close();
        api.complete(1);
        await tester.pump();
        expect(player.chorus, isNull);
        expect(player.lyric, isNull);
        expect(remote ? !connection!.listened : engine.disposed, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('remote commands retain wire format without a local engine', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final library = LibraryController(auth);
    final locale = LocaleController();
    late _Connection connection;
    final player = PlayerController.android(
      auth,
      library,
      locale,
      connection = _Connection(),
    );
    await player.playList([_song(1)], 0);
    expect(connection.calls.single.$1, 'playList');
    expect(connection.calls.single.$2, [
      [
        {
          'id': 1,
          'mid': 'm1',
          'name': 'song1',
          'singers': <Object?>[],
          'albumMid': '',
          'albumName': '',
          'durationSecs': 200,
          'mediaMid': 'media1',
          'coverUrl': '',
          'vip': false,
          'hasHq': true,
          'hasFlac': true,
          'mvVid': '',
          'gainDb': 0.0,
          'genre': 0,
        },
      ],
      0,
      true,
      false,
    ]);
    await player.pause();
    await player.seek(const Duration(seconds: 5));
    player.setMode(PlayMode.shuffle);
    player.setSmartShuffle(true);
    player.setSleepTimer(const Duration(minutes: 1));
    await player.setVolume(25);
    player.setNormalizeVolume(true);
    player.setEqEnabled(true);
    final bands = List<double>.filled(PlayerController.eqFrequencies.length, 0)
      ..[3] = 4.5;
    player.setEqBands(bands);
    await tester.pump();
    expect(connection.calls.skip(1).take(8), [
      ('pause', null),
      ('seek', 5000),
      ('mode', 'shuffle'),
      ('smartShuffle', true),
      ('sleep', 60),
      ('volume', 25.0),
      ('normalizeVolume', true),
      ('eqEnabled', true),
    ]);
    // record 里的 List 按引用比，单独比内容
    expect(connection.calls.last.$1, 'eqBands');
    expect(connection.calls.last.$2, bands);
    expect(connection.calls, hasLength(10));
    expect(player.volume, 25);
    player.dispose();
    library.dispose();
    locale.dispose();
    auth.dispose();
  });

  testWidgets('remote syncs likes both ways', (tester) async {
    final auth = AuthController(watchSession: false)
      ..user = const UserInfo(uin: '1', nickname: '', avatarUrl: '');
    final library = LibraryController(auth);
    final locale = LocaleController();
    final connection = _Connection();
    final player = PlayerController.android(auth, library, locale, connection);
    addTearDown(() {
      player.dispose();
      library.dispose();
      locale.dispose();
      auth.dispose();
    });
    final queue = [_song(1), _song(2), _song(3)];
    connection.update({..._snapshot(queue, 0), 'liked': false});
    // 界面在后台时切到了第二首、在通知栏点了红心，回来收到的快照照收
    connection.update({..._snapshot(queue, 1), 'liked': true});
    expect(library.isLiked(_song(2)), isTrue);
    // 界面上给没在放的第三首点红心，马上告诉播放进程
    connection
      ..calls.clear()
      ..reply = Completer();
    await library.toggleLike(_song(3));
    expect(connection.calls.single.$1, 'like');
    expect(connection.calls.single.$2, [songToJson(_song(3)), true]);
    // 回复之前推来的快照可能是改动前的，红心不照收
    connection.update({..._snapshot(queue, 1), 'liked': false});
    expect(library.isLiked(_song(2)), isTrue);
    connection.reply!.complete();
    await tester.pump();
    connection.update({..._snapshot(queue, 1), 'liked': false});
    expect(library.isLiked(_song(2)), isFalse);
  });

  testWidgets('remote ignores the old like after removing the current song', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false)
      ..user = const UserInfo(uin: '1', nickname: '', avatarUrl: '');
    final library = LibraryController(auth);
    final locale = LocaleController();
    final connection = _Connection();
    final player = PlayerController.android(auth, library, locale, connection);
    addTearDown(() {
      player.dispose();
      library.dispose();
      locale.dispose();
      auth.dispose();
    });
    connection.update({
      ..._snapshot([_song(1), _song(2)], 0),
      'liked': true,
    });
    unawaited(player.removeAt(0));
    expect(player.current?.mid, 'm2');
    // 播放进程删之前推来的：index 和红心都是第一首的
    connection.update({
      ..._snapshot([_song(1), _song(2)], 0),
      'liked': true,
    });
    expect(player.current?.mid, 'm2');
    expect(library.isLiked(_song(2)), isFalse);
    connection.update({
      ..._snapshot([_song(2)], 0),
      'liked': false,
    });
    await tester.pump();
    expect(player.queue.map((s) => s.mid), ['m2']);
    expect(library.isLiked(_song(1)), isTrue);
    expect(library.isLiked(_song(2)), isFalse);
  });

  testWidgets('remote hands the reloaded liked list to playback', (
    tester,
  ) async {
    api.likedSongIds = [2, 3];
    addTearDown(() => api.likedSongIds = null);
    final auth = AuthController(watchSession: false)
      ..user = const UserInfo(uin: '1', nickname: '', avatarUrl: '');
    final library = LibraryController(auth);
    final locale = LocaleController();
    final connection = _Connection()..reply = Completer();
    final player = PlayerController.android(auth, library, locale, connection);
    addTearDown(() {
      player.dispose();
      library.dispose();
      locale.dispose();
      auth.dispose();
    });
    await tester.pump();
    expect(connection.calls.single.$1, 'likedIds');
    expect(connection.calls.single.$2, [2, 3]);
    // 播放进程收下整份之前推来的快照，红心不照收
    connection.update({
      ..._snapshot([_song(2)], 0),
      'liked': false,
    });
    expect(library.isLiked(_song(2)), isTrue);
    connection.reply!.complete();
    await tester.pump();
    connection.update({
      ..._snapshot([_song(2)], 0),
      'liked': true,
    });
    expect(library.isLiked(_song(2)), isTrue);
  });

  testWidgets('remote restores the playback queue when a move fails', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final library = LibraryController(auth);
    final locale = LocaleController();
    final connection = _Connection();
    final player = PlayerController.android(auth, library, locale, connection);
    addTearDown(() {
      player.dispose();
      library.dispose();
      locale.dispose();
      auth.dispose();
    });
    final queue = [_song(1), _song(2), _song(3)];
    connection.update(_snapshot(queue, 0));
    // 最近一条不带队列
    connection.update(_snapshot(queue, 0)..remove('queue'));
    connection.failure = StateError('Playback service disconnected');
    player.moveQueue(0, 2);
    expect(player.queue.map((s) => s.mid), ['m2', 'm3', 'm1']);
    await tester.pump();
    expect(player.queue.map((s) => s.mid), ['m1', 'm2', 'm3']);
    expect(player.current?.mid, 'm1');
  });

  testWidgets('remote shows the next song loading after removing the current', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final library = LibraryController(auth);
    final locale = LocaleController();
    final connection = _Connection()..reply = Completer();
    final player = PlayerController.android(auth, library, locale, connection);
    addTearDown(() {
      player.dispose();
      library.dispose();
      locale.dispose();
      auth.dispose();
    });
    final first = {
      ..._snapshot([_song(1), _song(2)], 0),
      'duration': 300000,
      'actualQuality': 'lossless',
    };
    connection
      ..update(first)
      ..update({'position': 60000});
    unawaited(player.removeAt(0));
    void expectNextLoading() {
      expect(player.current?.mid, 'm2');
      expect(player.duration, const Duration(seconds: 200));
      expect(player.actualQuality, isNull);
      expect(player.loading, isTrue);
      expect(player.position.value, Duration.zero);
    }

    expectNextLoading();
    // 播放进程删之前推来的还是第一首的
    connection
      ..update(first)
      ..update({'position': 61000});
    expectNextLoading();
    connection.update({
      ..._snapshot([_song(2)], 0),
      'loading': true,
    });
    connection.reply!.complete();
    await tester.pump();
    expect(player.queue.map((s) => s.mid), ['m2']);
    expectNextLoading();
  });

  testWidgets('remote keeps optimistic changes over stale snapshots', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final library = LibraryController(auth);
    final locale = LocaleController();
    final connection = _Connection();
    final player = PlayerController.android(auth, library, locale, connection);
    addTearDown(() {
      player.dispose();
      library.dispose();
      locale.dispose();
      auth.dispose();
    });
    final queue = [_song(1), _song(2), _song(3)];
    connection.update(_snapshot(queue, 0));
    player.moveQueue(0, 2);
    final local = player.queue;
    player.setMode(PlayMode.shuffle);
    // 挪动不换当前这首，进度照收
    connection.update({'position': 5000});
    expect(player.position.value, const Duration(seconds: 5));
    // 播放进程处理这两条命令之前推来的快照：带旧队列的、不带队列 index 对着旧队列的
    connection.update(_snapshot(queue, 0));
    final stale = _snapshot(queue, 0)..remove('queue');
    connection.update(stale);
    expect(player.queue.map((s) => s.mid), ['m2', 'm3', 'm1']);
    expect(player.current?.mid, 'm1');
    expect(player.mode, PlayMode.shuffle);
    // 处理完推来带新队列的快照，接着放到了第三首；回复之前都留着界面的
    final moved = [_song(2), _song(3), _song(1)];
    connection.update({..._snapshot(moved, 2), 'mode': 'shuffle'});
    connection.update(
      {..._snapshot(moved, 1), 'mode': 'shuffle'}..remove('queue'),
    );
    expect(player.current?.mid, 'm1');
    // 收到回复后按最近的快照套一次，之后的快照照收
    await tester.pump();
    expect(player.queue, same(local));
    expect(player.current?.mid, 'm3');
    expect(player.mode, PlayMode.shuffle);
    connection.update(stale);
    expect(player.mode, PlayMode.sequence);
  });

  testWidgets('remote keeps a change whose reply comes while unwatched', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final library = LibraryController(auth);
    final locale = LocaleController();
    final connection = _Connection();
    final player = PlayerController.android(auth, library, locale, connection);
    addTearDown(() {
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      player.dispose();
      library.dispose();
      locale.dispose();
      auth.dispose();
    });
    connection.update(_snapshot([_song(1)], 0));
    connection.reply = Completer();
    player.setMode(PlayMode.shuffle);
    // 切到后台后播放进程不推快照，手上那条是改动前的
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
    connection.reply!.complete();
    await tester.pump();
    expect(player.mode, PlayMode.shuffle);
  });

  testWidgets('remote resends the liked list after a failure or restart', (
    tester,
  ) async {
    api.likedSongIds = [2, 3];
    addTearDown(() => api.likedSongIds = null);
    final auth = AuthController(watchSession: false)
      ..user = const UserInfo(uin: '1', nickname: '', avatarUrl: '');
    final library = LibraryController(auth);
    final locale = LocaleController();
    final connection = _Connection()..failure = StateError('offline');
    final player = PlayerController.android(auth, library, locale, connection);
    addTearDown(() {
      player.dispose();
      library.dispose();
      locale.dispose();
      auth.dispose();
    });
    await tester.pump();
    expect(connection.calls.where((c) => c.$1 == 'likedIds'), hasLength(1));
    // 没送到的下次连上时补交
    connection.failure = null;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(connection.calls.where((c) => c.$1 == 'likedIds'), hasLength(2));
    connection.restart();
    await tester.pump();
    expect(connection.calls.where((c) => c.$1 == 'likedIds'), hasLength(3));
    expect(connection.calls.last.$2, [2, 3]);
  });

  testWidgets(
    'remote does not resend a liked list from before an account change',
    (tester) async {
      api.likedSongIds = [2, 3];
      addTearDown(() => api.likedSongIds = null);
      final auth = AuthController(watchSession: false)
        ..user = const UserInfo(uin: '1', nickname: '', avatarUrl: '');
      final library = LibraryController(auth);
      final locale = LocaleController();
      final connection = _Connection()..reply = Completer();
      final player = PlayerController.android(
        auth,
        library,
        locale,
        connection,
      );
      addTearDown(() {
        player.dispose();
        library.dispose();
        locale.dispose();
        auth.dispose();
      });
      await tester.pump();
      expect(connection.calls.single.$1, 'likedIds');
      // 送出去的整份在换账号之后才失败
      auth.reloadSession();
      connection.failure = StateError('Playback service disconnected');
      connection.reply!.complete();
      await tester.pump();
      connection.failure = null;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(connection.calls.where((c) => c.$1 == 'likedIds'), hasLength(1));
    },
  );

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
    final locale = LocaleController();
    final connection = _Connection();
    final player = PlayerController.android(auth, library, locale, connection);
    addTearDown(() {
      player.dispose();
      library.dispose();
      locale.dispose();
      auth.dispose();
    });
    auth.reloadSession();
    api.likedReply!.complete();
    await tester.pump();
    expect(library.likedCount, 0);
    expect(connection.calls.where((c) => c.$1 == 'likedIds'), isEmpty);
  });

  testWidgets('player state survives the snapshot round trip', (tester) async {
    final auth = AuthController(watchSession: false);
    final library = LibraryController(auth);
    final locale = LocaleController();
    final source = PlayerController(auth, player: _Engine())
      ..queue = [_song(1), _song(2)]
      ..index = 1
      ..playing = true
      ..loading = true
      ..buffering = true
      ..duration = const Duration(seconds: 200)
      ..defaultQuality = Quality.lossless
      ..quality = Quality.high
      ..actualQuality = Quality.standard
      ..mode = PlayMode.shuffle
      ..volume = 40
      ..fade = const Duration(seconds: 3)
      ..sleepAt = DateTime.fromMillisecondsSinceEpoch(1700000000000)
      ..sleepAfterSong = true
      ..floatOutput = true
      ..normalizeVolume = true
      ..eqEnabled = true
      ..eqBands = [for (var i = 0; i < 10; i++) i - 4.5]
      ..error = const StreamFailed('boom');
    late _Connection connection;
    final remote = PlayerController.android(
      auth,
      library,
      locale,
      connection = _Connection(),
    );
    connection.update(encodePlayerState(source, includeQueue: true));
    expect(remote.queue.map((s) => s.mid), ['m1', 'm2']);
    expect(remote.index, 1);
    expect(remote.playing, true);
    expect(remote.loading, true);
    expect(remote.buffering, true);
    expect(remote.duration, source.duration);
    expect(remote.defaultQuality, Quality.lossless);
    expect(remote.quality, Quality.high);
    expect(remote.actualQuality, Quality.standard);
    expect(remote.mode, PlayMode.shuffle);
    expect(remote.volume, 40);
    expect(remote.fade, source.fade);
    expect(remote.sleepAt, source.sleepAt);
    expect(remote.sleepAfterSong, true);
    expect(remote.floatOutput, true);
    expect(remote.normalizeVolume, true);
    expect(remote.eqEnabled, true);
    expect(remote.eqBands, source.eqBands);
    expect((remote.error as StreamFailed).message, 'boom');
    remote.dispose();
    source.dispose();
    library.dispose();
    locale.dispose();
    auth.dispose();
  });

  testWidgets('failed songs are skipped once and manual selection retries', (
    tester,
  ) async {
    final auth = AuthController(watchSession: false);
    final engine = _Engine();
    final player = PlayerController(
      auth,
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

  testWidgets('background playback omits display metadata', (tester) async {
    final auth = AuthController(watchSession: false);
    final engine = _Engine();
    final player = PlayerController(
      auth,
      player: engine,
      loadDisplayMetadata: false,
    );
    await player.playList([_song(1)], 0);
    expect(engine.opened, hasLength(1));
    expect(api.requests, isEmpty);
    expect(api.lyrics, isEmpty);
    expect(api.qualities, isEmpty);
    player.dispose();
    auth.dispose();
  });
}
