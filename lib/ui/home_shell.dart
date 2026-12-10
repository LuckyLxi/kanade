import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../l10n/app_localizations.dart';
import '../player/player_controller.dart';
import '../src/rust/api/types.dart';
import 'bar_footer.dart';
import 'desktop_player_bar.dart';
import 'desktop_sidebar.dart';
import 'discover_page.dart';
import 'downloads_page.dart';
import 'glass.dart';
import 'keyed_route.dart';
import 'mine_page.dart';
import 'mini_player.dart';
import 'mobile_chrome.dart';
import 'overlay_layout_state.dart';
import 'player_route.dart';
import 'recent_page.dart';
import 'search/search_page.dart';
import 'session_ended_dialog.dart';
import 'song_list_page.dart';
import 'toast.dart';
import 'update_dialog.dart';
import 'user_page.dart';

/// 底部（窄屏）或侧边（宽屏）导航。每个标签页有自己的 Navigator，
/// 这样进入歌单详情时迷你播放条仍然保留。
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  /// 用侧栏布局。桌面播放栏两侧是固定宽度，太窄放不下，窄于 960 用手机布局。
  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 960;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with TickerProviderStateMixin {
  int _tab = 0;
  final _keys = List.generate(3, (_) => GlobalKey<NavigatorState>());
  late final _depths = List.generate(3, (_) => _DepthObserver(_onDepthChanged));

  /// 当前标签页进了二级页面（歌单、设置……）时收起底部导航。
  bool get _nested => _depths[_tab].depth > 1;

  static const _exitWindow = Duration(seconds: 2);
  DateTime? _lastBackAt;

  // 观察者的回调可能发生在构建期间，推到这一帧结束后再刷新
  void _onDepthChanged() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) setState(() {});
  });

  static List<(IconData, IconData, String)> _destinations(AppLocalizations l) =>
      [
        (Icons.explore_outlined, Icons.explore, l.tabDiscover),
        (Icons.search, Icons.search, l.tabSearch),
        (Icons.person_outline, Icons.person, l.tabMine),
      ];

  /// 侧栏的按钮：标签页是 int，其余是 [_SidebarPage]。在线内容在前，自己的东西在后。
  static List<(Object, (IconData, IconData, String))> _sidebarEntries(
    AppLocalizations l, {
    required bool loggedIn,
  }) {
    final tabs = _destinations(l);
    return [
      (0, tabs[0]),
      (
        _SidebarPage.toplists,
        (Icons.leaderboard_outlined, Icons.leaderboard, l.discoverToplists),
      ),
      (1, tabs[1]),
      (2, tabs[2]),
      // 最近播放是云端的，和「我的」里一样登录了才有
      if (loggedIn)
        (_SidebarPage.recent, (Icons.history, Icons.history, l.recentPlays)),
      (
        _SidebarPage.downloads,
        (Icons.download_outlined, Icons.download, l.download),
      ),
    ];
  }

  // 键盘每动一帧都会改 viewInsets：没显示的标签页、被二级页面盖住的首页不跟着逐帧重建，
  // 只留给正在看的页面（比如歌单页的搜索框）
  Widget _tabNavigator(int i, Widget root) {
    // Navigator 放在 Builder 外面建好：它一重建就让里面每个页面整页重建
    final navigator = Navigator(
      key: _keys[i],
      observers: [_depths[i]],
      onGenerateRoute: (_) => MaterialPageRoute(
        builder: (_) => Builder(
          builder: (context) => MediaQuery.removeViewInsets(
            context: context,
            removeBottom: !(ModalRoute.of(context)?.isCurrent ?? true),
            child: root,
          ),
        ),
      ),
    );
    return Builder(
      builder: (context) => MediaQuery.removeViewInsets(
        context: context,
        removeBottom: i != _tab,
        child: navigator,
      ),
    );
  }

  void _select(int i) {
    if (i == _tab) {
      _keys[i].currentState?.popUntil((r) => r.isFirst);
    } else {
      _switchTo(i);
    }
  }

  void _switchTo(int i) {
    if (i == _tab) return;
    if (_reset.remove(i)) _depths[i].closeAll();
    setState(() => _tab = i);
  }

  /// 每个标签里从侧栏打开的歌单页或个人主页。
  final _sidebarRoutes = List<Route<dynamic>?>.filled(3, null);

  /// 从侧栏打开的歌单还在最上面时点了标签，被切走的标签下次回来时是首页。
  /// 发现和「我的」不管开着什么页面都这样。
  final _reset = <int>{};

  /// 每加一次，当前标签的首页就重新浮上来一次。
  int _rise = 0;

  void _selectFromSidebar(int i) {
    final depth = _depths[_tab];
    final top = depth.top;
    final peer = depth.depth > 1 && (_tab != 1 || top == _sidebarRoutes[_tab]);
    if (i != _tab && peer) _reset.add(_tab);
    // 侧栏打开的页面和标签是平级的，点回标签也像切过去一样让首页浮上来，不播那一页的关闭动画
    if (i == _tab && peer) {
      depth.closeAll();
      setState(() => _rise++);
      return;
    }
    _select(i);
  }

  /// 侧栏点歌单：替换掉当前标签里已经打开的页面，不往上叠，返回时直接回到发现/搜索/我的。
  void _openSidebarPlaylist(PlaylistBrief p) {
    final nav = _keys[_tab].currentState;
    if (nav == null) return;
    final depth = _depths[_tab];
    // 首页上面只有这一页时已经是侧栏要的样子，不重开，当成侧栏打开的
    if (depth.depth == 2 && playlistId(depth.top) == p.id) {
      _sidebarRoutes[_tab] = depth.top;
      return;
    }
    final route = SongListPage.playlist(p.id, p.title, rise: true);
    _sidebarRoutes[_tab] = route;
    nav.pushAndRemoveUntil(route, (r) => r.isFirst);
  }

  /// 侧栏点排行榜、最近播放、下载：和侧栏歌单一样替换掉当前标签里打开的页面；
  /// 这一页已经开着（上面可能还叠着点进去的页面）就退回到它。
  void _openSidebarPage(_SidebarPage p) {
    final nav = _keys[_tab].currentState;
    if (nav == null) return;
    final open = _depths[_tab].second;
    if (open?.settings.name == p.key) {
      _sidebarRoutes[_tab] = open;
      nav.popUntil((r) => r == open);
      return;
    }
    final route = p.route();
    _sidebarRoutes[_tab] = route;
    nav.pushAndRemoveUntil(route, (r) => r.isFirst);
  }

  /// 当前标签里开着的侧栏页面（就在首页上面那一层）。
  _SidebarPage? get _openedSidebarPage {
    final name = _depths[_tab].second?.settings.name;
    return _SidebarPage.values.where((p) => p.key == name).firstOrNull;
  }

  /// 侧栏菜单打开个人主页：和侧栏歌单一样替换掉当前标签里打开的页面。
  void _openProfile(UserInfo u) {
    final nav = _keys[_tab].currentState;
    if (nav == null) return;
    final depth = _depths[_tab];
    if (depth.depth == 2 &&
        depth.top?.settings.name == UserPage.routeName(u.uin)) {
      _sidebarRoutes[_tab] = depth.top;
      return;
    }
    final route = UserPage.route(u.uin, u.nickname, rise: true);
    _sidebarRoutes[_tab] = route;
    nav.pushAndRemoveUntil(route, (r) => r.isFirst);
  }

  late final _chrome = MobileChromeMotion(this);
  late final _footer = BarFooterMotion(this);

  @override
  void initState() {
    super.initState();
    BarFooter.current.addListener(_onDepthChanged);
    MiniPlayer.anchor.hidden.addListener(_reportPlayerVisibility);
    DesktopPlayerBar.anchor.hidden.addListener(_reportPlayerVisibility);
    _auth.addListener(_onAuthChanged);
    if (defaultTargetPlatform == TargetPlatform.android) {
      _downloadsChannel.setMethodCallHandler((call) async {
        if (call.method == 'open') _openDownloads();
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _reportPlayerVisibility();
      _onAuthChanged();
      if (defaultTargetPlatform == TargetPlatform.android) {
        unawaited(
          _downloadsChannel.invokeMethod<bool>('launched').then((open) {
            if (open == true && mounted) _openDownloads();
          }, onError: (Object _) {}),
        );
      }
      // 开发时版本号不准，只在发布版里启动时检查
      if (kReleaseMode) unawaited(checkForUpdate(context));
    });
  }

  late final _auth = context.read<AuthController>();

  /// 点下载通知打开下载管理页（MainActivity）。
  static const _downloadsChannel = MethodChannel('kanade/downloads');

  void _openDownloads() {
    _switchTo(2);
    _keys[2].currentState?.push(DownloadsPage.route());
  }

  /// 登录凭证失效被自动退出时，说明原因并提供重新登录的入口。
  void _onAuthChanged() {
    final reason = _auth.sessionEnd;
    if (reason == null) return;
    _auth.dismissSessionEnd();
    unawaited(_showSessionEnded(reason));
  }

  Future<void> _showSessionEnded(SessionEndReason reason) async {
    if (!await showSessionEndedDialog(context, reason) || !mounted) return;
    // 「我的」页未登录时就是登录方式列表
    _keys[2].currentState?.popUntil((r) => r.isFirst);
    _switchTo(2);
  }

  void _reportPlayerVisibility() {
    OverlayLayoutState.instance.playerVisible.value =
        MiniPlayer.anchor.hidden.value || DesktopPlayerBar.anchor.hidden.value;
  }

  @override
  void dispose() {
    MiniPlayer.anchor.hidden.removeListener(_reportPlayerVisibility);
    DesktopPlayerBar.anchor.hidden.removeListener(_reportPlayerVisibility);
    _auth.removeListener(_onAuthChanged);
    _downloadsChannel.setMethodCallHandler(null);
    BarFooter.current.removeListener(_onDepthChanged);
    _chrome.dispose();
    _footer.dispose();
    super.dispose();
  }

  /// 上下滑页面（手指拖动的）超过一点距离就收起播放条。
  bool _onScroll(ScrollNotification n) {
    if (_chrome.shouldCollapse(n, nested: _nested)) {
      setState(() => _chrome.collapsed = true);
    }
    return false;
  }

  /// 告诉提示浮在哪：在导航栏和播放条之外。构建期间不能通知监听者，推到这一帧之后。
  void _reportChrome(EdgeInsets insets) {
    if (OverlayLayoutState.instance.chrome.value == insets) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) OverlayLayoutState.instance.chrome.value = insets;
    });
  }

  /// 玻璃条浮在内容上方，内容本身铺满全屏；把被遮住的高度加进 padding，
  /// 列表滚到底时最后一项才不会藏在玻璃条下面。
  /// 放在 Builder 里读 MediaQuery，键盘动的时候只有这一层重建，外壳不跟着重建。
  Widget _insetBottom(double inset, Widget child) => Builder(
    builder: (context) {
      final mq = MediaQuery.of(context);
      return MediaQuery(
        data: mq.copyWith(
          padding: mq.padding.copyWith(bottom: mq.padding.bottom + inset),
        ),
        child: child,
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final wide = HomeShell.isWide(context);
    final hasSong = context.select<PlayerController, bool>(
      (p) => p.current != null,
    );
    _chrome.sync(hasSong: hasSong, nested: _nested);
    _footer.sync(
      BarFooter.of(_keys[_tab].currentState),
      MediaQuery.devicePixelRatioOf(context),
    );
    final footerSpace = _footer.on ? BarFooter.height : 0.0;
    final scheme = Theme.of(context).colorScheme;
    final destinations = _destinations(AppLocalizations.of(context));
    final body = _TabSwitcher(
      index: _tab,
      // 手机布局下面压着玻璃导航栏，滑动时每帧重画两整页太重，改成挪快照
      snapshot: !wide,
      rise: wide,
      replay: _rise,
      children: [
        _tabNavigator(0, const DiscoverPage()),
        _tabNavigator(1, const SearchPage()),
        _tabNavigator(2, const MinePage()),
      ],
    );

    final Widget content;
    if (wide) {
      // 左侧实心侧栏通到底，玻璃播放栏在侧栏右边
      const gap = 12.0;
      final padding = MediaQuery.paddingOf(context);
      // 桌面播放栏常驻，还没放过歌时显示空状态
      final barSpace = DesktopPlayerBar.height + gap * 2 + footerSpace;
      const barLeft = gap + DesktopSidebar.width + gap;
      final entries = _sidebarEntries(
        AppLocalizations.of(context),
        loggedIn: context.select<AuthController, bool>((a) => a.user != null),
      );
      final opened = _openedSidebarPage;
      var selected = entries.indexWhere((e) => e.$1 == opened);
      if (selected < 0) selected = entries.indexWhere((e) => e.$1 == _tab);
      // 提示在播放栏上方居中，正好对着中间的播放键
      _reportChrome(
        EdgeInsets.only(
          left: barLeft,
          right: gap,
          bottom: padding.bottom + barSpace,
        ),
      );
      content = Material(
        color: scheme.surface,
        child: KanadeGlass.backdropScope(
          child: Stack(
            children: [
              Positioned.fill(
                // 播放栏的玻璃长成播放页时会变高，这段时间截到它最高长到的地方
                child: ValueListenableBuilder(
                  valueListenable: DesktopPlayerBar.anchor.growing,
                  builder: (_, growing, child) => KanadeGlass.backdropSource(
                    captureBounds: (size) => Rect.fromLTRB(
                      0,
                      (size.height - barSpace) *
                              (growing == null
                                  ? 1
                                  : 1 - PlayerMorph.glassUntil) -
                          32,
                      size.width,
                      size.height,
                    ),
                    child: child!,
                  ),
                  child: ColoredBox(
                    color: scheme.surface,
                    child: Row(
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            gap,
                            padding.top + 8,
                            0,
                            padding.bottom + gap,
                          ),
                          child: SizedBox(
                            width: DesktopSidebar.width,
                            child: DesktopSidebar(
                              destinations: [for (final e in entries) e.$2],
                              selected: selected,
                              onSelect: (i) => switch (entries[i].$1) {
                                final _SidebarPage p => _openSidebarPage(p),
                                final int tab => _selectFromSidebar(tab),
                                _ => null,
                              },
                              openPlaylist: playlistId(_depths[_tab].top),
                              onOpenPlaylist: _openSidebarPlaylist,
                              onOpenProfile: _openProfile,
                            ),
                          ),
                        ),
                        Expanded(child: _insetBottom(barSpace, body)),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: barLeft,
                right: gap,
                bottom: gap + padding.bottom,
                child: AnimatedBuilder(
                  animation: _footer.controller,
                  builder: (context, _) => Transform.translate(
                    offset: Offset(0, _footer.sink),
                    child: DesktopPlayerBar(
                      footer: _footer.build(context),
                      footerExtent: _footer.extent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      final safeBottom = MediaQuery.paddingOf(context).bottom;
      // 二级页面里导航栏和播放条融成一块，落到底部变成胶囊
      final navSpace = _nested ? 8.0 : MobileChrome.navHeight;
      final inset =
          navSpace +
          (hasSong ? MiniPlayer.height + MobileChrome.miniGap : 0) +
          8 +
          footerSpace;
      // 播放条收成导航栏旁边的圆球时，提示只要躲开导航栏
      _reportChrome(
        EdgeInsets.only(
          bottom:
              safeBottom +
              (hasSong && _chrome.collapsed && !_nested
                  ? MobileChrome.navHeight + 6
                  : inset + 4),
        ),
      );
      final chrome = MobileChrome(
        motion: _chrome,
        tab: _tab,
        destinations: destinations,
        onSelect: _select,
        nested: _nested,
        hasSong: hasSong,
        footer: _footer,
        onExpand: () => setState(() => _chrome.collapsed = false),
      );
      content = Material(
        color: scheme.surface,
        child: KanadeGlass.backdropScope(
          child: Stack(
            children: [
              Positioned.fill(
                child: KanadeGlass.backdropSource(
                  child: ColoredBox(
                    color: scheme.surface,
                    child: NotificationListener<ScrollNotification>(
                      onNotification: _onScroll,
                      child: _insetBottom(inset, body),
                    ),
                  ),
                ),
              ),
              // 空白处点不中，手势会落到下面的页面
              Positioned.fill(child: chrome),
            ],
          ),
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = _keys[_tab].currentState;
        // maybePop 让页面自己的 PopScope 先处理（比如歌单页先退出搜索、搜索页先退回热搜）；
        // 标签首页没拦截时返回 false，才走退出提示
        if (nav != null && await nav.maybePop()) return;
        if (!mounted) return;
        final now = DateTime.now();
        final last = _lastBackAt;
        if (last != null && now.difference(last) < _exitWindow) {
          SystemNavigator.pop();
          return;
        }
        _lastBackAt = now;
        showToast(
          this.context,
          AppLocalizations.of(this.context).pressBackAgainToExit,
        );
      },
      child: content,
    );
  }
}

/// 切换标签时页面横着滑过去：往右边的标签切，新页面从右边推进来，反过来从左边。
/// 三个页面一直留着（滚动位置、二级页面都在），不在显示的不绘制、停掉动画。
class _TabSwitcher extends StatefulWidget {
  const _TabSwitcher({
    required this.index,
    required this.snapshot,
    required this.rise,
    required this.replay,
    required this.children,
  });

  final int index;

  /// 滑动期间滑走的页面画成一张快照来挪，它里面的小动画这 0.3 秒停住。
  final bool snapshot;

  /// 侧栏布局：不横滑，新页面盖在旧页面上浮上来一小段同时淡入。
  final bool rise;

  /// 变了就让当前页面原地再浮上来一次。
  final int replay;
  final List<Widget> children;

  @override
  State<_TabSwitcher> createState() => _TabSwitcherState();
}

class _TabSwitcherState extends State<_TabSwitcher>
    with SingleTickerProviderStateMixin {
  late final _slide =
      AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 300),
          value: 1,
        )
        // 滑完把旧页面藏起来
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) setState(() {});
        });
  late int _from = widget.index;
  late final _snapshots = [
    for (final _ in widget.children) SnapshotController(),
  ];

  @override
  void didUpdateWidget(_TabSwitcher old) {
    super.didUpdateWidget(old);
    if (widget.index != old.index || widget.replay != old.replay) {
      _from = old.index;
      _slide.duration = Duration(milliseconds: widget.rise ? 200 : 300);
      _slide.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _slide.dispose();
    for (final s in _snapshots) {
      s.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final to = widget.index;
    return ClipRect(
      child: AnimatedBuilder(
        animation: _slide,
        builder: (context, _) {
          final moving = _slide.isAnimating;
          final t = Curves.easeOutCubic.transform(_slide.value);
          final dir = to > _from ? 1.0 : -1.0;
          final rise = widget.rise;
          // Windows 会把图层偏移取整，不对齐像素时文字一抖一抖的
          final dpr = MediaQuery.devicePixelRatioOf(context);
          final dy = (40 * (1 - t) * dpr).roundToDouble() / dpr;
          // 只给滑走的页面拍快照。滑进来的页面刚显示，图片加载完、淡入开始都发生在这 0.3 秒里，
          // 拍成快照就要等滑完才一下子冒出来
          for (final (i, s) in _snapshots.indexed) {
            s.allowSnapshotting = widget.snapshot && moving && i != to;
          }
          return Stack(
            fit: StackFit.expand,
            children: [
              // 新页面排在最上面，浮上来时盖住旧页面；带 key 换顺序不丢状态
              for (final (i, child) in [
                for (final (i, c) in widget.children.indexed)
                  if (i != to) (i, c),
                (to, widget.children[to]),
              ])
                // 每一层的结构保持不变，页面的状态才不会丢
                Offstage(
                  key: ValueKey(i),
                  offstage: i != to && !(moving && i == _from),
                  child: TickerMode(
                    enabled: i == to || (moving && i == _from),
                    child: FractionalTranslation(
                      translation: rise
                          ? Offset.zero
                          : Offset(i == to ? dir * (1 - t) : -dir * t, 0),
                      child: Transform.translate(
                        offset: Offset(0, rise && i == to ? dy : 0),
                        child: Opacity(
                          opacity: rise && i == to ? t : 1,
                          child: IgnorePointer(
                            ignoring: i != to,
                            // 滑动时只挪图层，不重绘页面内容。手机上的 Impeller 不缓存图层内容，
                            // 还得靠快照才真的不重画；GlassSnapshot 让页面里的高画质玻璃（二级页的返回钮）在快照里对得上
                            child: GlassSnapshot(
                              controller: _snapshots[i],
                              child: RepaintBoundary(
                                child: GlassTransitionScope(
                                  animation: _slide,
                                  child: child,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// 侧栏里除了三个标签之外的按钮打开的页面。
enum _SidebarPage {
  toplists('sidebar:toplists'),
  recent('sidebar:recent'),
  downloads('sidebar:downloads');

  const _SidebarPage(this.key);

  final String key;

  Route<void> route() => keyedPage(
    key,
    rise: true,
    (_) => switch (this) {
      toplists => const ToplistsPage(),
      recent => const RecentPage(),
      downloads => const DownloadsPage(),
    },
  );
}

/// 记录一个标签页 Navigator 里有几层页面。
class _DepthObserver extends NavigatorObserver {
  _DepthObserver(this.onChanged);

  final VoidCallback onChanged;
  final _routes = <Route<dynamic>>[];

  int get depth => _routes.length;
  Route<dynamic>? get top => _routes.lastOrNull;

  /// 首页上面的第一层。
  Route<dynamic>? get second => _routes.elementAtOrNull(1);

  /// 不带动画地关掉首页以上的页面，用在这个标签看不见时，或者首页马上要浮上来时。
  void closeAll() {
    for (final r in _routes.skip(1).toList().reversed) {
      r.navigator?.removeRoute(r);
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    onChanged();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    onChanged();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    onChanged();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = _routes.indexOf(oldRoute!);
    if (i >= 0) _routes[i] = newRoute!;
    onChanged();
  }
}
