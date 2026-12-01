import 'dart:async';

import 'package:flutter/foundation.dart';

import '../auth/auth_controller.dart';
import '../data/data_ext.dart';
import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';

/// 红心状态和自己的歌单。写操作只在用户点击后发出。
class LibraryController extends ChangeNotifier {
  LibraryController(this._auth) {
    _auth.addListener(_onAuthChanged);
    _onAuthChanged();
  }

  final AuthController _auth;
  Set<int> _liked = {};

  /// 正在提交的歌曲，防止连点。
  final Set<int> _pending = {};

  bool isLiked(Song s) => _liked.contains(s.id.toInt());

  /// 刚加上红心的歌，在通知之前发出；“我喜欢”页面拿它插到最前面。
  Stream<Song> get songLiked => _songLiked.stream;
  final _songLiked = StreamController<Song>.broadcast(sync: true);

  /// 在这个进程里提交成功的红心改动，不含 [updateLiked] 收到的；安卓界面进程拿它告诉播放进程。
  Stream<(Song, bool)> get likeChanged => _likeChanged.stream;
  final _likeChanged = StreamController<(Song, bool)>.broadcast(sync: true);

  bool _like(Song s) {
    final added = _liked.add(s.id.toInt());
    if (added) _songLiked.add(s);
    return added;
  }

  /// 重新拉到整份红心列表后发出；安卓界面进程拿它把整份交给播放进程。
  Stream<void> get likedLoaded => _likedLoaded.stream;
  final _likedLoaded = StreamController<void>.broadcast(sync: true);

  List<int> get likedIds => _liked.toList();

  /// 播放进程收到界面进程拉到的整份红心列表，它自己没拉到时快照里的红心也不会错。
  void replaceLiked(Iterable<int> ids) {
    _liked = ids.toSet();
    notifyListeners();
  }

  void _setLiked(Song s, bool liked) {
    // 提交途中被 dispose 了
    if (_likeChanged.isClosed) return;
    liked ? _like(s) : _liked.remove(s.id.toInt());
    _likeChanged.add((s, liked));
  }

  void updateLiked(Song song, bool liked) {
    final changed = liked ? _like(song) : _liked.remove(song.id.toInt());
    if (changed) notifyListeners();
  }

  int get likedCount => _liked.length;

  /// 没登录时收藏不了。登录状态变化时本对象也会通知。
  bool get canLike => _auth.loggedIn;

  bool isPending(Song s) => _pending.contains(s.id.toInt());

  /// 登录状态每变一次加一，之前发出的红心请求回来时不再算数。
  int _authGeneration = 0;

  void _onAuthChanged() {
    _authGeneration++;
    _liked = {};
    _loadingPlaylists = null;
    notifyListeners();
    if (_auth.loggedIn) unawaited(refreshLiked());
  }

  Future<void> refreshLiked() async {
    final generation = _authGeneration;
    try {
      final ids = await api.getLikedSongIds();
      if (generation != _authGeneration) return;
      _liked = ids.map((e) => e.toInt()).toSet();
      notifyListeners();
      if (!_likedLoaded.isClosed) _likedLoaded.add(null);
    } catch (_) {
      // 拿不到红心列表只影响图标显示，点击时会照常提交
    }
  }

  /// 切换红心，返回新状态；失败时抛出 ApiError，状态保持不变。
  Future<bool> toggleLike(Song s) async {
    final id = s.id.toInt();
    if (_pending.contains(id)) return isLiked(s);
    final liked = !_liked.contains(id);
    _pending.add(id);
    notifyListeners();
    try {
      await api.setSongLiked(songId: s.id, liked: liked);
      _setLiked(s, liked);
      return liked;
    } finally {
      _pending.remove(id);
      notifyListeners();
    }
  }

  Future<List<MyPlaylist>> myPlaylists() => api.getMyPlaylists();

  /// 歌单列表（名字、歌曲数）每次被改动后加一，列表页用它作 key 重新加载。
  int get playlistsVersion => _playlistsVersion;
  int _playlistsVersion = 0;

  /// 改动前发出的请求拿到的是旧列表，改动后不再共用。
  void _playlistsChanged() {
    _loadingPlaylists = null;
    _playlistsVersion++;
    notifyListeners();
  }

  Future<List<PlaylistBrief>>? _loadingPlaylists;

  /// 侧栏和“我的”同时要歌单列表时共用一次请求。
  Future<List<PlaylistBrief>> userPlaylists() {
    if (_loadingPlaylists case final f?) return f;
    late final Future<List<PlaylistBrief>> f;
    f = api.getUserPlaylists().whenComplete(() {
      if (identical(_loadingPlaylists, f)) _loadingPlaylists = null;
    });
    return _loadingPlaylists = f;
  }

  Future<MyPlaylist> createPlaylist(String name) async {
    final playlist = await api.createPlaylist(name: name);
    _playlistsChanged();
    return playlist;
  }

  Future<void> addToPlaylist(MyPlaylist p, Song s) async {
    await api.addSongToPlaylist(dirId: p.dirId, songId: s.id);
    if (isLikedPlaylist(p)) _setLiked(s, true);
    _playlistsChanged();
  }

  Future<void> removeFromPlaylist(MyPlaylist p, Song s) async {
    await api.removeSongFromPlaylist(dirId: p.dirId, songId: s.id);
    if (isLikedPlaylist(p)) _setLiked(s, false);
    _playlistsChanged();
  }

  Future<void> renamePlaylist(MyPlaylist p, String name) async {
    await api.renamePlaylist(dirId: p.dirId, name: name);
    _playlistsChanged();
  }

  Future<void> deletePlaylist(MyPlaylist p) async {
    await api.deletePlaylist(dirId: p.dirId);
    _playlistsChanged();
  }

  /// 歌单 id（tid）属于自己时返回对应歌单，用来决定能不能删歌；没登录或不是自己的返回 null。
  Future<MyPlaylist?> ownPlaylist(String id) async {
    if (!_auth.loggedIn) return null;
    try {
      return (await api.getMyPlaylists())
          .where((p) => p.tid.toString() == id)
          .firstOrNull;
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    _songLiked.close();
    _likeChanged.close();
    _likedLoaded.close();
    super.dispose();
  }
}
