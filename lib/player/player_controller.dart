import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show Int64List;
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import '../auth/auth_controller.dart';
import '../data/data_ext.dart';
import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';
import 'audio_effects.dart';
import 'audio_source.dart';
import 'liked_recommend.dart';
import 'player_error.dart';
import 'player_session_store.dart';
import 'smart_shuffle.dart';
import 'startup_cover.dart';
import 'volume_fade.dart';

enum PlayMode { sequence, repeatOne, shuffle }

class RadioSource {
  const RadioSource.guess() : kind = 'guess', seed = const [], id = null;
  const RadioSource.radar(this.seed) : kind = 'radar', id = null;
  const RadioSource.station(this.id) : kind = 'station', seed = const [];
  const RadioSource._(this.kind, this.seed, this.id);

  final String kind;
  final List<int> seed;
  final int? id;

  /// [page] 是已经取过的页数，重启后恢复刷歌模式时接着往后取。
  Future<List<Song>> Function() _fetcher([int page = 0]) {
    return switch (kind) {
      'guess' => api.getGuessYouLike,
      'radar' => () => api.getRadarSongs(
        seed: Int64List.fromList(seed),
        page: ++page,
      ),
      _ => () => api.getRadioSongs(id: id!),
    };
  }
}

/// “下一首播放”的结果：插进了队列、队列是空的所以直接开放、或者就是正在放的这首。
enum PlayNextResult { queued, started, current }

/// 把 [song] 插到第 [index] 首后面，已经在队列里的先挪出来。返回新队列和当前歌曲的新下标。
(List<Song>, int) insertNext(List<Song> queue, int index, Song song) {
  final q = List.of(queue);
  var i = index;
  final old = q.indexWhere((s) => s.mid == song.mid);
  if (old >= 0) {
    q.removeAt(old);
    if (old < i) i--;
  }
  q.insert(i + 1, song);
  return (q, i);
}

/// 从队列里删掉第 [i] 首，返回新队列和当前歌曲的新下标。
/// 删的就是当前这首时，新下标指向原来的下一首（删的是最后一首就回到开头），队列删空了是 -1。
(List<Song>, int) removeFromQueue(List<Song> queue, int index, int i) {
  final q = List.of(queue)..removeAt(i);
  if (q.isEmpty) return (q, -1);
  if (i < index) return (q, index - 1);
  if (i == index) return (q, i % q.length);
  return (q, index);
}

/// 把第 [from] 首挪到第 [to] 个位置（挪完后的下标），返回新队列和当前歌曲的新下标。
(List<Song>, int) moveInQueue(List<Song> queue, int index, int from, int to) {
  final q = List.of(queue);
  q.insert(to, q.removeAt(from));
  if (from == index) return (q, to);
  if (from < index && to >= index) return (q, index - 1);
  if (from > index && to <= index) return (q, index + 1);
  return (q, index);
}

/// 刚打开、还没加载成功的音源。这时出错就降一档重试。
class _Attempt {
  _Attempt(
    this.song,
    this.source,
    this.start,
    this.play,
    this.token,
    this.urlToken,
  );

  final Song song;
  final AudioSource source;
  final Duration? start;
  final bool play;
  final int token;
  final int urlToken;
}

/// 正在放的这首，换歌或放完时记进播放记录。
class _PlayLog {
  _PlayLog(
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

/// 播放队列、播放状态和展示元数据，持有 media_kit 的 [Player]。
class PlayerController extends ChangeNotifier {
  /// [isLiked] 给智能随机加分用。
  PlayerController(
    this._auth, {
    this.loadDisplayMetadata = true,
    Player? player,
    this._isLiked,
  }) : _player =
           player ??
           Player(configuration: const PlayerConfiguration(title: 'Kanade')) {
    _auth.addListener(_onAuthChanged);
    _restoreSession();
    _subs.addAll([
      _player.stream.playing.listen((v) {
        // 一首放完时 mpv 会先报「暂停」，紧接着就自动切下一首。不能把它当成暂停告诉系统，
        // 否则 Android 会撤掉后台播放服务和唤醒锁，切歌时在后台重新起不来，
        // 结果是被杀后台，或者进度在走却没声音。
        if (!v && _atEnd()) return;
        // 换音源时 media_kit 会先 stop 报一次「暂停」再接着播，封面会因此缩一下又弹回
        if (!v && _opening) return;
        playing = v;
        _reportPlay();
        notifyListeners();
      }),
      _player.stream.buffering.listen((v) {
        buffering = v;
        notifyListeners();
      }),
      _player.stream.position.listen((v) {
        // 手动切歌淡出的那一小段，进度条已经换成了新歌，旧歌的进度不再显示
        if (_volumeFade.holding) return;
        if (_playLog?.token == _token) _playLog!.advance(v);
        position.value = v;
        _countAt(v);
        _volumeFade.onPosition(v);
      }),
      _player.stream.duration.listen((v) {
        duration = v;
        // 拿到时长说明音源已经加载成功
        if (v > Duration.zero) _attempt = null;
        _reportPlay();
        notifyListeners();
      }),
      _player.stream.completed.listen((done) {
        // 淡出时旧歌刚好放完不算：已经在切去别的歌了
        if (done && !_volumeFade.holding) _onCompleted();
      }),
      _player.stream.error.listen((e) {
        // 个别音频帧解不出来（多见于文件开头结尾），mpv 会跳过继续放，不算出错
        if (e.startsWith('Error decoding')) return;
        if (_attempt != null) {
          _downgrade(e);
          return;
        }
        error = StreamFailed(e);
        notifyListeners();
      }),
    ]);
    if (volume != 100) unawaited(_player.setVolume(volume));
    if (floatOutput) _effects.queueFloat();
    if (eqEnabled) _effects.queueEq();
    if (Platform.isWindows) {
      // 退出时窗口直接关掉，走不到 dispose
      _exitListener = AppLifecycleListener(
        onExitRequested: () async {
          await _finishPlay(interrupted: true);
          return AppExitResponse.exit;
        },
      );
    }
  }

  final AuthController _auth;
  final bool loadDisplayMetadata;
  final _sessionStore = PlayerSessionStore();
  static const _defaultQualityKey = 'default_quality';
  static const _modeKey = 'play_mode';
  static const _smartShuffleKey = 'smart_shuffle';
  static const _recommendKey = 'liked_recommend';
  static const _volumeKey = 'volume';
  static const _fadeKey = 'song_fade_seconds';
  static const _sleepAfterSongKey = 'sleep_after_song';
  static const _floatOutputKey = 'audio_float_output';
  static const _normalizeVolumeKey = 'volume_normalize';
  static const _eqEnabledKey = 'eq_enabled';
  static const _eqBandsKey = 'eq_bands';

  /// 均衡器每段的中心频率（Hz），一段一个倍频程。
  static const eqFrequencies = [
    31,
    62,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000,
  ];
  static const eqMaxDb = 12.0;

  List<Song> queue = [];
  int index = -1;
  Song? get current => index >= 0 && index < queue.length ? queue[index] : null;

  /// 播放过渡时长；暂停和继续时的渐变最多 1 秒。
  Duration fade = Duration(
    seconds: int.tryParse(api.getPref(key: _fadeKey) ?? '') ?? 0,
  );

  /// 默认音质用于启动和后续切歌，当前音源的档位见 actualQuality。
  Quality defaultQuality =
      Quality.values.asNameMap()[api.getPref(key: _defaultQualityKey)] ??
      Quality.high;

  /// 用户选中的音质，切歌后继续沿用；不可用时实际播放会降级。
  late Quality quality = defaultQuality;
  PlayMode mode =
      PlayMode.values.asNameMap()[api.getPref(key: _modeKey)] ??
      PlayMode.sequence;

  /// 随机模式按播放记录一轮一轮排顺序，见 [shuffleRound]；关着时每次从整个队列随便抽一首。
  bool smartShuffle = api.getPref(key: _smartShuffleKey) == 'true';

  /// 放“我喜欢”时，每放 1–3 首插一两首推荐。
  bool recommendInLiked = api.getPref(key: _recommendKey) == 'true';

  /// 队列是从“我喜欢”放的。
  bool likedQueue = false;

  /// 队列里插进来的推荐歌（mid）。它们不记进播放记录，轮过去就从队列里拿掉。
  Set<String> recommended = const {};
  bool playing = false;
  bool buffering = false;
  bool loading = false;
  Duration duration = Duration.zero;

  /// 高频进度更新独立通知，避免整个播放状态随每一帧刷新。
  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);

  /// 实际播放的音质，可能低于请求的档位。
  Quality? actualQuality;
  List<QualityOption> qualityOptions = [];
  bool qualitiesLoading = false;
  Object? qualitiesError;
  Lyric? lyric;

  /// 当前歌曲的高潮片段，用于进度条标记。
  ChorusRange? chorus;
  PlayerError? error;

  /// 音量 0–100，重启后恢复上次的值。
  double volume = (double.tryParse(api.getPref(key: _volumeKey) ?? '') ?? 100)
      .clamp(0, 100);

  /// 定时关闭时间；仅存于内存，等待当前歌曲结束时可以早于现在。
  DateTime? sleepAt;

  /// 定时到了先把当前这首放完再停。
  bool sleepAfterSong = api.getPref(key: _sleepAfterSongKey) == 'true';

  /// 以 32 位浮点格式交给系统音频输出。Windows 共享模式本来就是浮点，只在 Android 上有用。
  bool floatOutput =
      Platform.isAndroid && api.getPref(key: _floatOutputKey) == 'true';

  /// 按 QQ 音乐给的响度修正值把每首歌调到差不多响，见 [Song.gainDb]。
  bool normalizeVolume = api.getPref(key: _normalizeVolumeKey) == 'true';

  bool eqEnabled = api.getPref(key: _eqEnabledKey) == 'true';

  /// 每段的增益（dB），和 [eqFrequencies] 一一对应。
  List<double> eqBands = _readEqBands();

  static List<double> _readEqBands() {
    final saved = api.getPref(key: _eqBandsKey)?.split(',');
    final bands = saved?.map(double.tryParse).toList();
    if (bands == null ||
        bands.length != eqFrequencies.length ||
        bands.contains(null)) {
      return List.filled(eqFrequencies.length, 0);
    }
    return [for (final b in bands) b!.clamp(-eqMaxDb, eqMaxDb)];
  }

  int _metadataToken = 0;
  int _qualitiesToken = 0;

  Future<void> toggle() => playing ? pause() : play();
  void cycleMode() =>
      setMode(PlayMode.values[(mode.index + 1) % PlayMode.values.length]);

  /// 恢复和切歌共用；清空队列时也要使旧请求失效。
  void _refreshDisplayMetadata() {
    final token = ++_metadataToken;
    ++_qualitiesToken;
    lyric = null;
    chorus = null;
    qualityOptions = [];
    qualitiesError = null;
    qualitiesLoading = false;
    if (!loadDisplayMetadata) return;
    unawaited(refreshQualities());
    final song = current;
    if (song == null) return;
    unawaited(StartupCover.save(song.coverUrl));
    unawaited(_loadLyric(song, token));
    if (!isLocalSong(song)) unawaited(_loadChorus(song, token));
  }

  Future<void> _loadLyric(Song song, int token) async {
    try {
      final l = await api.getLyric(mid: song.mid, id: song.id);
      if (token != _metadataToken) return;
      lyric = l;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _loadChorus(Song song, int token) async {
    try {
      final c = await api.getSongChorus(id: song.id);
      if (token != _metadataToken) return;
      chorus = c;
      notifyListeners();
    } catch (_) {}
  }

  void _onAuthChanged() {
    if (loadDisplayMetadata) unawaited(refreshQualities());
  }

  Future<void> refreshQualities() async {
    final song = current;
    final token = ++_qualitiesToken;
    final online = song != null && !isLocalSong(song);
    qualityOptions = [];
    qualitiesError = null;
    qualitiesLoading = online;
    notifyListeners();
    if (!online) return;
    try {
      final options = await api.getSongQualities(mid: song.mid);
      if (token != _qualitiesToken) return;
      qualityOptions = options;
    } catch (e) {
      if (token != _qualitiesToken) return;
      qualitiesError = e;
    }
    if (token != _qualitiesToken) return;
    qualitiesLoading = false;
    notifyListeners();
  }

  /// 记下队列、当前歌曲和播放模式，下次启动时播放栏还显示这首。
  void _saveSession() {
    if (current == null) return;
    _sessionStore.write(
      queue,
      index,
      mode.name,
      radio: _radioSession,
      round: _roundSession,
      liked: likedQueue,
      recommended: recommended,
    );
  }

  /// 恢复上次的队列，只显示不播放。
  void _restoreSession() {
    final session = _sessionStore.read();
    if (session == null) return;
    queue = session.queue;
    index = session.index;
    _restored = true;
    if (session.radio case {
      'kind': final String kind,
      'seed': final List<dynamic> seed,
      'id': final int? id,
      'pages': final int pages,
    }) {
      _radioSource = RadioSource._(kind, seed.cast<int>(), id);
      _radioPages = pages;
      _radio = _radioSource!._fetcher(pages);
    }
    likedQueue = session.liked;
    recommended = {
      for (final s in queue)
        if (session.recommended.contains(s.mid)) s.mid,
    };
    // 旧版本只把模式存在会话里
    if (api.getPref(key: _modeKey) == null) {
      mode = PlayMode.values.asNameMap()[session.mode] ?? mode;
    }
    if (mode == PlayMode.shuffle && smartShuffle) _round.addAll(session.round);
    // 重启前插好、紧跟在当前这首后面的推荐歌按插队的放；隔开的是退回上一首留下的，不算
    _pinnedNext = pinnedRecommendations(queue, index, recommended);
    duration = Duration(seconds: queue[index].durationSecs);
    _refreshDisplayMetadata();
  }

  /// 当前应高亮的歌词行。
  int lyricIndexAt(Duration pos) {
    final lines = lyric?.lines ?? const [];
    final ms = pos.inMilliseconds;
    var lo = 0, hi = lines.length - 1, ans = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].timeMs <= ms) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return ans;
  }

  final Player _player;
  final bool Function(Song)? _isLiked;
  AppLifecycleListener? _exitListener;
  late final Future<void> _androidDiskCache = _configureAndroidDiskCache();
  final List<StreamSubscription> _subs = [];
  final _random = Random();
  late final _effects = MpvAudioEffects(
    _player,
    float: () => floatOutput,
    eqEnabled: () => eqEnabled,
    eqBands: () => eqBands,
    eqFrequencies: eqFrequencies,
    onFloatFailed: (applied) {
      floatOutput = applied;
      api.setPref(key: _floatOutputKey, value: '$applied');
      notifyListeners();
    },
    onEqFailed: (applied) {
      if (eqEnabled == applied) return;
      eqEnabled = applied;
      api.setPref(key: _eqEnabledKey, value: '$applied');
      notifyListeners();
    },
  );

  late final _volumeFade = VolumeFade(
    _player,
    fade: () => fade,
    volume: () => volume,
  );

  /// 淡出后新歌没换成（取不到音源、跳过也都失败）：旧歌还在放，音量和进度重新跟着它走，
  /// 不然它静音放下去、放完也不切歌。
  void _releaseHold() {
    // 淡出期间旧歌放完的事件被忽略了
    if (_volumeFade.release() && _player.state.completed) _onCompleted();
  }

  /// 设置里改播放过渡时长，从当前进度起生效。
  void setFade(Duration d) {
    fade = d;
    api.setPref(key: _fadeKey, value: '${d.inSeconds}');
    _volumeFade.follow();
    notifyListeners();
  }

  /// 上次的队列是启动时恢复出来的，还没取过音源：按播放键时才真正打开。
  bool _restored = false;

  /// 正在把新音源交给播放器并接着播放，期间忽略它报的暂停。
  bool _opening = false;

  /// 每次切歌递增，用来丢弃过期的异步结果。
  int _token = 0;

  /// 每次重新取播放链接（切歌、切音质或降级重试）递增。
  int _urlToken = 0;

  _Attempt? _attempt;

  /// 当前这首歌之前已经连续跳过了几首播不了的歌。
  int _skipped = 0;

  /// 已经上报过最近播放的那次切歌（`_token`），切音质、拖进度不再重复上报。
  int _reportedToken = -1;

  /// 歌曲加载成功并真正开始播放后，记一次云端最近播放。只在登录时，失败不影响播放。
  void _reportPlay() {
    final song = current;
    if (song == null ||
        !playing ||
        _attempt != null ||
        _player.state.duration <= Duration.zero) {
      return;
    }
    if (_playLog?.token == _token) _playLog!.started = true;
    if (_reportedToken == _token || !_auth.loggedIn || isLocalSong(song)) {
      return;
    }
    _reportedToken = _token;
    api.reportPlay(songId: song.id).ignore();
  }

  /// 当前这首已经放到结尾（马上会自动切歌）。
  bool _atEnd() {
    final s = _player.state;
    return s.completed ||
        (s.duration > Duration.zero &&
            s.position >= s.duration - const Duration(seconds: 1));
  }

  /// 切歌失败停下来时，按播放器的真实状态更新（放完时报的暂停之前被忽略了）。
  void _syncPlaying() => playing = _player.state.playing;

  /// 电台模式（猜你喜欢、刷歌）下用来取下一批歌；普通播放列表为 null。
  Future<List<Song>> Function()? _radio;
  RadioSource? _radioSource;

  /// 电台已经取过几批，刷歌模式按页取，重启后从下一页接着取。
  int _radioPages = 0;
  bool _radioLoading = false;

  /// 正在放的电台，存进会话；普通播放列表为 null。
  Map<String, Object?>? get _radioSession => _radio == null
      ? null
      : {
          'kind': _radioSource!.kind,
          'seed': _radioSource!.seed,
          'id': _radioSource!.id,
          'pages': _radioPages,
        };

  /// 智能随机这一轮还没放到的歌，存进会话，重启后接着放完这一轮。
  List<String>? get _roundSession => _round.isEmpty ? null : _round;

  /// [start] 为 null 时按播放模式选第一首（随机播放）。“播放全部”这类不是点了某首的，
  /// [picked] 传 false，智能随机不把它当成用户选的。[liked]：放的是“我喜欢”。
  Future<void> playList(
    List<Song> songs,
    int? start, {
    bool picked = true,
    bool liked = false,
  }) async {
    final token = _token;
    final request = ++_listRequest;
    var first = start ?? 0;
    List<String>? round;
    if (start == null && mode == PlayMode.shuffle && songs.length > 1) {
      if (smartShuffle) {
        _listPending = true;
        round = await _newRound(songs);
        // 排的时候又来了一次播放列表，听后来的那次
        if (request != _listRequest) return;
        _listPending = false;
        // 排的时候又点了别的歌
        if (token != _token) return;
        first = songs.indexWhere((s) => s.mid == round!.first);
      } else {
        first = _random.nextInt(songs.length);
      }
    }
    _listPending = false;
    // 换了一个列表，不是嫌这首不好听
    _finishPlay(interrupted: true);
    _radio = null;
    _history.clear();
    _recentPlayed.clear();
    _skips.clear();
    _resetRound();
    _playingMid = null;
    likedQueue = liked;
    recommended = const {};
    _untilRecommend = 0;
    // 不然 current 会是新列表里同一位置的歌，被当成刚放过的
    index = -1;
    queue = List.of(songs);
    if (queue.isEmpty) {
      _refreshDisplayMetadata();
      notifyListeners();
      return;
    }
    if (round != null) _round.addAll(round);
    await _playAt(first, picked: start != null && picked);
  }

  /// 开始电台播放。`first` 是已经预取到的第一批（比如首页卡片封面用的那批），
  /// 没有就现取；第一批取不到时抛出异常，由调用方提示。
  Future<void> playRadio(RadioSource source, {List<Song>? first}) async {
    final fetch = source._fetcher();
    first ??= await fetch();
    if (first.isEmpty) throw StateError('radio returned no songs');
    _finishPlay(interrupted: true);
    _skips.clear();
    _radio = fetch;
    _radioSource = source;
    _radioPages = 1;
    likedQueue = false;
    recommended = const {};
    queue = List.of(first);
    await _playAt(0);
  }

  /// 往电台队列末尾补一批，跳过已经在队列里的歌。返回是否补到了新歌。
  Future<bool> _extendRadio() async {
    final fetch = _radio;
    if (fetch == null || _radioLoading) return false;
    _radioLoading = true;
    try {
      final known = {for (final s in queue) s.mid};
      final batch = await fetch();
      if (_radio != fetch) return false;
      _radioPages++;
      final more = batch.where((s) => known.add(s.mid)).toList();
      if (more.isEmpty) return false;
      queue = [...queue, ...more];
      _saveSession();
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    } finally {
      _radioLoading = false;
    }
  }

  /// “下一首播放”插在当前歌后面、还没放到的有几首；[next] 先按顺序放完它们，随机模式也是。
  int _pinnedNext = 0;

  /// 放过的歌（mid），随机模式下 [previous] 沿着它往回退。
  final _history = <String>[];
  String? _playingMid;

  /// 每次 [playList] 递增；智能随机排第一轮时又来一次，前一次就作废。
  int _listRequest = 0;

  /// 有一次 [playList] 正在排第一轮，这时放完的歌不自动切下一首，等它接手。
  bool _listPending = false;

  /// 智能随机这一轮还没放到的歌（mid），按顺序取；取空了再排一轮。
  final _round = <String>[];

  /// 正在排的下一轮。排的时候又切歌就等同一个；排好前被 [_resetRound] 作废的不用。
  Future<List<String>>? _roundBuild;

  void _resetRound() {
    _round.clear();
    _roundBuild = null;
  }

  /// 智能随机的下一首：按这一轮的顺序取，跳过已经不在队列里的。
  /// 队列空了，或排的时候已经切了别的歌，返回 -1；排的时候换了模式或关了智能随机，返回 null。
  Future<int?> _nextInRound() async {
    final token = _token;
    var built = false;
    while (true) {
      while (_round.isNotEmpty) {
        final mid = _round.removeAt(0);
        final i = queue.indexWhere((s) => s.mid == mid);
        if (i >= 0 && i != index) return i;
      }
      if (queue.isEmpty) return -1;
      if (built) return (index + 1) % queue.length;
      final playing = current?.mid;
      final build = _roundBuild ??= _newRound([
        for (final s in queue)
          if (s.mid != playing && !recommended.contains(s.mid)) s,
      ]);
      final order = await build;
      // 同时切歌的另一次已经放进去了，或者排的时候被作废了
      if (_roundBuild == build) {
        _roundBuild = null;
        final playing = current?.mid;
        _round.addAll(order.where((m) => m != playing));
        built = true;
      }
      // 排的时候用户点了别的歌，这次的下一首不再算数
      if (token != _token) return -1;
      if (mode != PlayMode.shuffle || !smartShuffle) return null;
    }
  }

  /// 按播放记录和最近下载打分；记录取不到就当没有。
  Future<ShuffleScores> _scores() async {
    final now = DateTime.now();
    int daysAgo(int days) =>
        now.subtract(Duration(days: days)).millisecondsSinceEpoch ~/ 1000;
    var log = <PlayRecord>[];
    var downloads = <String>{};
    try {
      log = await api.getPlayLog(since: daysAgo(smartShuffleLookbackDays));
      downloads = (await api.getDownloadsSince(
        since: daysAgo(smartShuffleNewDownloadDays),
      )).toSet();
    } catch (e) {
      debugPrint('play log unavailable: $e');
    }
    return ShuffleScores(
      log,
      now: now,
      isLiked: _isLiked,
      newDownloads: downloads,
    );
  }

  /// 刚放过的 [n] 首，从早到晚，不含正在放的。
  List<Song> _lastPlayed(int n) {
    final byMid = {for (final s in queue) s.mid: s};
    return [
      for (final mid in _history.reversed.take(n).toList().reversed)
        ?byMid[mid],
    ];
  }

  /// 把 [songs] 按播放记录排成新的一轮。
  Future<List<String>> _newRound(List<Song> songs) async {
    final scores = await _scores();
    final last = _history.reversed.take(5).toList().reversed;
    final order = shuffleRound(
      songs,
      scores,
      avoidFirst: last.toSet(),
      recent: _recentWith(_lastPlayed(5)),
      random: _random,
    );
    return [for (final s in order) s.mid];
  }

  /// 还要听几首喜欢的歌才插下一批推荐；0 是还没定，数下一首时随机定 1–3。
  int _untilRecommend = 0;

  /// 这次切歌放到 90% 时要数进 [_untilRecommend]（`_token`）。退回上一首、插队的歌和重启后接着放的不数。
  int _countToken = -1;

  /// 放到 90% 才算听过这首；没到就切掉的不数，也不拿来挑推荐。
  void _countAt(Duration v) {
    final d = _player.state.duration;
    // 取新歌链接时旧歌还在放，它的进度不算
    if (_countToken != _token || loading || d <= Duration.zero || v < d * 0.9) {
      return;
    }
    _countToken = -1;
    final song = current;
    if (song != null) _countRecommend(song, _token);
  }

  /// 刚放过的 2 首，从早到晚。推荐歌放完就不在队列里了，避开同歌手要靠这里。
  final _recentPlayed = <Song>[];

  void _addRecentPlayed(Song song) {
    _recentPlayed.add(song);
    if (_recentPlayed.length > 2) _recentPlayed.removeAt(0);
  }

  /// [earlier] 加上 [_recentPlayed] 和正在放的，从早到晚，给隔开同歌手用。
  List<Song> _recentWith(List<Song> earlier) {
    final last = {for (final s in _recentPlayed) s.mid};
    return [
      for (final s in earlier)
        if (!last.contains(s.mid)) s,
      ..._recentPlayed,
      ?current,
    ];
  }

  /// 这次打开应用后推过的，不再推。
  final _pushed = <String>{};

  bool get _recommending =>
      recommendInLiked &&
      likedQueue &&
      _radio == null &&
      mode != PlayMode.repeatOne &&
      _auth.loggedIn;

  bool _liked(Song s) => _isLiked?.call(s) ?? false;

  /// 一首喜欢的歌听到 90% 时数一下，到数了就按它挑推荐插到它后面。
  void _countRecommend(Song song, int token) {
    if (!_recommending ||
        recommended.contains(song.mid) ||
        !(_isLiked?.call(song) ?? true)) {
      return;
    }
    // 后面还排着上一批没放的（重启前或重放这首前插好的），这首不数
    if (queue
        .skip(index + 1)
        .take(_pinnedNext)
        .any((s) => recommended.contains(s.mid))) {
      return;
    }
    if (_untilRecommend <= 0) _untilRecommend = 1 + _random.nextInt(3);
    if (--_untilRecommend > 0) return;
    unawaited(_insertRecommendations(song, token));
  }

  Future<void> _insertRecommendations(Song seed, int token) async {
    final count = 1 + _random.nextInt(2);
    final picks = mode == PlayMode.shuffle && smartShuffle
        ? await _scoredRecommendations(seed, count)
        : await _similarRecommendations(seed, count);
    // 挑的时候切了歌、关了开关，或者队列里已经有了
    if (token != _token || !_recommending) return;
    final known = {for (final s in queue) s.mid};
    final add = [
      for (final s in picks)
        if (known.add(s.mid)) s,
    ];
    if (add.isEmpty) return;
    // 排在用户点的“下一首播放”后面
    final at = index + 1 + _pinnedNext;
    queue = [...queue.take(at), ...add, ...queue.skip(at)];
    _pinnedNext += add.length;
    recommended = {...recommended, for (final s in add) s.mid};
    _pushed.addAll(add.map((s) => s.mid));
    _saveSession();
    notifyListeners();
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

  /// 前 3 首（[_recentPlayed] 和正在放的）的歌手不推。
  bool Function(Song) _recommendable() => recommendable(
    queue: queue,
    pushed: _pushed,
    recent: [..._recentPlayed, ?current],
    isLiked: _liked,
  );

  Future<List<Song>> _similarRecommendations(Song seed, int count) async {
    final ok = _recommendable();
    final picks = similarPicks(await _similarTo(seed), ok, count, _random);
    if (picks.length < count) {
      takeDistinctSingers(picks, (await _guessYouLike()).where(ok), count);
    }
    return picks;
  }

  Future<List<Song>> _scoredRecommendations(Song seed, int count) async {
    final (similar, guess, scores) = await (
      _similarTo(seed),
      _guessYouLike(),
      _scores(),
    ).wait;
    return scoredPicks(
      similar: similar,
      guess: guess,
      scores: scores,
      ok: _recommendable(),
      recent: _recentWith(const []),
      count: count,
      random: _random,
    );
  }

  _PlayLog? _playLog;

  /// 把正在放的这首记进播放记录。没真正放起来的不记。
  /// [interrupted]：退出、清空队列、换列表时停的，没听多久也不当成切掉，直接不记。
  Future<void> _finishPlay({
    bool completed = false,
    bool interrupted = false,
  }) async {
    final log = _playLog;
    _playLog = null;
    // 推荐歌不算进智能随机的分数，放的时候收藏了的算
    if (log == null ||
        !log.started ||
        (recommended.contains(log.song.mid) &&
            !(_isLiked?.call(log.song) ?? false))) {
      return;
    }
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

  /// 刚才连着切掉的几首，从早到晚。按上一首退回去时，那次切歌不算。
  /// 暂停过就不算“马上退回去”了，[pause] 时清掉。
  final _skips = <({String mid, int at, Future<void> saved})>[];

  /// 按上一首回到 [mid]：它要是刚被切掉的，删掉那条记录。
  void _forgetSkip(String mid) {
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

  /// 把歌插到当前这首后面。连着点几首时，后点的先放。
  PlayNextResult playNext(Song song) {
    if (current == null) {
      unawaited(playList([song], 0));
      return PlayNextResult.started;
    }
    if (current!.mid == song.mid) return PlayNextResult.current;
    final (q, i) = insertNext(queue, index, song);
    queue = q;
    index = i;
    _pinnedNext = min(_pinnedNext + 1, queue.length - 1 - index);
    // 也放进这一轮：手动点了别的歌、插队不算数了，它还能轮到
    if (_round.isNotEmpty && !_round.contains(song.mid)) {
      _round.insert(_random.nextInt(_round.length + 1), song.mid);
    }
    _saveSession();
    notifyListeners();
    return PlayNextResult.queued;
  }

  /// 界面上点的歌，算用户自己选的。
  Future<void> playAt(int i) => _playAt(i, picked: true);

  /// 从队列里删掉第 [i] 首；删的是正在放的就接着放下一首，删空了就停下。
  Future<void> removeAt(int i) async {
    if (i < 0 || i >= queue.length) return;
    final removingCurrent = i == index;
    if (i > index && i <= index + _pinnedNext) _pinnedNext--;
    final removed = queue[i];
    // 删完 current 就是下一首了，这里先记上
    if (removingCurrent) _addRecentPlayed(removed);
    // 正在放的留到切走时由 _playAt 拿掉，不然这次播放会被记进播放记录
    if (!removingCurrent && recommended.contains(removed.mid)) {
      recommended = {...recommended}..remove(removed.mid);
    }
    final (q, n) = removeFromQueue(queue, index, i);
    queue = q;
    if (q.isEmpty) {
      _finishPlay(interrupted: true);
      ++_token;
      ++_urlToken;
      _attempt = null;
      _radio = null;
      _pinnedNext = 0;
      _restored = false;
      likedQueue = false;
      recommended = const {};
      index = -1;
      playing = false;
      loading = false;
      error = null;
      actualQuality = null;
      duration = Duration.zero;
      position.value = Duration.zero;
      _sessionStore.clear();
      _refreshDisplayMetadata();
      notifyListeners();
      await _player.stop();
      return;
    }
    if (removingCurrent) {
      // 原来的下一首已经挪到这个位置；插过“下一首播放”的话它就是第一首插的
      await _playAt(n, pinnedNext: max(0, _pinnedNext - 1));
      return;
    }
    index = n;
    _saveSession();
    notifyListeners();
  }

  /// 把第 [from] 首挪到第 [to] 个位置（挪完后的下标）。
  void moveQueue(int from, int to) {
    if (from == to ||
        from < 0 ||
        from >= queue.length ||
        to < 0 ||
        to >= queue.length) {
      return;
    }
    final p = _pinnedNext;
    final movingCurrent = from == index;
    final wasPinned = from > index && from <= index + p;
    final (q, n) = moveInQueue(queue, index, from, to);
    final pinned = !movingCurrent && to > n && to <= n + p;
    queue = q;
    index = n;
    if (wasPinned && !pinned) _pinnedNext--;
    if (!wasPinned && pinned) _pinnedNext++;
    _pinnedNext = min(_pinnedNext, queue.length - 1 - index);
    // 拖出插队的位置就当普通的歌，不然轮不到它就被当成跳过的拿掉了
    final mid = q[to].mid;
    if (!pinned && !movingCurrent && recommended.contains(mid)) {
      recommended = {...recommended}..remove(mid);
    }
    _saveSession();
    notifyListeners();
  }

  Future<void> _playAt(
    int i, {
    int skipped = 0,
    int pinnedNext = 0,
    Duration? start,
    bool record = true,
    bool picked = false,
    bool count = true,
    bool keepRecommended = false,
  }) async {
    if (i < 0 || i >= queue.length) return;
    _finishPlay();
    final leaving = current;
    if (leaving != null && leaving.mid != queue[i].mid) {
      _addRecentPlayed(leaving);
    }
    final dropped = dropRecommendations(
      queue: queue,
      index: index,
      recommended: recommended,
      target: i,
      pinnedNext: pinnedNext,
      keep: keepRecommended,
      isLiked: _liked,
    );
    if (!identical(dropped.queue, queue)) queue = dropped.queue;
    recommended = dropped.recommended;
    i = dropped.target;
    pinnedNext = dropped.pinnedNext;
    final mid = queue[i].mid;
    _round.remove(mid);
    // 放失败被跳过的歌不记
    if (record &&
        skipped == 0 &&
        error == null &&
        _playingMid != null &&
        _playingMid != mid) {
      _history.add(_playingMid!);
      if (_history.length > 500) _history.removeAt(0);
    }
    _playingMid = mid;
    // 手动点了别的歌，之前插的“下一首”就不再算数
    _pinnedNext = pinnedNext;
    final token = ++_token;
    final urlToken = ++_urlToken;
    _playLog = _PlayLog(
      queue[i],
      token,
      picked: picked,
      shuffle: mode == PlayMode.shuffle && _radio == null,
    );
    _attempt = null;
    _skipped = skipped;
    _restored = false;
    index = i;
    _saveSession();
    loading = true;
    error = null;
    actualQuality = null;
    position.value = start ?? Duration.zero;
    duration = Duration(seconds: queue[i].durationSecs);
    _refreshDisplayMetadata();
    notifyListeners();

    final song = queue[i];
    _countToken = count ? token : -1;
    // 电台快放完时提前取下一批，切歌时不用等
    if (_radio != null && i >= queue.length - 2) unawaited(_extendRadio());
    try {
      // 自动跳过播不了的歌时，它本来就没声音，不用淡出
      await _open(
        song,
        quality,
        token: token,
        urlToken: urlToken,
        start: start,
        fadeOut: skipped == 0,
      );
    } catch (e) {
      if (token != _token || urlToken != _urlToken) return;
      error = PlaybackFailed(song, e);
      if (await _skipFailed()) return;
      _releaseHold();
      _syncPlaying();
    }
    // 降级重试已经接手时由它收尾
    if (token != _token || urlToken != _urlToken) return;
    loading = false;
    notifyListeners();
  }

  /// 自动跳过无法播放的歌，整个队列都失败时停下。返回是否跳了。
  Future<bool> _skipFailed() async {
    if (queue.length <= 1 || _skipped >= queue.length - 1) return false;
    loading = false;
    notifyListeners();
    var i = (index + 1) % queue.length;
    // 智能随机按这一轮往下跳，不然会顺着列表一首首放
    if (_radio == null &&
        _pinnedNext == 0 &&
        mode == PlayMode.shuffle &&
        smartShuffle) {
      i = await _nextInRound() ?? (index + 1) % queue.length;
    }
    // 跳到的是插队的歌时接着按插队的放
    await _playAt(
      i,
      skipped: _skipped + 1,
      pinnedNext: max(0, _pinnedNext - 1),
      count: _pinnedNext == 0,
    );
    return true;
  }

  Future<void> _configureAndroidDiskCache() async {
    final native = _player.platform;
    if (native is! NativePlayer) return;
    // OpenSL ES 默认一次交给系统 250ms 的音频，整块共用一个音量，
    // 淡入淡出听起来就是每 0.25 秒跳一级。缩到 50ms 让音量变化连贯。
    await native.setProperty('opensles-buffer-size-in-ms', '50');
    try {
      // Android 的默认目录可能不可写，mpv 会退回内存缓存。
      final directory = await getTemporaryDirectory();
      await native.setProperty('demuxer-cache-dir', directory.path);
    } catch (error) {
      debugPrint('mpv disk cache unavailable: $error');
    }
  }

  /// 边解边播的音源从上次位置恢复或往后拖时，要等本机解码追上，可能超过
  /// media_kit 默认的 5 秒网络超时；本机中转在解码失败或切歌时会断开，
  /// 所以这类音源不限时，其他音源保持 5 秒。
  Future<void> _setNetworkTimeout({required bool decoded}) async {
    final native = _player.platform;
    if (native is! NativePlayer) return;
    await native.setProperty('network-timeout', decoded ? '0' : '5');
  }

  /// 取音源并交给播放器。取不到任何音质的链接时抛出异常；
  /// 拿到了却播不了的情况由 [_downgrade] 处理。
  Future<void> _open(
    Song song,
    Quality q, {
    required int token,
    required int urlToken,
    Duration? start,
    bool play = true,
    bool fadeOut = false,
  }) async {
    bool stale() => token != _token || urlToken != _urlToken;
    final gain = _gainOf(song);
    final src = await AudioSource.resolve(song, q, stale: stale);
    if (src == null || stale()) return;
    if (Platform.isAndroid) {
      await _androidDiskCache;
      if (stale()) return;
    }
    final attempt = _Attempt(song, src, start, play, token, urlToken);
    final ready = src.waitUntilReady();
    if (ready != null) {
      try {
        await ready;
      } catch (e) {
        if (!stale()) {
          _attempt = attempt;
          _downgrade(e);
        }
        return;
      }
      if (stale()) return;
    }
    final db = await gain;
    if (stale()) return;
    actualQuality = src.quality;
    // 链接取到了再淡出，取链接的这段时间旧歌照常放
    if (fadeOut) {
      await _volumeFade.fadeOut(playing: playing);
      if (stale()) return;
    }
    await _effects.beforeOpen();
    if (stale()) return;
    _attempt = attempt;
    // 暂停淡到一半就换歌：不再接着淡，新歌从静音开始，等进度走起来再渐强
    _volumeFade.startSong(start ?? Duration.zero);
    try {
      await _setNetworkTimeout(decoded: ready != null);
      // 改了当场生效，留到最后，免得旧歌最后一下按新歌的增益放
      await _applyGain(db);
      // 等上面两步时又切了歌：再往下会停掉新歌已经建好的中转
      if (stale()) return;
      _opening = play;
      api.activateAudio(source: src.url);
      await _player.open(src.media(start: start), play: play);
    } catch (e) {
      _downgrade(e);
    } finally {
      _opening = false;
      // 过期了由接手的那次切歌放开旧歌的音量
      if (!stale()) _volumeFade.endHold();
    }
  }

  /// 音源加载失败：缓存文件坏了就删掉重新在线取，在线的就降一档，降到底算这首歌播不了。
  void _downgrade(Object cause) {
    final a = _attempt;
    _attempt = null;
    if (a == null || a.token != _token || a.urlToken != _urlToken) return;
    final next = a.source.fallback();
    unawaited(() async {
      try {
        if (next == null) throw cause;
        final urlToken = ++_urlToken;
        loading = true;
        notifyListeners();
        await _open(
          a.song,
          next,
          token: a.token,
          urlToken: urlToken,
          start: a.start,
          play: a.play,
        );
        if (a.token != _token || urlToken != _urlToken) return;
      } catch (e) {
        if (a.token != _token) return;
        error = PlaybackFailed(a.song, e);
        if (await _skipFailed()) return;
        _releaseHold();
        _syncPlaying();
      }
      loading = false;
      notifyListeners();
    }());
  }

  void _onCompleted() {
    if (queue.isEmpty) return;
    final last = _playLog;
    _finishPlay(completed: true);
    if (_sleepPending) {
      // 定时已到，等的就是这首放完：停在这首开头
      _clearSleep();
      unawaited(_player.seek(Duration.zero));
      unawaited(pause());
      return;
    }
    if (_listPending) return;
    if (mode == PlayMode.repeatOne) {
      _player.seek(Duration.zero);
      _player.play();
      // 单曲循环每放完一遍记一次
      if (last != null) {
        _playLog = _PlayLog(
          last.song,
          _token,
          picked: last.picked,
          shuffle: false,
        )..started = true;
      }
    } else {
      next();
    }
  }

  Future<void> next() async {
    if (queue.isEmpty) return;
    // 电台按顺序往下播，到头时现取一批，取不到才回到开头
    if (_radio != null) {
      if (index + 1 >= queue.length) await _extendRadio();
      await _playAt((index + 1) % queue.length);
      return;
    }
    if (_pinnedNext > 0 && index + 1 < queue.length) {
      await _playAt(
        index + 1,
        pinnedNext: _pinnedNext - 1,
        picked: true,
        count: false,
      );
    } else if (mode == PlayMode.shuffle && queue.length > 1 && smartShuffle) {
      final i = await _nextInRound();
      // 排的时候换了模式或关了智能随机，按现在的设置重新选
      if (i == null) return next();
      await _playAt(i);
    } else if (mode == PlayMode.shuffle && queue.length > 1) {
      var n = index;
      while (n == index) {
        n = _random.nextInt(queue.length);
      }
      await _playAt(n);
    } else {
      await _playAt((index + 1) % queue.length);
    }
  }

  Future<void> previous() async {
    if (queue.isEmpty) return;
    if (position.value > const Duration(seconds: 5)) {
      await _player.seek(Duration.zero);
      return;
    }
    var i = (index - 1 + queue.length) % queue.length;
    var record = true;
    if (mode == PlayMode.shuffle && _radio == null) {
      while (_history.isNotEmpty) {
        final mid = _history.removeLast();
        final j = queue.indexWhere((s) => s.mid == mid);
        if (j >= 0 && j != index) {
          i = j;
          record = false;
          break;
        }
      }
    }
    // 退回去不是嫌这首不好听；退回的那首要是刚被切掉的，也不算
    _finishPlay(interrupted: true);
    _forgetSkip(queue[i].mid);
    // 这首没怎么听，再按下一首还是它
    if (mode == PlayMode.shuffle && smartShuffle && _radio == null) {
      final mid = queue[index].mid;
      if (!_round.contains(mid)) _round.insert(0, mid);
    }
    await _playAt(i, record: record, count: false, keepRecommended: true);
  }

  /// 进度还在走。暂停淡出时 [playing] 已经是 false，声音和进度要等淡完才停。
  bool get advancing => _player.state.playing;

  Future<void> play() async {
    if (_restored) {
      // 重启前已经数过这首
      return _playAt(index, pinnedNext: _pinnedNext, count: false);
    }
    // 定时停在一首的开头后又接着放，这一遍另记
    if (_playLog == null && current != null) {
      _playLog = _PlayLog(
        current!,
        _token,
        picked: false,
        shuffle: mode == PlayMode.shuffle && _radio == null,
      );
    }
    if (!_player.state.playing) {
      // 从静音开始放，再慢慢升回原来的音量
      _volumeFade.startFromSilence();
      await _player.play();
    } else if (!playing) {
      // 暂停还在淡出时又按了播放：从现在的音量直接升回去
      playing = true;
      notifyListeners();
    }
    await _volumeFade.rampPause(1);
  }

  Future<void> pause() async {
    _skips.clear();
    if (playing) {
      // 按钮先变成暂停，声音淡下去再真正停；中途又按了播放就不停了
      playing = false;
      notifyListeners();
      if (!await _volumeFade.rampPause(0)) return;
    } else {
      _volumeFade.cancelPauseRamp();
    }
    await _player.pause();
    // 快放完时按暂停，播放器报的暂停会被当成放完而忽略，这里补上
    _syncPlaying();
    notifyListeners();
  }

  Future<void> seek(Duration d) async {
    if (_restored) {
      return _playAt(index, start: d, pinnedNext: _pinnedNext, count: false);
    }
    return _player.seek(d);
  }

  /// 设置里改默认音质：保存下来，并从下一首开始使用。
  void setDefaultQuality(Quality q) {
    defaultQuality = q;
    quality = q;
    api.setPref(key: _defaultQualityKey, value: q.name);
    notifyListeners();
  }

  void setMode(PlayMode m) {
    mode = m;
    _resetRound();
    api.setPref(key: _modeKey, value: m.name);
    _saveSession();
    notifyListeners();
  }

  void setSmartShuffle(bool v) {
    smartShuffle = v;
    _resetRound();
    api.setPref(key: _smartShuffleKey, value: '$v');
    _saveSession();
    notifyListeners();
  }

  /// 关掉时拿掉没轮到的推荐歌，收藏了的留下；正在放的放完再拿掉。
  void setRecommendInLiked(bool v) {
    recommendInLiked = v;
    api.setPref(key: _recommendKey, value: '$v');
    if (!v && recommended.isNotEmpty) {
      final r = removeRecommendations(
        queue: queue,
        index: index,
        pinnedNext: _pinnedNext,
        recommended: recommended,
        isLiked: _liked,
      );
      queue = r.queue;
      index = r.index;
      _pinnedNext = r.pinnedNext;
      recommended = r.recommended;
      _saveSession();
    }
    notifyListeners();
  }

  Timer? _volumeSave;

  Future<void> setVolume(double v) {
    volume = v.clamp(0, 100);
    // 拖动音量时每帧都会调到这里，停下来再写库
    _volumeSave?.cancel();
    _volumeSave = Timer(const Duration(milliseconds: 400), _saveVolume);
    notifyListeners();
    return _volumeFade.apply();
  }

  void _saveVolume() {
    _volumeSave = null;
    api.setPref(key: _volumeKey, value: volume.toStringAsFixed(1));
  }

  Timer? _sleepTimer;

  /// 已经到点，在等当前这首放完。
  bool _sleepPending = false;

  /// [d] 之后停止播放，null 关闭定时。
  void setSleepTimer(Duration? d) {
    _clearSleep();
    if (d != null) {
      sleepAt = DateTime.now().add(d);
      _sleepTimer = Timer(d, _onSleep);
    }
    notifyListeners();
  }

  void setSleepAfterSong(bool v) {
    sleepAfterSong = v;
    api.setPref(key: _sleepAfterSongKey, value: '$v');
    // 正在等这首放完时关掉开关，就不再等了
    if (!v && _sleepPending) {
      _clearSleep();
      unawaited(pause());
      return;
    }
    notifyListeners();
  }

  void setFloatOutput(bool v) {
    floatOutput = v;
    api.setPref(key: _floatOutputKey, value: '$v');
    _effects.queueFloat(reload: true);
    notifyListeners();
  }

  void setNormalizeVolume(bool v) {
    normalizeVolume = v;
    api.setPref(key: _normalizeVolumeKey, value: '$v');
    final song = current;
    // 换歌途中旧歌还在放，交给 [_open] 按新设置调
    if (song != null && !loading) {
      unawaited(
        _gainOf(song).then((db) async {
          if (identical(current, song) && !loading) await _applyGain(db);
        }),
      );
    }
    notifyListeners();
  }

  /// 列表里没带响度的歌（旧版本存的队列等）去歌曲信息里补；最多等 1 秒，免得断网时卡住换歌。
  Future<double> _gainOf(Song song) async {
    if (!normalizeVolume) return 0;
    if (song.gainDb != 0 || isLocalSong(song)) return song.gainDb;
    try {
      return await api
          .getSongGain(mid: song.mid)
          .timeout(const Duration(seconds: 1));
    } catch (_) {
      return 0;
    }
  }

  Future<void> _applyGain(double db) =>
      _effects.applyGain(normalizeVolume ? db : 0);

  void setEqEnabled(bool v) {
    eqEnabled = v;
    api.setPref(key: _eqEnabledKey, value: '$v');
    _effects.queueEq();
    notifyListeners();
  }

  /// 拖动滑条时每帧都会调。
  void setEqBands(List<double> bands) {
    eqBands = List.of(bands);
    _eqSave?.cancel();
    _eqSave = Timer(const Duration(milliseconds: 400), _saveEqBands);
    // 放着歌每换一次滤镜都可能顿一下，拖动时最多 0.1 秒换一次，停手后再补上最后的值
    if (_eqThrottle == null) {
      _effects.queueEq();
      _eqThrottle = Timer(const Duration(milliseconds: 100), () {
        _eqThrottle = null;
        _effects.queueEq();
      });
    }
    notifyListeners();
  }

  Timer? _eqSave;
  Timer? _eqThrottle;

  void _saveEqBands() {
    _eqSave = null;
    api.setPref(
      key: _eqBandsKey,
      value: eqBands.map((b) => b.toStringAsFixed(1)).join(','),
    );
  }

  void _clearSleep() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepPending = false;
    sleepAt = null;
  }

  void _onSleep() {
    _sleepTimer = null;
    if (sleepAfterSong && playing) {
      _sleepPending = true;
      return;
    }
    _clearSleep();
    unawaited(pause());
  }

  /// 切换当前歌曲的音质：从当前进度继续播放，暂停状态保持暂停。
  /// 取链接失败时继续播放原来的音质。
  Future<void> setQuality(Quality q) async {
    final song = current;
    final previous = quality;
    quality = q;
    if (song == null || (q == actualQuality && !loading)) {
      notifyListeners();
      return;
    }
    final token = _token;
    final urlToken = ++_urlToken;
    loading = true;
    error = null;
    notifyListeners();
    try {
      await _open(
        song,
        q,
        token: token,
        urlToken: urlToken,
        start: position.value,
        play: playing,
      );
      if (token != _token || urlToken != _urlToken) return;
    } catch (e) {
      if (token != _token || urlToken != _urlToken) return;
      quality = previous;
      error = PlaybackFailed(song, e);
    }
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _exitListener?.dispose();
    // 退出时正在放的这首也要记上
    _finishPlay(interrupted: true);
    ++_token;
    _volumeFade.dispose();
    _sleepTimer?.cancel();
    if (_volumeSave != null) {
      _volumeSave!.cancel();
      _saveVolume();
    }
    _eqThrottle?.cancel();
    if (_eqSave != null) {
      _eqSave!.cancel();
      _saveEqBands();
    }
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    ++_metadataToken;
    ++_qualitiesToken;
    _auth.removeListener(_onAuthChanged);
    position.dispose();
    super.dispose();
  }
}
