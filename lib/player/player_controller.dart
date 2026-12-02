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
import '../data/song_json.dart';
import '../library/library_controller.dart';
import '../settings/locale_controller.dart';
import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';
import 'android_playback_connection.dart';
import 'audio_effects.dart';
import 'audio_source.dart';
import 'liked_recommend.dart';
import 'player_error.dart';
import 'playback_messages.dart';
import 'player_session_store.dart';
import 'smart_shuffle.dart';
import 'volume_fade.dart';

part 'local_player_controller.dart';
part 'remote_player_controller.dart';

enum PlayMode { sequence, repeatOne, shuffle }

class RadioSource {
  const RadioSource.guess() : kind = 'guess', seed = const [], id = null;
  const RadioSource.radar(this.seed) : kind = 'radar', id = null;
  const RadioSource.station(this.id) : kind = 'station', seed = const [];
  const RadioSource.fromMessage(this.kind, this.seed, this.id);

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

/// 两种播放实现共用的状态与展示元数据，不持有本地播放器。
abstract class PlayerController extends ChangeNotifier {
  /// [isLiked] 给智能随机加分用。
  factory PlayerController(
    AuthController auth, {
    bool loadDisplayMetadata,
    Player? player,
    bool Function(Song)? isLiked,
  }) = _LocalPlayerController;

  factory PlayerController.android(
    AuthController auth,
    LibraryController library,
    LocaleController locale,
    AndroidPlaybackConnection connection,
  ) = _RemotePlayerController;

  PlayerController._(this._auth, {this.loadDisplayMetadata = true}) {
    _auth.addListener(_onAuthChanged);
    _restoreSession();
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

  /// 进度还在走。暂停淡出时 [playing] 已经是 false，声音和进度要等淡完才停。
  bool get advancing => playing;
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

  /// [start] 为 null 时按播放模式选第一首（随机播放）。“播放全部”这类不是点了某首的，
  /// [picked] 传 false，智能随机不把它当成用户选的。[liked]：放的是“我喜欢”。
  Future<void> playList(
    List<Song> songs,
    int? start, {
    bool picked = true,
    bool liked = false,
  });
  Future<void> playRadio(RadioSource source, {List<Song>? first});
  PlayNextResult playNext(Song song);
  Future<void> playAt(int i);

  /// 从队列里删掉第 [i] 首；删的是正在放的就接着放下一首，删空了就停下。
  Future<void> removeAt(int i);

  /// 把第 [from] 首挪到第 [to] 个位置（挪完后的下标）。
  void moveQueue(int from, int to);
  Future<void> next();
  Future<void> previous();
  Future<void> play();
  Future<void> pause();
  Future<void> toggle() => playing ? pause() : play();
  Future<void> seek(Duration d);

  /// 播放进程重启后交回原来的进度：只记下位置，不开始播放。
  Future<void> restorePosition(Duration d);
  void setMode(PlayMode m);
  void setSmartShuffle(bool v);
  void setRecommendInLiked(bool v);
  void cycleMode() =>
      setMode(PlayMode.values[(mode.index + 1) % PlayMode.values.length]);
  void setDefaultQuality(Quality q);
  Future<void> setQuality(Quality q);
  void setFade(Duration d);
  Future<void> setVolume(double v);
  void setSleepTimer(Duration? d);
  void setSleepAfterSong(bool v);
  void setFloatOutput(bool v);
  void setNormalizeVolume(bool v);
  void setEqEnabled(bool v);

  /// 拖动滑条时每帧都会调。
  void setEqBands(List<double> bands);
  Future<({int limitMb, int bytes})> audioCacheInfo();
  Future<void> setAudioCacheLimit(int mb);
  Future<void> clearAudioCache();

  /// 恢复、切歌和远程快照共用；清空队列时也要使旧请求失效。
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

  /// 正在放的电台，存进会话；普通播放列表为 null。
  Map<String, Object?>? get _radioSession => null;

  /// 启动时从会话里读到的电台，由本地播放器接着往下取。
  Map<String, dynamic>? _restoredRadio;

  /// 智能随机这一轮还没放到的歌，存进会话，重启后接着放完这一轮。
  List<String>? get _roundSession => null;

  /// 启动时从会话里读到的那一轮，由本地播放器接着用。
  List<String> _restoredRound = const [];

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
    _restoredRadio = session.radio;
    _restoredRound = session.round;
    likedQueue = session.liked;
    recommended = {
      for (final s in queue)
        if (session.recommended.contains(s.mid)) s.mid,
    };
    // 旧版本只把模式存在会话里
    if (api.getPref(key: _modeKey) == null) {
      mode = PlayMode.values.asNameMap()[session.mode] ?? mode;
    }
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

  @override
  void dispose() {
    ++_metadataToken;
    ++_qualitiesToken;
    _auth.removeListener(_onAuthChanged);
    position.dispose();
    super.dispose();
  }
}
