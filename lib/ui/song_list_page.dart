import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../data/data_ext.dart';
import '../l10n/app_localizations.dart';
import '../library/library_controller.dart';
import '../player/player_controller.dart';
import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';
import 'comments_page.dart';
import 'download_actions.dart';
import 'keyed_route.dart';
import 'glass.dart';
import 'locate_current.dart';
import 'playlist_actions.dart';
import 'smooth_scroll.dart';
import 'song_actions.dart';
import 'song_select_page.dart';
import 'song_tile.dart';
import 'user_page.dart';
import 'widgets.dart';

/// period 只有榜单有，用来显示“更新于 …”。owned 是自己的歌单时才有，可以删歌。
/// favId 是别人的歌单时才有，可以收藏。
typedef ListData = ({
  String title,
  String cover,
  String creator,
  String creatorAvatar,
  String creatorEuin,
  String? favId,
  String period,
  String description,
  List<Song> songs,
  MyPlaylist? owned,
});

const _playlistKey = 'playlist:';

/// [route] 是 [SongListPage.playlist] 打开的歌单页时返回歌单 id。
String? playlistId(Route<dynamic>? route) {
  final name = route?.settings.name;
  return name != null && name.startsWith(_playlistKey)
      ? name.substring(_playlistKey.length)
      : null;
}

/// 歌单详情 / 榜单详情共用的页面。
class SongListPage extends StatelessWidget {
  const SongListPage({
    super.key,
    required this.title,
    required this.load,
    this.ranked = false,
    this.searchable = false,
    this.downloadable = false,
  });

  final String title;
  final Future<ListData> Function() load;

  /// 显示名次。
  final bool ranked;

  /// 头部有搜索钮，点开后顶栏变成搜索框，按歌名、歌手筛选。
  final bool searchable;

  /// 头部有「全部下载」，歌单（含我喜欢）才有。
  final bool downloadable;

  /// Windows 首次进入歌单页前预热内容区的 Skia 绘制变体（头部渐变/模糊、音质描边标签、封面圆角淡入）。
  static Future<void> warmUp() async {
    final pixelRatio =
        ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
    // 256px 样本图缩绘到 48px 会触发 FilterQuality.medium 的 mipmap 采样路径，与歌单列表封面一致
    const sampleExtent = 256;
    final sampleRec = ui.PictureRecorder();
    Canvas(sampleRec).drawRect(
      Rect.fromLTWH(0, 0, sampleExtent.toDouble(), sampleExtent.toDouble()),
      Paint()..color = const Color(0xFF404040),
    );
    final samplePic = sampleRec.endRecording();
    final sampleImg = samplePic.toImageSync(sampleExtent, sampleExtent);
    samplePic.dispose();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(pixelRatio);
    final badge = BoxDecoration(
      border: Border.all(color: const Color(0x999A9A9A)),
      borderRadius: BorderRadius.circular(4),
    ).createBoxPainter();
    final gradient = const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0, 1],
        colors: [Color(0x59000000), Colors.black],
      ),
    ).createBoxPainter();
    try {
      const src = Rect.fromLTWH(0, 0, 256, 256);
      const heroRect = Rect.fromLTWH(0, 0, 128, 128);
      canvas.save();
      canvas.clipRect(heroRect);
      canvas.saveLayer(
        heroRect,
        Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
      );
      canvas.drawImageRect(
        sampleImg,
        src,
        heroRect,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = const Color(0x80FFFFFF),
      );
      canvas.restore();
      canvas.restore();
      gradient.paint(
        canvas,
        Offset.zero,
        const ImageConfiguration(size: Size(128, 128)),
      );
      badge.paint(
        canvas,
        const Offset(8, 8),
        const ImageConfiguration(size: Size(24, 14)),
      );
      // 列表封面（48px、圆角 8）淡入与静止态的 FilterQuality.medium + ClipRRect 路径
      const tileRect = Rect.fromLTWH(8, 32, 48, 48);
      for (final color in [const Color(0x80FFFFFF), const Color(0xFFFFFFFF)]) {
        canvas.save();
        canvas.clipRRect(
          RRect.fromRectAndRadius(tileRect, const Radius.circular(8)),
        );
        canvas.drawImageRect(
          sampleImg,
          src,
          tileRect,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..color = color,
        );
        canvas.restore();
      }
    } finally {
      badge.dispose();
      gradient.dispose();
      sampleImg.dispose();
    }
    final picture = recorder.endRecording();
    try {
      final extent = (128 * pixelRatio).ceil();
      final image = picture.toImageSync(extent, extent);
      try {
        await image.toByteData();
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  static Route<void> playlist(String id, String title, {bool rise = false}) =>
      keyedPage(
        '$_playlistKey$id',
        rise: rise,
        (context) => SongListPage(
          title: title,
          searchable: true,
          downloadable: true,
          load: () async {
            final mine = context.read<LibraryController>().ownPlaylist(id);
            final d = await api.getPlaylistDetail(id: id);
            final owned = await mine;
            final liked = owned != null && isLikedPlaylist(owned);
            return (
              title: d.title,
              // “我喜欢”自带的封面是一张固定的红心图，铺满头部不好看，换成第一首歌的封面
              cover: liked && d.songs.isNotEmpty
                  ? d.songs.first.coverUrl
                  : d.coverUrl,
              creator: liked ? '' : d.creator,
              creatorAvatar: liked ? '' : d.creatorAvatar,
              creatorEuin: liked ? '' : d.creatorEuin,
              favId: owned == null ? id : null,
              period: '',
              description: d.description,
              songs: d.songs,
              owned: owned,
            );
          },
        ),
      );

  /// 已经拿到的歌曲列表，比如推荐页某个区块的“查看全部”。
  static Route<void> songs(String title, List<Song> songs) => MaterialPageRoute(
    builder: (_) => SongListPage(
      title: title,
      load: () async => (
        title: title,
        cover: songs.isEmpty ? '' : songs.first.coverUrl,
        creator: '',
        creatorAvatar: '',
        creatorEuin: '',
        favId: null,
        period: '',
        description: '',
        songs: songs,
        owned: null,
      ),
    ),
  );

  /// 当前歌曲的相似推荐，加载与重试复用歌曲列表页。
  static Route<void> similar(Song song, String title) => keyedPage(
    'similar:${song.mid}',
    (_) => SongListPage(
      title: title,
      load: () async => (
        title: title,
        cover: song.coverUrl,
        creator: '',
        creatorAvatar: '',
        creatorEuin: '',
        favId: null,
        period: '',
        description: '',
        songs: await api.getSimilarSongs(songId: song.id),
        owned: null,
      ),
    ),
  );

  static Route<void> toplist(int topId, String period, String title) =>
      MaterialPageRoute(
        builder: (_) => SongListPage(
          title: title,
          ranked: true,
          load: () async {
            final d = await api.getToplistDetail(topId: topId, period: period);
            return (
              title: d.title,
              cover: d.coverUrl,
              creator: '',
              creatorAvatar: '',
              creatorEuin: '',
              favId: null,
              period: d.period,
              description: d.description,
              songs: d.songs,
              owned: null,
            );
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    // 标题放在下面的大封面头部里，左上角只浮一颗返回钮
    return GlassBackScaffold(
      body: AsyncView<ListData>(
        load: load,
        builder: (context, d) => _Body(
          d,
          ranked: ranked,
          searchable: searchable,
          downloadable: downloadable,
        ),
      ),
    );
  }
}

class _Body extends StatefulWidget {
  const _Body(
    this.d, {
    required this.ranked,
    required this.searchable,
    required this.downloadable,
  });

  final ListData d;
  final bool ranked;
  final bool searchable;
  final bool downloadable;

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> with TickerProviderStateMixin {
  static const _heroHeight = 300.0;
  static const _barHeight = 56.0;

  /// 删歌成功后从这里去掉，不用重新加载整个歌单。
  late final List<Song> _songs = List.of(widget.d.songs);

  /// 改名后就地更新，不重新加载。
  late MyPlaylist? _owned = widget.d.owned;
  late String _title = widget.d.title;

  /// 只有“我喜欢”才监听：在哪里取消了红心，这里就把那首收起拿掉；新加的红心插到最前面。
  LibraryController? _library;
  StreamSubscription<Song>? _likedSub;

  /// 见过是红心的歌。红心列表还没拉到时全都不算喜欢，只有从喜欢变成不喜欢才拿掉。
  final _seenLiked = <int>{};

  /// 正在收起或展开的行；收起的收完才从 [_songs] 里去掉。
  final _sizing = Map<Song, CurvedAnimation>.identity();

  /// 收起 / 展开时用的行高，开始前从定高列表里取。
  double? _extent;

  @override
  void initState() {
    super.initState();
    final owned = _owned;
    if (owned != null && isLikedPlaylist(owned)) {
      final library = _library = context.read<LibraryController>()
        ..addListener(_onLikedChanged);
      _likedSub = library.songLiked.listen(_onSongLiked);
      _onLikedChanged();
    }
  }

  void _onSongLiked(Song song) {
    final id = song.id.toInt();
    _seenLiked.add(id);
    final existing = _songs.where((s) => s.id.toInt() == id).firstOrNull;
    if (existing == null) {
      _enter(song);
      return;
    }
    // 收起途中又点了喜欢：原地展开回来
    if (_sizing.containsKey(existing)) _animate(existing, out: false);
  }

  void _onLikedChanged() {
    final library = _library!;
    // 退出登录时红心列表清空，不算取消喜欢
    if (!library.canLike) return;
    final gone = <Song>[];
    for (final s in _songs) {
      final id = s.id.toInt();
      if (library.isLiked(s)) {
        _seenLiked.add(id);
      } else if (_seenLiked.remove(id)) {
        gone.add(s);
      }
    }
    if (gone.isNotEmpty) _leave(gone);
  }

  /// 拿到定高列表的行高才能做收起 / 展开动画；列表还没排出来时返回 false。
  bool _measure() {
    if (_sizing.isEmpty) {
      final list = _listKey.currentContext?.findRenderObject();
      _extent = list is RenderSliverFixedExtentBoxAdaptor
          ? list.itemExtent
          : null;
    }
    return _extent != null;
  }

  CurvedAnimation _sizeAnimation(double value) => CurvedAnimation(
    parent: AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: value,
    ),
    curve: Curves.easeInOutCubic,
  );

  /// 新加的红心从最前面展开淡入，下面的行跟着往下移。
  void _enter(Song song) {
    if (!_measure()) {
      setState(() => _songs.insert(0, song));
      return;
    }
    setState(() {
      _songs.insert(0, song);
      _sizing[song] = _sizeAnimation(0);
      _animate(song, out: false);
    });
  }

  /// 淡出并收起高度，下面的行跟着往上移，和下载页删歌一样。
  void _leave(List<Song> songs) {
    if (!_measure()) {
      setState(() => _songs.removeWhere(songs.contains));
      return;
    }
    setState(() {
      for (final s in songs) {
        _sizing[s] ??= _sizeAnimation(1);
        _animate(s, out: true);
      }
    });
  }

  /// 收起或展开回来；中途换方向时上一次的回调不会再触发。
  void _animate(Song s, {required bool out}) {
    final a = _sizing[s]!;
    final c = a.parent as AnimationController;
    (out ? c.reverse() : c.forward()).then((_) {
      if (!mounted) return;
      setState(() {
        if (out) _songs.remove(s);
        _sizing.remove(s);
      });
      a.dispose();
      c.dispose();
    });
  }

  Future<void> _remove(Song song) async {
    if (await removeFromPlaylist(context, _owned!, song) && mounted) {
      setState(() => _songs.remove(song));
    }
  }

  Future<void> _edit() async {
    final owned = _owned!;
    switch (await showPlaylistActions(context, owned)) {
      case PlaylistRenamed(:final name):
        if (!mounted) return;
        setState(() {
          _title = name;
          _owned = MyPlaylist(
            dirId: owned.dirId,
            tid: owned.tid,
            name: name,
            coverUrl: owned.coverUrl,
            songCount: owned.songCount,
          );
        });
      case PlaylistDeleted():
        if (mounted) Navigator.of(context).pop();
      case null:
    }
  }

  final _query = TextEditingController();
  final _scroll = SmoothScrollController();
  final _listKey = GlobalKey();

  final _focus = FocusNode();

  /// 搜索时大封面收成顶栏、按钮行收起，标题淡出、搜索框淡入。
  bool _searching = false;
  late final _searchAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  late final _searchCurve = CurvedAnimation(
    parent: _searchAnim,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInOutCubic,
  );

  @override
  void dispose() {
    _library?.removeListener(_onLikedChanged);
    _likedSub?.cancel();
    for (final a in _sizing.values) {
      a.dispose();
      (a.parent as AnimationController).dispose();
    }
    _query.dispose();
    _scroll.dispose();
    _focus.dispose();
    _searchCurve.dispose();
    _searchAnim.dispose();
    super.dispose();
  }

  void _search(bool on) {
    if (on == _searching) return;
    setState(() {
      _searching = on;
      if (!on) _query.clear();
    });
    if (on) {
      // 列表回到顶上，封面和按钮行一起收起来，看到的就是筛选结果的开头
      if (_scroll.hasClients && _scroll.offset > 0) {
        _scroll.animateTo(
          0,
          duration: _searchAnim.duration!,
          curve: Curves.easeOutCubic,
        );
      }
      _searchAnim.forward();
      _focus.requestFocus();
    } else {
      _focus.unfocus();
      _searchAnim.reverse();
    }
  }

  /// 按歌名或歌手筛选，不区分大小写。点歌时只播筛出来的这些。
  List<Song> get _shown {
    final q = _query.text.trim().toLowerCase();
    if (q.isEmpty) return _songs;
    return [
      for (final s in _songs)
        if (s.name.toLowerCase().contains(q) ||
            s.singers.any((e) => e.name.toLowerCase().contains(q)))
          s,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final d = widget.d;
    final top = MediaQuery.paddingOf(context).top;
    final shown = _searching ? _shown : _songs;
    final filtered = _searching && _query.text.trim().isNotEmpty;
    final onEdit = canEditPlaylist(_owned) ? _edit : null;
    Widget row(int i) {
      final song = shown[i];
      return LocateHighlight(
        index: i,
        child: SongTile(
          songs: shown,
          index: i,
          // 筛选后仍显示原来的名次
          rank: widget.ranked ? _songs.indexOf(song) + 1 : null,
          // “我喜欢”里不给删，取消喜欢就行
          onRemove: onEdit != null ? () => _remove(song) : null,
          liked: _library != null,
        ),
      );
    }

    return PopScope(
      // 搜索时返回先退出搜索
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _search(false);
      },
      child: LocateCurrentSong(
        controller: _scroll,
        listKey: _listKey,
        songs: shown,
        child: CustomScrollView(
          controller: _scroll,
          // 拖动列表时收起键盘
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            // 只有头部跟着动画每帧重建，下面的列表不动
            AnimatedBuilder(
              animation: _searchCurve,
              builder: (context, _) => SliverPersistentHeader(
                pinned: true,
                delegate: _Hero(
                  d: d,
                  title: _title,
                  meta: _meta(l, d),
                  top: top,
                  maxHeight: top + _heroHeight,
                  minHeight: top + _barHeight,
                  search: _searchCurve.value,
                  searchBar: _searchAnim.isDismissed
                      ? null
                      : IgnorePointer(
                          ignoring: !_searching,
                          child: _SearchBar(
                            _query,
                            focusNode: _focus,
                            onChanged: () => setState(() {}),
                            onCancel: () => _search(false),
                          ),
                        ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizeTransition(
                sizeFactor: ReverseAnimation(_searchCurve),
                alignment: Alignment.topCenter,
                child: FadeTransition(
                  opacity: ReverseAnimation(_searchCurve),
                  child: _Actions(
                    songs: _songs,
                    d: d,
                    description: d.description
                        .replaceAll(RegExp(r'<[^>]+>'), '')
                        .trim(),
                    onSearch: widget.searchable ? () => _search(true) : null,
                    onEdit: onEdit,
                    liked: _library != null,
                    downloadable: widget.downloadable,
                  ),
                ),
              ),
            ),
            if (filtered && shown.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 16, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.filterFound(shown.length),
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: () =>
                            context.read<PlayerController>().playList(
                              shown,
                              0,
                              picked: false,
                              liked: _library != null,
                            ),
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: Text(l.playFiltered(shown.length)),
                      ),
                    ],
                  ),
                ),
              ),
            if (shown.isEmpty && filtered)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(child: Text(l.searchNoResults)),
                ),
              )
            // 每行一样高，定位按钮才能直接算出某一首的位置；样板行拿第一首排，空歌单不放
            else if (shown.isNotEmpty && _sizing.isEmpty)
              SliverPrototypeExtentList.builder(
                key: _listKey,
                prototypeItem: SongTile(
                  songs: shown,
                  index: 0,
                  rank: widget.ranked ? 1 : null,
                ),
                itemCount: shown.length,
                itemBuilder: (context, i) => row(i),
              )
            // 收起 / 展开途中行高不一样，暂时换成变高列表，完了换回来
            else if (shown.isNotEmpty)
              AnimatedBuilder(
                animation: Listenable.merge(_sizing.values.toList()),
                builder: (context, _) => SliverVariedExtentList.builder(
                  key: _listKey,
                  itemCount: shown.length,
                  itemExtentBuilder: (i, _) => i < shown.length
                      ? _extent! * (_sizing[shown[i]]?.value ?? 1)
                      : null,
                  itemBuilder: (context, i) {
                    final a = _sizing[shown[i]];
                    if (a == null) return row(i);
                    return IgnorePointer(
                      child: SizeTransition(
                        sizeFactor: a,
                        alignment: Alignment.topCenter,
                        child: FadeTransition(opacity: a, child: row(i)),
                      ),
                    );
                  },
                ),
              ),
            const SliverToBoxAdapter(child: BottomSpacer()),
          ],
        ),
      ),
    );
  }

  String _meta(AppLocalizations l, ListData d) {
    final secs = _songs.fold<int>(0, (sum, s) => sum + s.durationSecs);
    final hours = secs ~/ 3600;
    final minutes = secs % 3600 ~/ 60;
    return [
      // 能打开主页的作者单独放在按钮上方那一行
      if (d.creatorEuin.isEmpty) d.creator,
      l.songCount(_songs.length),
      if (secs > 0)
        hours > 0
            ? l.durationHoursMinutes(hours, minutes)
            : l.durationMinutes(minutes),
      if (d.period.isNotEmpty) l.updatedAt(d.period),
    ].where((s) => s.isNotEmpty).join(' · ');
  }
}

/// 封面铺满顶部，标题压在左下角；往上滚收成一条只有标题的顶栏。
/// Windows 上背景是模糊的封面，左下角放圆角方形封面，标题在它右边。
/// 搜索时（[search] 从 0 到 1）整个头部也收成顶栏，标题换成 [searchBar]。
class _Hero extends SliverPersistentHeaderDelegate {
  static const _coverSize = 180.0;

  _Hero({
    required this.d,
    required this.title,
    required this.meta,
    required this.top,
    required this.maxHeight,
    required this.minHeight,
    required this.search,
    required this.searchBar,
  });

  final ListData d;
  final String title;
  final String meta;
  final double top;
  final double maxHeight;
  final double minHeight;
  final double search;
  final Widget? searchBar;

  @override
  double get maxExtent => maxHeight + (minHeight - maxHeight) * search;

  @override
  double get minExtent => minHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final scheme = Theme.of(context).colorScheme;
    // 按实际剩下的高度算收起了多少，滚动和搜索两种收法表现一致
    final height = max(minHeight, maxExtent - shrinkOffset);
    final t = ((maxHeight - height) / (maxHeight - minHeight)).clamp(0.0, 1.0);
    final bar = searchBar;
    final desktop = Platform.isWindows;
    // 有返回钮时收起后的标题和搜索框从它右边开始
    final left = GlassBackScaffold.showsBack(context) ? 72.0 : 20.0;
    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.w900,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          meta,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
        ),
      ],
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        // 底边常落在半个像素上，封面和渐变各盖一部分会漏出一条亮线；底边反正是纯背景色，封面不画到底
        Positioned.fill(
          bottom: 2,
          child: desktop ? BlurredCover(d.cover) : Cover(d.cover, radius: 0),
        ),
        // 底部压暗好放字；收起时整张盖住
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: desktop ? const [0, 1] : const [0.4, 1],
              colors: [
                scheme.surface.withValues(alpha: desktop ? 0.35 + 0.65 * t : t),
                scheme.surface,
              ],
            ),
          ),
        ),
        Positioned(
          left: desktop ? 24 : 20,
          right: 20,
          bottom: desktop ? 16 : 4,
          child: Opacity(
            opacity: (1 - t * 2).clamp(0.0, 1.0),
            child: desktop
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 24,
                              offset: Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Cover(
                          d.cover,
                          size: _coverSize,
                          radius: 12,
                          cacheWidth: 400,
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(child: info),
                    ],
                  )
                : info,
          ),
        ),
        Positioned(
          left: left,
          right: 20,
          top: top,
          height: minHeight - top,
          child: Opacity(
            // 只有往上滚收起时显示；搜索时让给搜索框
            opacity: (((t - 0.6) / 0.4).clamp(0.0, 1.0) * (1 - search * 2))
                .clamp(0.0, 1.0),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
        if (bar != null)
          Positioned(
            left: left,
            right: 8,
            top: top,
            height: minHeight - top,
            child: Opacity(
              opacity: ((search - 0.3) / 0.7).clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(24 * (1 - search), 0),
                child: bar,
              ),
            ),
          ),
      ],
    );
  }

  @override
  bool shouldRebuild(_Hero old) =>
      old.d != d ||
      old.title != title ||
      old.meta != meta ||
      old.top != top ||
      old.maxHeight != maxHeight ||
      old.minHeight != minHeight ||
      old.search != search ||
      old.searchBar != searchBar;
}

/// 简介一行（点开看全文），下面左边是搜索、更多，右边是随机和柠檬绿的大播放钮。
class _Actions extends StatefulWidget {
  const _Actions({
    required this.songs,
    required this.d,
    required this.description,
    this.onSearch,
    this.onEdit,
    this.liked = false,
    this.downloadable = false,
  });

  final List<Song> songs;
  final ListData d;
  final String description;
  final VoidCallback? onSearch;

  /// 自己的歌单（“我喜欢”除外）才有：改名、删除。
  final VoidCallback? onEdit;

  /// 是“我喜欢”：多选里的红心按钮变成取消喜欢。
  final bool liked;

  final bool downloadable;

  @override
  State<_Actions> createState() => _ActionsState();
}

class _ActionsState extends State<_Actions> {
  bool _expanded = false;

  /// 是否已收藏；没登录、查询失败或还没查到时为 null，不显示收藏钮。
  bool? _faved;

  @override
  void initState() {
    super.initState();
    final id = widget.d.favId;
    if (id != null &&
        int.tryParse(id) != null &&
        context.read<AuthController>().loggedIn) {
      context.read<LibraryController>().isPlaylistFaved(id).then((v) {
        if (mounted) setState(() => _faved = v);
      }, onError: (_) {});
    }
  }

  Future<void> _toggleFav() async {
    final value = !_faved!;
    setState(() => _faved = value);
    if (!await setPlaylistFaved(context, widget.d.favId!, value) && mounted) {
      setState(() => _faved = !value);
    }
  }

  void _shuffle() {
    final songs = widget.songs;
    final p = context.read<PlayerController>();
    p.setMode(PlayMode.shuffle);
    p.playList(songs, null, liked: widget.liked);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final songs = widget.songs;
    final d = widget.d;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (d.creatorEuin.isNotEmpty)
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () =>
                  openPage(context, UserPage.route(d.creatorEuin, d.creator)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Cover(d.creatorAvatar, size: 24, radius: 12),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        d.creator,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          if (widget.description.isNotEmpty)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  alignment: Alignment.topCenter,
                  child: Text(
                    widget.description,
                    maxLines: _expanded ? null : 1,
                    overflow: _expanded ? null : TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              if (widget.onSearch != null)
                IconButton(
                  tooltip: l.filterSongsHint,
                  onPressed: widget.onSearch,
                  icon: const Icon(Icons.search_rounded),
                ),
              if (widget.onEdit != null)
                IconButton(
                  tooltip: l.more,
                  onPressed: widget.onEdit,
                  icon: const Icon(Icons.more_horiz_rounded),
                ),
              if (_faved case final faved?)
                IconButton(
                  tooltip: faved ? l.unfavPlaylist : l.favPlaylist,
                  onPressed: _toggleFav,
                  icon: Icon(
                    faved
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                  ),
                ),
              if (playlistId(ModalRoute.of(context)) case final id?
                  when !widget.liked && int.tryParse(id) != null)
                IconButton(
                  tooltip: l.comments,
                  onPressed: () => Navigator.of(context).push(
                    CommentsPage.playlist(
                      int.parse(id),
                      widget.d.title,
                      widget.d.creator,
                      widget.d.cover,
                    ),
                  ),
                  icon: const Icon(Icons.comment_outlined),
                ),
              IconButton(
                tooltip: l.multiSelect,
                onPressed: songs.isEmpty
                    ? null
                    : () => Navigator.of(
                        context,
                      ).push(SongSelectPage.route(songs, unlike: widget.liked)),
                icon: const Icon(Icons.checklist_rounded),
              ),
              if (widget.downloadable)
                IconButton(
                  tooltip: l.downloadAll,
                  onPressed: songs.isEmpty
                      ? null
                      : () => downloadSongs(context, songs),
                  icon: const Icon(Icons.download_rounded),
                ),
              const Spacer(),
              IconButton(
                tooltip: l.shufflePlay,
                onPressed: songs.isEmpty ? null : _shuffle,
                icon: const Icon(Icons.shuffle_rounded),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: l.playAll(songs.length),
                style: IconButton.styleFrom(
                  fixedSize: const Size(56, 56),
                  backgroundColor: scheme.primaryContainer,
                  foregroundColor: scheme.onPrimaryContainer,
                  disabledBackgroundColor: scheme.surfaceContainerHigh,
                ),
                onPressed: songs.isEmpty
                    ? null
                    : () => context.read<PlayerController>().playList(
                        songs,
                        0,
                        picked: false,
                        liked: widget.liked,
                      ),
                icon: const Icon(Icons.play_arrow_rounded, size: 32),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 搜索时顶栏里的搜索框和“取消”，左边让出玻璃返回钮的位置（由 [_Hero] 摆放）。
class _SearchBar extends StatelessWidget {
  const _SearchBar(
    this.controller, {
    required this.focusNode,
    required this.onChanged,
    required this.onCancel,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onChanged;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 44,
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                textInputAction: TextInputAction.search,
                onChanged: (_) => onChanged(),
                style: const TextStyle(fontSize: 15),
                decoration: InputDecoration(
                  hintText: l.filterSongsHint,
                  filled: true,
                  fillColor: scheme.surfaceContainerHigh,
                  contentPadding: EdgeInsets.zero,
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                  suffixIcon: controller.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            controller.clear();
                            onChanged();
                          },
                        ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: scheme.onSurface),
            onPressed: onCancel,
            child: Text(l.cancel),
          ),
        ],
      ),
    );
  }
}
