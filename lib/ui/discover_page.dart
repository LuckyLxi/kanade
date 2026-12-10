import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../data/data_ext.dart';
import '../l10n/l10n_ext.dart';
import '../player/player_controller.dart';
import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';
import 'feed_column.dart';
import 'foryou_settings_page.dart';
import 'glass.dart';
import 'home_shell.dart';
import 'keyed_route.dart';
import 'playlist_actions.dart';
import 'ring_refresh.dart';
import 'sliding_segments.dart';
import 'smooth_scroll.dart';
import 'song_list_page.dart';
import 'toast.dart';
import 'song_tile.dart';
import 'widgets.dart';

/// 发现页：顶上固定一条滑块切换“推荐”和“排行榜”，也可以左右滑。
class DiscoverPage extends StatefulWidget {
  const DiscoverPage({super.key});

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  final _pages = PageController();

  /// 推荐页内容，顶部刷新键通过它整页刷新。
  final _recommend = GlobalKey<_RecommendBodyState>();

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    // 侧栏里有排行榜，不再切换；Windows 的整页刷新键放到第一个标题右边
    if (HomeShell.isWide(context)) {
      return Scaffold(
        body: Padding(
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: _RecommendTab(
              bodyKey: _recommend,
              pageRefresh: Platform.isWindows,
            ),
          ),
        ),
      );
    }
    // 不要大标题：底部导航已经说明了在哪一页
    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              MediaQuery.paddingOf(context).top + 8,
              16,
              4,
            ),
            child: ListenableBuilder(
              listenable: _pages,
              builder: (context, _) {
                final at = _pages.hasClients ? (_pages.page ?? 0).round() : 0;
                void go(int i) => _pages.animateToPage(
                  i,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                );
                return Row(
                  children: [
                    Flexible(
                      child: SlidingSegments(
                        labels: [l.discoverRecommend, l.discoverToplists],
                        selected: at,
                        onSelect: go,
                        expand: false,
                      ),
                    ),
                    // Windows 上鼠标拉不动下拉刷新，改在这里放刷新键；只在推荐页显示，占位不变免得这排跳动
                    if (Platform.isWindows) ...[
                      const SizedBox(width: 8),
                      Visibility.maintain(
                        visible: at == 0,
                        child: Container(
                          width: 38,
                          height: 38,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHigh,
                            shape: BoxShape.circle,
                          ),
                          child: RefreshIconButton(
                            () =>
                                _recommend.currentState?.refresh() ??
                                Future.value(),
                            shortcut: at == 0
                                ? const SingleActivator(LogicalKeyboardKey.f5)
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          Expanded(
            // 胶囊那排已经让开了状态栏
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: PageView(
                controller: _pages,
                children: [
                  _KeepAlive(_RecommendTab(bodyKey: _recommend)),
                  const _KeepAlive(_ToplistTab()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 滑到另一页时不销毁，回来还在原来的滚动位置，也不用重新加载。
class _KeepAlive extends StatefulWidget {
  const _KeepAlive(this.child);

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _RecommendTab extends StatelessWidget {
  const _RecommendTab({required this.bodyKey, this.pageRefresh = false});

  final GlobalKey<_RecommendBodyState> bodyKey;

  /// 第一个标题右边放整页刷新键（按 F5 也行）。
  final bool pageRefresh;

  @override
  Widget build(BuildContext context) => AsyncView<RecommendFeed>(
    load: api.getRecommendFeed,
    builder: (context, data) =>
        _RecommendBody(key: bodyKey, data: data, pageRefresh: pageRefresh),
  );
}

/// 推荐页已经加载出来的内容。整页刷新（Android 下拉、Windows 顶部刷新键）和单栏刷新期间旧内容留在原处，
/// 取到新的再换；失败时弹提示，内容不变。
class _RecommendBody extends StatefulWidget {
  const _RecommendBody({
    super.key,
    required this.data,
    required this.pageRefresh,
  });

  final RecommendFeed data;
  final bool pageRefresh;

  @override
  State<_RecommendBody> createState() => _RecommendBodyState();
}

class _RecommendBodyState extends State<_RecommendBody> {
  /// 每个歌曲区块在首页只露出几首，其余点“查看全部”。
  static const _previewSongs = 6;

  late var _feed = widget.data;
  late var _sections = widget.data.sections;

  // 电台卡会随 radioAt 换到别的排，靠 key 带着状态过去，免得重新预取换掉正显示的那首
  final _radioKey = GlobalKey();

  /// 整页刷新一次加一，专属乐流跟着从头加载。
  var _generation = 0;

  @override
  void initState() {
    super.initState();
    // 改了自定义推荐页后，最上面那排卡片要重新取
    foryouSaved.addListener(_onForyouSaved);
  }

  @override
  void dispose() {
    foryouSaved.removeListener(_onForyouSaved);
    super.dispose();
  }

  void _onForyouSaved() => refresh();

  /// 失败时弹提示并返回 false。
  Future<bool> refresh() async {
    final failed = _failedToast();
    try {
      final feed = await api.getRecommendFeed();
      if (!mounted) return false;
      setState(() {
        _feed = feed;
        _sections = feed.sections;
        _generation++;
      });
      return true;
    } catch (e) {
      failed(e);
      return false;
    }
  }

  Future<void> _refreshSection(RecommendSection old) async {
    final failed = _failedToast();
    try {
      final fresh = await api.refreshRecommendSection(refresh: old.refresh);
      // 等待期间整页刷新过的话，旧栏目已经不在了
      final i = _sections.indexOf(old);
      if (mounted && i >= 0) {
        setState(() => _sections = [..._sections]..[i] = fresh);
      }
    } catch (e) {
      failed(e);
    }
  }

  void Function(Object) _failedToast() {
    final l = AppLocalizations.of(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    return (e) => Toast.show(
      overlay,
      l.loadFailed(errorText(l, e)),
      kind: ToastKind.error,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    // 电台卡排在第一排歌单（每日30首那排）的最前面；没有歌单时单独一排
    final radioAt = _sections.indexWhere((s) => s.playlists.isNotEmpty);
    final radio = _RadioCards(_feed, key: _radioKey);
    final hasRadio = _RadioCards.shows(
      context.watch<AuthController>().loggedIn,
      _feed,
    );
    return SmoothScroll(
      builder: (context, scroll) {
        final list = CustomScrollView(
          controller: scroll,
          slivers: [
            if (radioAt < 0 && hasRadio)
              _PlaylistRow(const [], leading: radio, featured: true),
            for (final (i, section) in _sections.indexed) ...[
              if (section.playlists.isNotEmpty) ...[
                _Header(
                  section.title.isEmpty
                      ? l.recommendedPlaylists
                      : section.title,
                  // 整页刷新也换掉这一栏，占掉它自己的刷新键
                  onRefresh: i == 0 && widget.pageRefresh
                      ? refresh
                      : _onRefresh(section),
                  refreshShortcut: i == 0 ? _pageShortcut : null,
                  // 页面最顶上那个标题紧贴切换条（宽窗口是标题栏），不用再空一大截
                  top: i == 0 ? 8 : 24,
                ),
                _PlaylistRow(
                  section.playlists,
                  leading: i == radioAt ? radio : null,
                  featured: i == radioAt,
                ),
              ],
              if (section.songs.isNotEmpty)
                ..._songSection(
                  context,
                  section.title.isEmpty ? l.recommendedSongs : section.title,
                  section.songs,
                  // 同一栏的刷新键只放在第一个标题上
                  onRefresh: section.playlists.isNotEmpty
                      ? null
                      : i == 0 && widget.pageRefresh
                      ? refresh
                      : _onRefresh(section),
                  refreshShortcut: i == 0 && section.playlists.isEmpty
                      ? _pageShortcut
                      : null,
                ),
            ],
            FeedColumn(key: ValueKey(_generation)),
            const SliverToBoxAdapter(child: BottomSpacer()),
          ],
        );
        return Platform.isWindows
            ? list
            : RingRefresh(onRefresh: refresh, child: list);
      },
    );
  }

  Future<void> Function()? _onRefresh(RecommendSection section) =>
      section.refresh.isEmpty ? null : () => _refreshSection(section);

  SingleActivator? get _pageShortcut =>
      widget.pageRefresh ? const SingleActivator(LogicalKeyboardKey.f5) : null;

  List<Widget> _songSection(
    BuildContext context,
    String title,
    List<Song> songs, {
    Future<void> Function()? onRefresh,
    SingleActivator? refreshShortcut,
  }) {
    final shown = songs.length > _previewSongs ? _previewSongs : songs.length;
    void viewAll() =>
        Navigator.of(context).push(SongListPage.songs(title, songs));
    return [
      _Header(
        title,
        onMore: songs.length > shown ? viewAll : null,
        onRefresh: onRefresh,
        refreshShortcut: refreshShortcut,
      ),
      // 点某一首时把整个区块作为播放列表
      SliverList.builder(
        itemCount: shown,
        itemBuilder: (_, i) => SongTile(songs: songs, index: i),
      ),
    ];
  }
}

/// 歌单卡宽度，电台卡跟它对齐。
const _cardWidth = 124.0;

/// 推荐页第一排大卡的尺寸。宽窗口（跟外壳一样以 960 为界）矮一些，猜你喜欢改成横卡。
typedef _FeaturedSize = ({
  double height,
  double card,
  double guess,
  double radius,
  bool wide,
});

_FeaturedSize _featuredSize(BuildContext context) {
  // 系统字号放大时卡跟着长高，不然底部的播放键会被挤出去
  final grow = math.max(1.0, MediaQuery.textScalerOf(context).scale(16) / 16);
  return MediaQuery.sizeOf(context).width >= 960
      ? (height: 200 * grow, card: 150, guess: 400, radius: 20, wide: true)
      : (height: 240 * grow, card: 172, guess: 220, radius: 24, wide: false);
}

/// 横向滚动的一排歌单卡片（含“每日30首”等入口），[leading] 排在最前面。
/// [featured] 的那排（推荐页第一排）用名字压在封面上的大卡。
class _PlaylistRow extends StatelessWidget {
  const _PlaylistRow(this.playlists, {this.leading, this.featured = false});

  final List<PlaylistBrief> playlists;
  final Widget? leading;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final size = featured ? _featuredSize(context) : null;
    return SliverToBoxAdapter(
      child: SizedBox(
        height: size?.height ?? 186,
        child: SmoothScroll(
          builder: (context, scroll) => ListView.builder(
            controller: scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: playlists.length + (leading == null ? 0 : 1),
            itemBuilder: (context, i) {
              if (leading != null) {
                if (i == 0) return leading!;
                i--;
              }
              final p = playlists[i];
              final count = p.playCount > BigInt.zero
                  ? '▶ ${formatCount(AppLocalizations.of(context), p.playCount.toInt())}'
                  : null;
              void open() =>
                  openPage(context, SongListPage.playlist(p.id, p.title));
              return Container(
                width: size?.card ?? _cardWidth,
                // leading 自己带右边距
                margin: EdgeInsets.only(left: i == 0 ? 0 : 12),
                child: PlaylistMenuRegion(
                  id: p.id,
                  child: size != null
                      ? _FeaturedCard(
                          size: size,
                          title: p.title,
                          subtitle: count,
                          coverUrl: p.coverUrl,
                          onTap: open,
                        )
                      : PlaylistCard(
                          title: p.title,
                          coverUrl: p.coverUrl,
                          badge: count,
                          onTap: open,
                        ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(
    this.text, {
    this.onMore,
    this.onRefresh,
    this.refreshShortcut,
    this.top = 24,
  });

  final String text;
  final VoidCallback? onMore;
  final Future<void> Function()? onRefresh;
  final SingleActivator? refreshShortcut;
  final double top;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: SectionHeader(
      text,
      onMore: onMore,
      onRefresh: onRefresh,
      refreshShortcut: refreshShortcut,
      padding: EdgeInsets.fromLTRB(16, top, 8, 8),
    ),
  );
}

/// 侧栏打开的排行榜：和发现页里的排行榜内容一样，单独一页。
class ToplistsPage extends StatelessWidget {
  const ToplistsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return GlassBackScaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 有返回钮时左边让出它的位置
          Padding(
            padding: EdgeInsets.fromLTRB(
              GlassBackScaffold.showsBack(context) ? 76 : 16,
              top + 8,
              16,
              8,
            ),
            child: SizedBox(
              height: 44,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  AppLocalizations.of(context).discoverToplists,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: const _ToplistTab(),
            ),
          ),
        ],
      ),
    );
  }
}

/// 排行榜页：第一组（巅峰榜）做成横滑的大卡，露出前三名；其余各组排成封面网格。
class _ToplistTab extends StatelessWidget {
  const _ToplistTab();

  @override
  Widget build(BuildContext context) {
    return AsyncView<List<TopListGroup>>(
      load: api.getToplists,
      builder: (context, groups) => SmoothScroll(
        builder: (context, scroll) => CustomScrollView(
          controller: scroll,
          slivers: [
            for (final (i, g) in groups.indexed)
              if (g.lists.isNotEmpty) ...[
                _Header(g.name),
                if (i == 0)
                  _FeaturedToplists(g.lists)
                else
                  _ToplistGrid(g.lists),
              ],
            const SliverToBoxAdapter(child: BottomSpacer()),
          ],
        ),
      ),
    );
  }
}

void _openToplist(BuildContext context, TopList t) =>
    Navigator.of(context)
        .push(SongListPage.toplist(t.topId, t.period, t.title));

class _FeaturedToplists extends StatelessWidget {
  const _FeaturedToplists(this.lists);

  final List<TopList> lists;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: SizedBox(
      height: 178,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: lists.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) => _FeaturedToplistCard(lists[i]),
      ),
    ),
  );
}

/// 上面封面 + 榜名，下面前三名。
class _FeaturedToplistCard extends StatelessWidget {
  const _FeaturedToplistCard(this.t);

  final TopList t;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 272,
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openToplist(context, t),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Cover(t.coverUrl, size: 64, radius: 12),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        t.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final (i, s) in t.preview.take(3).indexed)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 20,
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: i == 0
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            s,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 一行三个（宽屏多几个）方形封面，下面写榜名。
class _ToplistGrid extends StatelessWidget {
  const _ToplistGrid(this.lists);

  final List<TopList> lists;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    sliver: SliverLayoutBuilder(
      builder: (context, c) {
        const gap = 12.0;
        final cols = ((c.crossAxisExtent + gap) / (140 + gap)).ceil().clamp(
          3,
          8,
        );
        final w = (c.crossAxisExtent - gap * (cols - 1)) / cols;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: gap,
            mainAxisSpacing: 14,
            // 封面 + 间距 + 两行标题
            mainAxisExtent: w + 8 + 36,
          ),
          itemCount: lists.length,
          itemBuilder: (context, i) {
            final t = lists[i];
            return PlaylistCard(
              title: t.title,
              coverUrl: t.coverUrl,
              onTap: () => _openToplist(context, t),
            );
          },
        );
      },
    ),
  );
}

/// 猜你喜欢（需要登录）和刷歌模式（需要推荐页给出起始歌曲）两个电台入口，放在歌单那排最前面。
/// 猜你喜欢先预取一批，长条卡上显示第一首的封面、歌名和歌手，点开就从这批放起；刷歌用入口卡给的封面。
class _RadioCards extends StatefulWidget {
  const _RadioCards(this.feed, {super.key});

  final RecommendFeed feed;

  /// 两张卡至少有一张要显示。
  static bool shows(bool loggedIn, RecommendFeed feed) =>
      loggedIn || feed.radarSeed.isNotEmpty;

  @override
  State<_RadioCards> createState() => _RadioCardsState();
}

class _RadioCardsState extends State<_RadioCards>
    with AutomaticKeepAliveClientMixin {
  // 横排滑远了会回收这张卡，回来时重建就会重新预取，换掉正显示的那首
  @override
  bool get wantKeepAlive => true;

  /// 预取的猜你喜欢下一批；没登录或已经用掉时为 null。
  Future<List<Song>>? _guess;
  List<Song> _guessShown = const [];

  void _prefetchGuess() {
    final f = api.getGuessYouLike();
    _guess = f;
    f.then(
      (songs) {
        if (mounted && _guess == f) setState(() => _guessShown = songs);
      },
      onError: (_) {
        // 预取失败只是没有封面，点击时会再取
      },
    );
  }

  Future<void> _start(RadioSource source, {Future<List<Song>>? first}) async {
    final l = AppLocalizations.of(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    final player = context.read<PlayerController>();
    try {
      final batch = await first?.then<List<Song>?>(
        (s) => s.isEmpty ? null : s,
        onError: (_) => null,
      );
      await player.playRadio(source, first: batch);
    } catch (e) {
      Toast.show(
        overlay,
        l.radioFailed(errorText(l, e)),
        kind: ToastKind.error,
      );
    }
  }

  void _startGuess() {
    final first = _guess;
    // 这批交给播放器了，封面换成下一批
    setState(() => _guessShown = const []);
    _prefetchGuess();
    _start(const RadioSource.guess(), first: first);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l = AppLocalizations.of(context);
    final feed = widget.feed;
    final loggedIn = context.watch<AuthController>().loggedIn;
    if (loggedIn && _guess == null) _prefetchGuess();
    if (!loggedIn && _guess != null) {
      _guess = null;
      _guessShown = const [];
    }
    if (!_RadioCards.shows(loggedIn, feed)) return const SizedBox.shrink();
    final next = _guessShown.firstOrNull;
    final size = _featuredSize(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (loggedIn) ...[
          _GuessCard(size: size, song: next, onTap: _startGuess),
          const SizedBox(width: 12),
        ],
        if (feed.radarSeed.isNotEmpty) ...[
          SizedBox(
            width: size.card,
            child: _FeaturedCard(
              size: size,
              title: l.radioRadar,
              subtitle: l.radioRadarHint,
              coverUrl: feed.radarCover,
              // 每次点击从第 1 批开始，之后续取依次往后翻
              onTap: () => _start(
                RadioSource.radar([
                  for (final id in feed.radarSeed) id.toInt(),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ],
    );
  }
}

/// 第一排的大卡，标题写在顶上，[bottom] 压在封面底部。
class _FeaturedCard extends StatelessWidget {
  const _FeaturedCard({
    required this.size,
    required this.title,
    this.subtitle,
    required this.coverUrl,
    required this.onTap,
    this.bottom,
    this.fullCover = true,
  });

  final _FeaturedSize size;
  final String title;
  final String? subtitle;
  final String coverUrl;
  final VoidCallback onTap;
  final Widget? bottom;

  /// false 时封面铺满整张卡（手机上的猜你喜欢）。
  final bool fullCover;

  @override
  Widget build(BuildContext context) {
    final cacheWidth = (size.height * MediaQuery.devicePixelRatioOf(context))
        .round();
    final bottom = this.bottom;
    return _CardShell(
      size: size,
      onTap: onTap,
      children: [
        if (fullCover)
          // 封面完整放在底部；上面空出的一截接一张上下翻转的重模糊封面，接缝处颜色连得上
          LayoutBuilder(
            builder: (context, c) => Stack(
              children: [
                // 翻转的和原封面上下拼起来一起模糊，清楚封面渐隐的那段底下也有颜色
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: c.maxWidth * 2,
                  child: RepaintBoundary(
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(
                        sigmaX: 30,
                        sigmaY: 30,
                        tileMode: TileMode.clamp,
                      ),
                      child: Column(
                        children: [
                          Expanded(
                            child: Transform.flip(
                              flipY: true,
                              child: Cover(
                                coverUrl,
                                radius: 0,
                                cacheWidth: cacheWidth,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Cover(
                              coverUrl,
                              radius: 0,
                              cacheWidth: cacheWidth,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: c.maxWidth,
                  child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (r) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black],
                      stops: [0, 0.25],
                    ).createShader(r),
                    child: Cover(coverUrl, radius: 0, cacheWidth: cacheWidth),
                  ),
                ),
              ],
            ),
          )
        else ...[
          Cover(coverUrl, radius: 0, cacheWidth: cacheWidth),
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (r) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black, Colors.black, Colors.transparent],
              stops: [0, 0.24, 0.46],
            ).createShader(r),
            child: BlurredCover(
              coverUrl,
              cacheWidth: cacheWidth,
              tileMode: TileMode.clamp,
            ),
          ),
        ],
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black26,
                Colors.transparent,
                Colors.transparent,
                if (bottom != null) Colors.black45 else Colors.transparent,
              ],
              stops: const [0, 0.45, 0.65, 1],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CardTitle(title, subtitle, fontSize: size.wide ? 20 : 24),
              const Spacer(),
              ?bottom,
            ],
          ),
        ),
      ],
    );
  }
}

class _CardShell extends StatelessWidget {
  const _CardShell({
    required this.size,
    required this.onTap,
    required this.children,
  });

  final _FeaturedSize size;
  final VoidCallback onTap;
  final List<Widget> children;

  // InkWell 盖在文字上面而不是包着它，合并后读屏才会把标题当按钮名念
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(size.radius),
      child: SizedBox(
        height: size.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ...children,
            Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onTap),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CardTitle extends StatelessWidget {
  const _CardTitle(
    this.title,
    this.subtitle, {
    this.fontSize = 24,
    this.maxLines = 2,
  });

  final String title;
  final String? subtitle;
  final double fontSize;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            height: 1.15,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 6),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
        ],
      ],
    );
  }
}

/// 只在露出于外层各个滚动区时让里面的动画走；滑出去就停，不再一直出帧。
class _TickWhileVisible extends StatefulWidget {
  const _TickWhileVisible({required this.child});

  final Widget child;

  @override
  State<_TickWhileVisible> createState() => _TickWhileVisibleState();
}

class _TickWhileVisibleState extends State<_TickWhileVisible> {
  final _scrollables = <ScrollableState>[];
  final _listening = <Listenable>[];
  bool _visible = true;
  bool _checkScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 改窗口大小不会滚动，但卡片可能因此露出来或被挡住
    MediaQuery.sizeOf(context);
    _unlisten();
    for (
      var s = Scrollable.maybeOf(context);
      s != null;
      s = s.context.findAncestorStateOfType<ScrollableState>()
    ) {
      _scrollables.add(s);
      // 外层换了 position 时这里收不到通知，controller 会跟到新的 position 上
      final source = s.widget.controller ?? s.position;
      _listening.add(source..addListener(_scheduleCheck));
    }
    _scheduleCheck();
  }

  @override
  void dispose() {
    _unlisten();
    super.dispose();
  }

  void _unlisten() {
    for (final l in _listening) {
      l.removeListener(_scheduleCheck);
    }
    _listening.clear();
    _scrollables.clear();
  }

  // 滚动位置先变、布局后到，等这一帧排完再量
  void _scheduleCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (mounted) _check();
    });
  }

  void _check() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    // 保活但滑出去的子项变换是零矩阵，量出来是空矩形
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    final visible =
        !rect.isEmpty &&
        _scrollables.every((s) {
          final viewport = s.context.findRenderObject();
          if (viewport is! RenderBox || !viewport.hasSize) return true;
          final area = MatrixUtils.transformRect(
            viewport.getTransformTo(null),
            Offset.zero & viewport.size,
          );
          return area.overlaps(rect);
        });
    if (visible != _visible) setState(() => _visible = visible);
  }

  @override
  Widget build(BuildContext context) =>
      TickerMode(enabled: _visible, child: widget.child);
}

class _PlayDot extends StatelessWidget {
  const _PlayDot();

  @override
  Widget build(BuildContext context) => Container(
    width: 46,
    height: 46,
    decoration: const BoxDecoration(
      color: Colors.white,
      shape: BoxShape.circle,
    ),
    child: const Icon(Icons.play_arrow_rounded, color: Colors.black, size: 30),
  );
}

/// 猜你喜欢：比后面的卡宽，底部滚动显示点开会先放的那首。宽窗口里改成横卡，
/// 模糊封面铺底，右边放清楚的封面，左边写标题、歌名和歌手。
class _GuessCard extends StatelessWidget {
  const _GuessCard({
    required this.size,
    required this.song,
    required this.onTap,
  });

  final _FeaturedSize size;

  /// 点开会先放的那首；还没取到时为 null。
  final Song? song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final s = song;
    final cover = s?.coverUrl ?? '';
    const songStyle = TextStyle(
      color: Colors.white,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    );
    if (!size.wide) {
      return SizedBox(
        width: size.guess,
        child: _FeaturedCard(
          size: size,
          title: l.radioGuessYouLike,
          subtitle: l.radioGuessYouLikeHint,
          coverUrl: cover,
          onTap: onTap,
          fullCover: false,
          bottom: Row(
            children: [
              Expanded(
                child: DefaultTextStyle(
                  style: songStyle,
                  child: _TickWhileVisible(
                    child: Marquee(
                      s == null ? '' : '${s.name} - ${singerNames(s)}',
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              const _PlayDot(),
            ],
          ),
        ),
      );
    }
    // 封面不随字号放大的卡高变大，否则左边文字的宽度会被挤掉
    const art = 160.0;
    final cacheWidth = (art * MediaQuery.devicePixelRatioOf(context)).round();
    return SizedBox(
      width: size.guess,
      child: _CardShell(
        size: size,
        onTap: onTap,
        children: [
          BlurredCover(cover, cacheWidth: cacheWidth, tileMode: TileMode.clamp),
          ColoredBox(
            color: Theme.of(context).brightness == Brightness.dark
                ? Colors.black45
                : Colors.white24,
          ),
          Positioned(
            right: 20,
            top: 20,
            width: art,
            height: art,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black45,
                    blurRadius: 24,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Cover(cover, radius: 14, cacheWidth: cacheWidth),
            ),
          ),
          Positioned(
            left: 24,
            top: 22,
            right: art + 44,
            bottom: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CardTitle(
                  l.radioGuessYouLike,
                  l.radioGuessYouLikeHint,
                  fontSize: 28,
                  // 卡只有 200 高，标题折成两行底下的播放键就放不下了
                  maxLines: 1,
                ),
                const Spacer(),
                DefaultTextStyle(
                  style: songStyle.copyWith(fontSize: 17),
                  child: _TickWhileVisible(child: Marquee(s?.name ?? '')),
                ),
                if (s != null)
                  Text(
                    singerNames(s),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white60, fontSize: 13),
                  ),
                // 卡高 200 里中文回退字体的行高偏高，间距再大会超出卡底
                const SizedBox(height: 6),
                const _PlayDot(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
