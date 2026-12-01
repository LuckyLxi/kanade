part of 'player_controller.dart';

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

class _LocalPlayerController extends PlayerController {
  _LocalPlayerController(
    super.auth, {
    super.loadDisplayMetadata,
    Player? player,
    this._isLiked,
  }) : _player =
           player ??
           Player(configuration: const PlayerConfiguration(title: 'Kanade')),
       super._() {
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
        if (_holdGain) return;
        if (_playLog?.token == _token) _playLog!.advance(v);
        position.value = v;
        _countAt(v);
        _fadePos = v;
        _fadeClock.reset();
        _setGain(_gainAt(v));
        _startFadeTick();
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
        if (done && !_holdGain) _onCompleted();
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
    _restored = current != null;
    if (_restoredRadio case {
      'kind': final String kind,
      'seed': final List<dynamic> seed,
      'id': final int? id,
      'pages': final int pages,
    }) {
      _radioSource = RadioSource.fromMessage(kind, seed.cast<int>(), id);
      _radioPages = pages;
      _radio = _radioSource!._fetcher(pages);
    }
    _restoredRadio = null;
    if (mode == PlayMode.shuffle && smartShuffle) _round.addAll(_restoredRound);
    _restoredRound = const [];
    // 重启前插好、紧跟在当前这首后面的推荐歌按插队的放；隔开的是退回上一首留下的，不算
    if (current != null) {
      var end = index + 1;
      while (end < queue.length && recommended.contains(queue[end].mid)) {
        end++;
      }
      _pinnedNext = end - index - 1;
    }
    if (volume != 100) unawaited(_player.setVolume(volume));
    if (floatOutput) _floatFilter = _applyFloatFilter();
    if (eqEnabled) _queueEq();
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

  final Player _player;
  final bool Function(Song)? _isLiked;
  AppLifecycleListener? _exitListener;
  late final Future<void> _androidDiskCache = _configureAndroidDiskCache();
  final List<StreamSubscription> _subs = [];
  final _random = Random();

  /// 手动切歌时旧歌淡出最多这么久，免得点了下一首要等太久。
  static const _manualFadeOut = Duration(seconds: 1);

  /// 淡入淡出乘在 [volume] 上的系数（0–1），不改用户设的音量。
  double _gain = 1;

  /// 手动切歌正在淡出，或淡出完还没换上新歌：这时音量不再跟着进度走。
  bool _holdGain = false;
  Future<void>? _fadingOut;

  /// 按进度算淡入淡出系数：开头渐强，结尾渐弱。
  double _gainAt(Duration pos) {
    final f = fade.inMilliseconds;
    if (f == 0) return 1;
    final total = _player.state.duration.inMilliseconds;
    final ms = pos.inMilliseconds;
    final left = total > 0 ? total - ms : f;
    return (min(ms, left) / f).clamp(0.0, 1.0);
  }

  void _setGain(double g) {
    if (g == _gain) return;
    _gain = g;
    _applyVolume();
  }

  /// mpv 报进度的间隔比较稀，只在报进度时调音量会一级一级地跳。
  /// 淡入淡出区间里按上次报的进度加上经过的时间，每 16ms 算一次。
  Duration _fadePos = Duration.zero;
  final _fadeClock = Stopwatch()..start();
  Timer? _fadeTick;

  void _startFadeTick() {
    if (_fadeTick != null || _gain >= 1 || !_player.state.playing) return;
    _fadeTick = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (_holdGain || !_player.state.playing || _player.state.buffering) {
        _stopFadeTick();
        return;
      }
      // 卡住不报进度时最多往前推 0.5 秒，免得音量自己走完
      final ahead = _fadeClock.elapsed < const Duration(milliseconds: 500)
          ? _fadeClock.elapsed
          : const Duration(milliseconds: 500);
      final g = _gainAt(_fadePos + ahead);
      _setGain(g);
      if (g >= 1) _stopFadeTick();
    });
  }

  void _stopFadeTick() {
    _fadeTick?.cancel();
    _fadeTick = null;
  }

  /// 暂停、继续时的渐变系数（0–1），和按进度算的 [_gain] 分开乘，互不打乱。
  double _pauseGain = 1;

  /// 每次开始新的暂停/继续渐变就加一，旧的渐变看到不一样就停下。
  int _pauseRamp = 0;

  void _applyVolume() =>
      unawaited(_player.setVolume(volume * _gain * _pauseGain));

  /// 把 [_pauseGain] 渐变到 [to]，时长跟着播放过渡设置、最多 1 秒，关闭时立刻到位。
  /// 中途被新的渐变打断时返回 false。
  Future<bool> _rampPause(double to) async {
    final ramp = ++_pauseRamp;
    final from = _pauseGain;
    final total =
        (fade < _manualFadeOut ? fade : _manualFadeOut) * (to - from).abs();
    final clock = Stopwatch()..start();
    while (clock.elapsed < total) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      if (ramp != _pauseRamp) return false;
      final t = (clock.elapsedMicroseconds / total.inMicroseconds).clamp(
        0.0,
        1.0,
      );
      _pauseGain = from + (to - from) * t;
      _applyVolume();
    }
    _pauseGain = to;
    _applyVolume();
    return true;
  }

  /// 手动切歌前把正在放的歌淡出。连着点几首时共用同一次淡出。
  Future<void> _fadeOutCurrent() {
    if (!playing || fade == Duration.zero || _gain == 0) return Future.value();
    _holdGain = true;
    return _fadingOut ??= () async {
      final from = _gain;
      final total = (fade < _manualFadeOut ? fade : _manualFadeOut) * from;
      final clock = Stopwatch()..start();
      do {
        await Future<void>.delayed(const Duration(milliseconds: 16));
        _setGain(
          from *
              (1 - clock.elapsedMicroseconds / total.inMicroseconds).clamp(
                0.0,
                1.0,
              ),
        );
      } while (clock.elapsed < total);
      _fadingOut = null;
    }();
  }

  /// 淡出后新歌没换成（取不到音源、跳过也都失败）：旧歌还在放，音量和进度重新跟着它走，
  /// 不然它静音放下去、放完也不切歌。
  void _releaseHold() {
    if (!_holdGain) return;
    _holdGain = false;
    _setGain(_gainAt(_player.state.position));
    // 淡出期间旧歌放完的事件被忽略了
    if (_player.state.completed) _onCompleted();
  }

  /// 设置里改播放过渡时长，从当前进度起生效。
  @override
  void setFade(Duration d) {
    fade = d;
    api.setPref(key: PlayerController._fadeKey, value: '${d.inSeconds}');
    if (!_holdGain) _setGain(_gainAt(_player.state.position));
    notifyListeners();
  }

  /// 上次的队列是启动时恢复出来的，还没取过音源：按播放键时才真正打开。
  bool _restored = false;

  /// 播放进程重启后交回的进度，按播放键时从这里开始。
  Duration? _restoredStart;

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

  @override
  Map<String, Object?>? get _radioSession => _radio == null
      ? null
      : {
          'kind': _radioSource!.kind,
          'seed': _radioSource!.seed,
          'id': _radioSource!.id,
          'pages': _radioPages,
        };

  @override
  List<String>? get _roundSession => _round.isEmpty ? null : _round;

  @override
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
  @override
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

  /// 放过的推荐歌从队列里拿掉，[target] 前面跳过的也拿掉。换到的不是推荐歌、不在“下一首播放”里、
  /// 后面也没紧跟着推荐时，后面没轮到的也拿掉：那是点了别的歌，这批推荐作废。[keep]（退回上一首）时
  /// 都留着，退回去可能绕到了队尾。收藏了的留下当普通的歌。返回 [target] 的新下标和它后面插队的首数：紧跟在它后面的
  /// 推荐是它那一批，也算插队。
  (int, int) _dropRecommendations(
    int target, {
    required int pinnedNext,
    bool keep = false,
  }) {
    if (recommended.isEmpty) return (target, pinnedNext);
    var end = target + 1;
    while (end < queue.length && recommended.contains(queue[end].mid)) {
      end++;
    }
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
      if (j == target ||
          !recommended.contains(s.mid) ||
          (_isLiked?.call(s) ?? false)) {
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
    if (recommended.contains(next.mid) && !(_isLiked?.call(next) ?? false)) {
      left.add(next.mid);
    }
    if (kept.length != queue.length) queue = kept;
    recommended = left;
    return (t, pinnedNext > 0 ? pinnedNext : batch);
  }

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

  /// 能推的：没收藏、不在队列里、这次没推过，也不和前 3 首同歌手。
  bool Function(Song) _recommendable() {
    final known = {for (final s in queue) s.mid, ..._pushed};
    final singers = {
      for (final s in [..._recentPlayed, ?current])
        for (final g in s.singers)
          if (g.mid.isNotEmpty) g.mid,
    };
    return (s) =>
        !known.contains(s.mid) &&
        !(_isLiked?.call(s) ?? false) &&
        !s.singers.any((g) => singers.contains(g.mid));
  }

  /// 从 [from] 里按顺序取够 [count] 首，两首推荐也不同歌手。
  static void _take(List<Song> picks, Iterable<Song> from, int count) {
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

  /// 只开推荐：相似歌曲前 5 首里随机挑，不够再用猜你喜欢补。
  Future<List<Song>> _similarRecommendations(Song seed, int count) async {
    final ok = _recommendable();
    final pool = (await _similarTo(seed)).where(ok).take(5).toList()
      ..shuffle(_random);
    final picks = <Song>[];
    _take(picks, pool, count);
    if (picks.length < count) {
      _take(picks, (await _guessYouLike()).where(ok), count);
    }
    return picks;
  }

  /// 智能随机也开着：相似歌曲和猜你喜欢合在一起，按播放记录排一遍取前面的。
  Future<List<Song>> _scoredRecommendations(Song seed, int count) async {
    final (similar, guess, scores) = await (
      _similarTo(seed),
      _guessYouLike(),
      _scores(),
    ).wait;
    final ok = _recommendable();
    final seen = <String>{};
    final pool = [
      for (final s in [...similar, ...guess])
        if (ok(s) && seen.add(s.mid)) s,
    ];
    final picks = <Song>[];
    _take(
      picks,
      shuffleRound(
        pool,
        scores,
        recent: _recentWith(const []),
        random: _random,
      ),
      count,
    );
    return picks;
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
  @override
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
  @override
  Future<void> playAt(int i) => _playAt(i, picked: true);

  @override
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

  @override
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
    (i, pinnedNext) = _dropRecommendations(
      i,
      pinnedNext: pinnedNext,
      keep: keepRecommended,
    );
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
    _restoredStart = null;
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
      await _fadeOutCurrent();
      if (stale()) return;
    }
    await _floatFilter;
    if (_aoReloadPending) await _reloadAo();
    if (stale()) return;
    _attempt = attempt;
    // 暂停淡到一半就换歌：不再接着淡，新歌照常按进度渐强
    _pauseRamp++;
    _pauseGain = 1;
    // 新歌从静音开始，等进度走起来再渐强
    _stopFadeTick();
    _fadePos = start ?? Duration.zero;
    _fadeClock.reset();
    _gain = _gainAt(_fadePos);
    _applyVolume();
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
      if (!stale()) _holdGain = false;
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

  @override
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

  @override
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

  @override
  bool get advancing => _player.state.playing;

  @override
  Future<void> play() async {
    if (_restored) {
      // 重启前已经数过这首
      return _playAt(
        index,
        start: _restoredStart,
        pinnedNext: _pinnedNext,
        count: false,
      );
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
      _pauseRamp++;
      _pauseGain = 0;
      _applyVolume();
      await _player.play();
    } else if (!playing) {
      // 暂停还在淡出时又按了播放：从现在的音量直接升回去
      playing = true;
      notifyListeners();
    }
    await _rampPause(1);
  }

  @override
  Future<void> pause() async {
    _skips.clear();
    if (playing) {
      // 按钮先变成暂停，声音淡下去再真正停；中途又按了播放就不停了
      playing = false;
      notifyListeners();
      if (!await _rampPause(0)) return;
    } else {
      _pauseRamp++;
    }
    await _player.pause();
    // 快放完时按暂停，播放器报的暂停会被当成放完而忽略，这里补上
    _syncPlaying();
    notifyListeners();
  }

  @override
  Future<void> seek(Duration d) async {
    if (_restored) {
      return _playAt(index, start: d, pinnedNext: _pinnedNext, count: false);
    }
    return _player.seek(d);
  }

  @override
  Future<void> restorePosition(Duration d) async {
    if (!_restored) return;
    _restoredStart = d;
    position.value = d;
  }

  @override
  Future<({int limitMb, int bytes})> audioCacheInfo() async => (
    limitMb: api.getAudioCacheLimitMb(),
    bytes: await api.getAudioCacheSize(),
  );

  @override
  Future<void> setAudioCacheLimit(int mb) => api.setAudioCacheLimitMb(mb: mb);

  @override
  Future<void> clearAudioCache() => api.clearAudioCache();

  /// 设置里改默认音质：保存下来，并从下一首开始使用。
  @override
  void setDefaultQuality(Quality q) {
    defaultQuality = q;
    quality = q;
    api.setPref(key: PlayerController._defaultQualityKey, value: q.name);
    notifyListeners();
  }

  @override
  void setMode(PlayMode m) {
    mode = m;
    _resetRound();
    api.setPref(key: PlayerController._modeKey, value: m.name);
    _saveSession();
    notifyListeners();
  }

  @override
  void setSmartShuffle(bool v) {
    smartShuffle = v;
    _resetRound();
    api.setPref(key: PlayerController._smartShuffleKey, value: '$v');
    _saveSession();
    notifyListeners();
  }

  /// 关掉时拿掉没轮到的推荐歌，收藏了的留下；正在放的放完再拿掉。
  @override
  void setRecommendInLiked(bool v) {
    recommendInLiked = v;
    api.setPref(key: PlayerController._recommendKey, value: '$v');
    if (!v && recommended.isNotEmpty) {
      final playing = current?.mid;
      var before = 0;
      var pinned = 0;
      final keep = <Song>[];
      for (var j = 0; j < queue.length; j++) {
        final s = queue[j];
        if (j == index ||
            !recommended.contains(s.mid) ||
            (_isLiked?.call(s) ?? false)) {
          keep.add(s);
        } else if (j < index) {
          before++;
        } else if (j <= index + _pinnedNext) {
          pinned++;
        }
      }
      queue = keep;
      index -= before;
      _pinnedNext -= pinned;
      recommended = {
        if (playing != null && recommended.contains(playing)) playing,
      };
      _saveSession();
    }
    notifyListeners();
  }

  Timer? _volumeSave;

  @override
  Future<void> setVolume(double v) {
    volume = v.clamp(0, 100);
    // 拖动音量时每帧都会调到这里，停下来再写库
    _volumeSave?.cancel();
    _volumeSave = Timer(const Duration(milliseconds: 400), _saveVolume);
    notifyListeners();
    return _player.setVolume(volume * _gain * _pauseGain);
  }

  void _saveVolume() {
    _volumeSave = null;
    api.setPref(
      key: PlayerController._volumeKey,
      value: volume.toStringAsFixed(1),
    );
  }

  Timer? _sleepTimer;

  /// 已经到点，在等当前这首放完。
  bool _sleepPending = false;

  /// [d] 之后停止播放，null 关闭定时。
  @override
  void setSleepTimer(Duration? d) {
    _clearSleep();
    if (d != null) {
      sleepAt = DateTime.now().add(d);
      _sleepTimer = Timer(d, _onSleep);
    }
    notifyListeners();
  }

  @override
  void setSleepAfterSong(bool v) {
    sleepAfterSong = v;
    api.setPref(key: PlayerController._sleepAfterSongKey, value: '$v');
    // 正在等这首放完时关掉开关，就不再等了
    if (!v && _sleepPending) {
      _clearSleep();
      unawaited(pause());
      return;
    }
    notifyListeners();
  }

  @override
  void setFloatOutput(bool v) {
    floatOutput = v;
    api.setPref(key: PlayerController._floatOutputKey, value: '$v');
    _floatFilter = _floatFilter.then((_) => _applyFloatFilter(reload: true));
    notifyListeners();
  }

  /// 依次改浮点滤镜；[_open] 等它改完再开新歌，免得音频输出按旧格式建起来。
  Future<void> _floatFilter = Future.value();
  bool _floatFilterOn = false;
  bool _aoReloadPending = false;

  // 不用 audio-format：设成 float 后再也改不回自动。
  // 只加减带标签的这一个滤镜，不动 af 里别的。
  Future<void> _applyFloatFilter({bool reload = false}) async {
    final native = _player.platform;
    if (native is! NativePlayer || floatOutput == _floatFilterOn) return;
    try {
      await native.command(
        floatOutput
            ? ['af', 'add', '@kanadefloat:format=format=float']
            : ['af', 'remove', '@kanadefloat'],
      );
      _floatFilterOn = floatOutput;
    } catch (e) {
      debugPrint('float output filter failed: $e');
      floatOutput = _floatFilterOn;
      api.setPref(key: PlayerController._floatOutputKey, value: '$floatOutput');
      notifyListeners();
      return;
    }
    if (!reload) return;
    // 已经开着的音频输出会沿用原来的格式，要重建一次才换过来；
    // 正在放就留到换歌时再重建，免得当场断音
    if (_player.state.playing) {
      _aoReloadPending = true;
    } else {
      await _reloadAo();
    }
  }

  @override
  void setNormalizeVolume(bool v) {
    normalizeVolume = v;
    api.setPref(key: PlayerController._normalizeVolumeKey, value: '$v');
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

  // mpv 默认不读回放增益标签，这时 replaygain-fallback 就是固定要调的分贝数，改了当场生效。
  // 不用 af 滤镜：这个 libmpv 里没有 ffmpeg 的 volume。
  Future<void> _applyGain(double db) async {
    final native = _player.platform;
    if (native is! NativePlayer) return;
    if (!normalizeVolume) db = 0;
    try {
      await native.setProperty('replaygain-fallback', db.toStringAsFixed(2));
    } catch (e) {
      debugPrint('volume normalize failed: $e');
    }
  }

  @override
  void setEqEnabled(bool v) {
    eqEnabled = v;
    api.setPref(key: PlayerController._eqEnabledKey, value: '$v');
    _queueEq();
    notifyListeners();
  }

  @override
  void setEqBands(List<double> bands) {
    eqBands = List.of(bands);
    _eqSave?.cancel();
    _eqSave = Timer(const Duration(milliseconds: 400), _saveEqBands);
    // 放着歌每换一次滤镜都可能顿一下，拖动时最多 0.1 秒换一次，停手后再补上最后的值
    if (_eqThrottle == null) {
      _queueEq();
      _eqThrottle = Timer(const Duration(milliseconds: 100), () {
        _eqThrottle = null;
        _queueEq();
      });
    }
    notifyListeners();
  }

  Timer? _eqSave;
  Timer? _eqThrottle;

  void _saveEqBands() {
    _eqSave = null;
    api.setPref(
      key: PlayerController._eqBandsKey,
      value: eqBands.map((b) => b.toStringAsFixed(1)).join(','),
    );
  }

  Future<void> _eqFilter = Future.value();

  /// af 里现在的均衡器滤镜图，没加是 null。
  String? _eqGraphApplied;

  void _queueEq() => _eqFilter = _eqFilter.then((_) => _applyEq());

  // 十段放在一个 lavfi 滤镜图里：拆成十个 mpv 滤镜时，s16 的歌到第三段就因声道布局出错被停用。
  // af-command 会发给图里每个滤镜，没法只改一段，所以改了就用同标签的 af add 把整个图换掉。
  // 这个 ffmpeg 没有 aresample，图里转不了格式，先用 mpv 的 format 转成滤镜要的平面浮点。
  Future<void> _applyEq() async {
    final native = _player.platform;
    if (native is! NativePlayer) return;
    final graph = eqEnabled
        ? '@kanadeeq:lavfi=[${[for (var i = 0; i < eqBands.length; i++) 'equalizer=f=${PlayerController.eqFrequencies[i]}:t=o:w=1'
                ':g=${eqBands[i].toStringAsFixed(1)}:r=f32'].join(',')}]'
        : null;
    if (graph == _eqGraphApplied) return;
    try {
      await native.command(switch ((graph, _eqGraphApplied)) {
        (null, _) => ['af', 'remove', '@kanadeeqfmt,@kanadeeq'],
        (final g?, null) => [
          'af',
          'add',
          '@kanadeeqfmt:format=format=floatp,$g',
        ],
        (final g?, _) => ['af', 'add', g],
      });
      _eqGraphApplied = graph;
    } catch (e) {
      debugPrint('equalizer filter failed: $e');
      // 开关跟着 af 里实际有没有均衡器走，免得显示开着却没声音变化
      final applied = _eqGraphApplied != null;
      if (eqEnabled != applied) {
        eqEnabled = applied;
        api.setPref(key: PlayerController._eqEnabledKey, value: '$applied');
        notifyListeners();
      }
    }
  }

  Future<void> _reloadAo() async {
    _aoReloadPending = false;
    final native = _player.platform;
    if (native is! NativePlayer) return;
    try {
      await native.command(['ao-reload']);
    } catch (e) {
      debugPrint('ao-reload failed: $e');
    }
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
  @override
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
    _stopFadeTick();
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
    super.dispose();
  }
}
