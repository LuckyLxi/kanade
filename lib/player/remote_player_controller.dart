part of 'player_controller.dart';

class _RemotePlayerController extends PlayerController {
  _RemotePlayerController(
    super.auth,
    this._library,
    this._locale,
    this._connection,
  ) : super._() {
    _subscriptions = [
      _connection.state.listen(_applyUpdate),
      _connection.restarts.listen((_) {
        _resumePosition();
        // 新的播放进程自己可能拉不到红心
        if (_likedLoaded) _sendLikedIds();
      }),
      _library.likeChanged.listen(_sendLike),
      _library.likedLoaded.listen((_) {
        _likedLoaded = true;
        _sendLikedIds();
      }),
    ];
    _lifecycle = AppLifecycleListener(onResume: _connect, onPause: _unwatch);
    _auth.addListener(_syncAuth);
    _locale.addListener(_syncLocale);
    _connect();
  }

  final LibraryController _library;
  final LocaleController _locale;
  final AndroidPlaybackConnection _connection;
  late final List<StreamSubscription<Object?>> _subscriptions;
  late final AppLifecycleListener _lifecycle;
  bool _disposed = false;
  bool _resuming = false;
  bool _watching = true;

  void _connect() {
    _watching = true;
    _connection.setWatching(true);
    _ignore(
      _connection.connect().then<void>((_) {
        if (_likedUnsent) _sendLikedIds();
      }),
    );
  }

  // 不看时播放进程不推快照，手上那条可能比之后发出的命令还旧，放开时不能拿它套
  void _unwatch() {
    _watching = false;
    _latest = null;
    _connection.setWatching(false);
  }

  // 新拉起的播放进程从会话里恢复了同一首歌，但进度归零：把界面记得的进度交给它，
  // 按播放键时从这里接着放。只存在内存里，两个进程都重启时还是从头开始。
  // 交回之前它报上来的 0 不显示，进度条不会闪回开头
  void _resumePosition() {
    final at = position.value;
    if (current == null || at == Duration.zero) return;
    _resuming = true;
    _ignore(restorePosition(at).whenComplete(() => _resuming = false));
  }

  void _ignore(Future<Object?> future) {
    unawaited(
      future.then<void>(
        (_) {},
        onError: (Object failure) {
          if (_disposed) return;
          error = StreamFailed(failure.toString());
          notifyListeners();
        },
      ),
    );
  }

  void _syncAuth() {
    _likedLoaded = _likedUnsent = false;
    _ignore(_connection.call(PlaybackOp.auth));
  }

  void _syncLocale() => _ignore(_connection.call(PlaybackOp.locale));

  /// 界面拉到过这个账号的整份红心列表，没拉到时交出去会把播放进程的盖成空的。
  bool _likedLoaded = false;

  /// 红心有改动没送到播放进程，下次连上时补交整份。
  bool _likedUnsent = false;

  // 界面这边点的红心不管是不是正在放的歌都告诉播放进程，它快照里的红心才能照收。
  // 没送到不算播放出错
  void _sendLike((Song, bool) change) =>
      _sendHeld(
        ['liked'],
        PlaybackOp.like,
        [songToJson(change.$1), change.$2],
      ).catchError((Object _) {
        if (_likedLoaded) _likedUnsent = true;
      });

  // 播放进程自己没拉到红心列表时，快照会把界面这边的红心盖掉
  void _sendLikedIds() {
    _likedUnsent = false;
    _sendHeld(['liked'], PlaybackOp.likedIds, _library.likedIds).catchError((
      Object _,
    ) {
      // 换了账号后才失败的不补交，新账号的红心还没拉到
      if (_likedLoaded) _likedUnsent = true;
    });
  }

  /// 最近一条状态快照，放开时按它重新套一次。
  PlaybackMessage? _latest;

  /// 播放进程最后推来的队列。快照只在队列变了时才带，放开队列时按它恢复，
  /// 删除、挪动没成功也会退回播放进程那边的队列。
  Object? _serverQueue;

  void _applyUpdate(PlaybackMessage message) {
    if (_disposed) return;
    if (message['position'] case final int milliseconds) {
      // 删掉正在放的那首后、收到回复前推来的进度可能还是被删那首的
      if (_resuming || _removingCurrent > 0) return;
      position.value = Duration(milliseconds: milliseconds);
      return;
    }
    if (message['queue'] case final queue?) _serverQueue = queue;
    if (_watching) _latest = message;
    _applyState(message);
  }

  void _applyState(PlaybackMessage latest) {
    final message = _withHeld(latest);
    final before = current?.mid;
    decodePlayerState(this, message);
    if (before != current?.mid) _refreshDisplayMetadata();
    if (current case final song?) {
      if (message['liked'] case final bool liked) {
        _library.updateLiked(song, liked);
      }
    }
    notifyListeners();
  }

  // 放开后按最近的快照再套一次：播放进程最后定下的值可能和界面改的不一样
  void _release({bool queue = false}) {
    if (_disposed) return;
    if (_latest case final latest?) {
      // 只有放开队列时才要重新解码队列，别的字段放开时界面的队列就是播放进程的
      final message = {...latest}..remove('queue');
      // 一样就不重新解码，界面的队列还是原来那个 List
      if (queue && !_isQueue(_serverQueue)) message['queue'] = _serverQueue;
      _applyState(message);
    }
  }

  bool _isQueue(Object? items) {
    if (items is! List<Object?> || items.length != queue.length) return false;
    for (var i = 0; i < items.length; i++) {
      if ((items[i] as Map<String, Object?>)['mid'] != queue[i].mid) {
        return false;
      }
    }
    return true;
  }

  Future<void> _send(PlaybackOp op, [Object? arguments]) async {
    await _connection.call(op, arguments);
  }

  /// 界面先改了、还没收到回复的字段（快照里的键）和个数。播放进程先推状态再回复，
  /// 这期间推来的快照可能是改动前的，这些字段留着界面这边的值。
  /// liked 不在界面的状态里，留着时快照里的红心不照收。
  final _held = <String, int>{};

  /// 删除、挪动后还没收到回复的。这期间的快照可能是改动前的：队列、index 和当前这首的
  /// 加载状态留着界面的，快照里的红心是播放进程那边当前那首的，也不照收。
  final _queueHeld = <Object>{};

  /// 删掉正在放的那首后还没收到回复的个数。
  int _removingCurrent = 0;

  static const _songKeys = [
    'duration',
    'loading',
    'buffering',
    'actualQuality',
    'error',
  ];

  Future<void> _sendHeld(
    List<String> keys,
    PlaybackOp op, [
    Object? arguments,
  ]) {
    for (final key in keys) {
      _held.update(key, (n) => n + 1, ifAbsent: () => 1);
    }
    return _send(op, arguments).whenComplete(() {
      var released = false;
      for (final key in keys) {
        if (_held.update(key, (n) => n - 1) == 0) {
          _held.remove(key);
          released = true;
        }
      }
      if (released) _release();
    });
  }

  Future<void> _sendQueue(PlaybackOp op, Object? arguments) {
    final token = Object();
    _queueHeld.add(token);
    return _send(op, arguments).whenComplete(() {
      _queueHeld.remove(token);
      if (_queueHeld.isEmpty) _release(queue: true);
    });
  }

  PlaybackMessage _withHeld(PlaybackMessage message) {
    if (_held.isEmpty && _queueHeld.isEmpty) return message;
    final local = encodePlayerState(this, includeQueue: false);
    final held = {...message, for (final key in _held.keys) key: local[key]};
    if (_queueHeld.isNotEmpty) {
      held
        ..remove('queue')
        ..['index'] = index
        ..remove('liked');
      for (final key in _songKeys) {
        held[key] = local[key];
      }
    }
    return held;
  }

  static List<Map<String, Object?>> _songs(List<Song> songs) =>
      songs.map(songToJson).toList();

  @override
  Future<void> playList(
    List<Song> songs,
    int? start, {
    bool picked = true,
    bool liked = false,
  }) => _send(PlaybackOp.playList, [_songs(songs), start, picked, liked]);

  @override
  Future<void> playRadio(RadioSource source, {List<Song>? first}) => _send(
    PlaybackOp.playRadio,
    [source.kind, source.seed, source.id, first == null ? null : _songs(first)],
  );

  @override
  PlayNextResult playNext(Song song) {
    if (current?.mid == song.mid) return PlayNextResult.current;
    _ignore(_send(PlaybackOp.playNext, songToJson(song)));
    return current == null ? PlayNextResult.started : PlayNextResult.queued;
  }

  @override
  Future<void> playAt(int i) => _send(PlaybackOp.playAt, i);

  // 删除和挪动先改界面这边的队列，拖完松手列表不会先弹回原位再等播放服务的快照
  @override
  Future<void> removeAt(int i) {
    if (i < 0 || i >= queue.length) return Future.value();
    final before = current?.mid;
    final (q, n) = removeFromQueue(queue, index, i);
    queue = q;
    index = n;
    final removingCurrent = before != current?.mid;
    if (removingCurrent) {
      // 换上的歌还没开始加载，别接着显示被删那首的时长、进度、音质和错误
      duration = Duration(seconds: current?.durationSecs ?? 0);
      position.value = Duration.zero;
      loading = current != null;
      buffering = false;
      actualQuality = null;
      error = null;
      _refreshDisplayMetadata();
      _removingCurrent++;
    }
    notifyListeners();
    final sent = _sendQueue(PlaybackOp.removeAt, i);
    if (!removingCurrent) return sent;
    return sent.whenComplete(() => _removingCurrent--);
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
    final (q, n) = moveInQueue(queue, index, from, to);
    queue = q;
    index = n;
    notifyListeners();
    _ignore(_sendQueue(PlaybackOp.moveQueue, [from, to]));
  }

  @override
  Future<void> next() => _send(PlaybackOp.next);

  @override
  Future<void> previous() => _send(PlaybackOp.previous);

  @override
  Future<void> play() => _send(PlaybackOp.play);

  @override
  Future<void> pause() => _send(PlaybackOp.pause);

  @override
  Future<void> toggle() => _send(PlaybackOp.toggle);

  @override
  Future<void> seek(Duration d) => _send(PlaybackOp.seek, d.inMilliseconds);

  @override
  Future<void> restorePosition(Duration d) =>
      _send(PlaybackOp.restorePosition, d.inMilliseconds);

  @override
  void setMode(PlayMode m) {
    mode = m;
    notifyListeners();
    _ignore(_sendHeld(['mode'], PlaybackOp.mode, m.name));
  }

  @override
  void setSmartShuffle(bool v) {
    smartShuffle = v;
    notifyListeners();
    _ignore(_sendHeld(['smartShuffle'], PlaybackOp.smartShuffle, v));
  }

  @override
  void setRecommendInLiked(bool v) {
    recommendInLiked = v;
    notifyListeners();
    _ignore(_sendHeld(['recommendInLiked'], PlaybackOp.recommendInLiked, v));
  }

  @override
  void setDefaultQuality(Quality q) {
    defaultQuality = quality = q;
    notifyListeners();
    _ignore(
      _sendHeld(
        ['defaultQuality', 'quality'],
        PlaybackOp.defaultQuality,
        q.name,
      ),
    );
  }

  @override
  void setFade(Duration d) {
    fade = d;
    notifyListeners();
    _ignore(_sendHeld(['fade'], PlaybackOp.fade, d.inSeconds));
  }

  // 定时在播放服务里走，界面退到后台或被回收也照样到点停
  @override
  void setSleepTimer(Duration? d) {
    sleepAt = d == null ? null : DateTime.now().add(d);
    notifyListeners();
    _ignore(_sendHeld(['sleepAt'], PlaybackOp.sleep, d?.inSeconds));
  }

  @override
  void setSleepAfterSong(bool v) {
    sleepAfterSong = v;
    notifyListeners();
    _ignore(_sendHeld(['sleepAfterSong'], PlaybackOp.sleepAfterSong, v));
  }

  @override
  void setFloatOutput(bool v) {
    floatOutput = v;
    notifyListeners();
    _ignore(_sendHeld(['floatOutput'], PlaybackOp.floatOutput, v));
  }

  @override
  void setNormalizeVolume(bool v) {
    normalizeVolume = v;
    notifyListeners();
    _ignore(_sendHeld(['normalizeVolume'], PlaybackOp.normalizeVolume, v));
  }

  @override
  void setEqEnabled(bool v) {
    eqEnabled = v;
    notifyListeners();
    _ignore(_sendHeld(['eqEnabled'], PlaybackOp.eqEnabled, v));
  }

  @override
  void setEqBands(List<double> bands) {
    eqBands = List.of(bands);
    notifyListeners();
    _ignore(_sendHeld(['eqBands'], PlaybackOp.eqBands, eqBands));
  }

  @override
  Future<void> setVolume(double v) {
    volume = v.clamp(0, 100);
    notifyListeners();
    return _sendHeld(['volume'], PlaybackOp.volume, volume);
  }

  @override
  Future<void> setQuality(Quality q) => _send(PlaybackOp.quality, q.name);

  @override
  Future<({int limitMb, int bytes})> audioCacheInfo() async {
    final value = await _connection.call(PlaybackOp.cacheInfo) as List<Object?>;
    return (limitMb: value[0] as int, bytes: value[1] as int);
  }

  @override
  Future<void> setAudioCacheLimit(int mb) => _send(PlaybackOp.cacheLimit, mb);

  @override
  Future<void> clearAudioCache() => _send(PlaybackOp.clearAudioCache);

  @override
  void dispose() {
    _disposed = true;
    _auth.removeListener(_syncAuth);
    _locale.removeListener(_syncLocale);
    _lifecycle.dispose();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }
}
