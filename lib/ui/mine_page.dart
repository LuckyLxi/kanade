import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../data/data_ext.dart';
import '../download/download_controller.dart';
import '../l10n/l10n_ext.dart';
import '../library/library_controller.dart';
import '../player/player_controller.dart';
import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';
import 'downloads_page.dart';
import 'glass.dart';
import 'kanade_dialog.dart';
import 'keyed_route.dart';
import 'login_dialog.dart';
import 'playlist_actions.dart';
import 'settings/settings_page.dart';
import 'recent_page.dart';
import 'smooth_scroll.dart';
import 'song_list_page.dart';
import 'theme.dart';
import 'toast.dart';
import 'user_page.dart';
import 'widgets.dart';

class MinePage extends StatelessWidget {
  const MinePage({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController>().user;
    // 不要顶栏，模糊头像铺到状态栏下面，设置钮放在头像背景里
    return Scaffold(
      body: user == null
          ? const _LoggedOut()
          : _LoggedIn(user, key: ValueKey(user.uin)),
    );
  }
}

/// QQ 音乐头像地址末尾的 /140 是边长，换成 /640 拿大图，放大当背景不发虚。
String _largeAvatar(String url) =>
    url.contains('.y.qq.com/') && url.endsWith('/140')
    ? '${url.substring(0, url.length - 3)}640'
    : url;

class _SettingsButton extends StatelessWidget {
  const _SettingsButton({this.size = 40, this.onSurface = true});

  final double size;

  /// 压在头像背景上时不能用 [TransitionGlass]，它拍图时垫的是页面底色
  final bool onSurface;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final button = GlassIconButton(
      size: size,
      useOwnLayer: true,
      settings: KanadeGlass.navigationSettings(context),
      quality: KanadeGlass.navigationQuality,
      semanticLabel: l.settings,
      icon: Icon(Icons.settings_outlined, color: scheme.onSurface),
      onPressed: () => Navigator.of(context).push(SettingsPage.route()),
    );
    return Tooltip(
      message: l.settings,
      excludeFromSemantics: true,
      child: onSurface ? TransitionGlass(child: button) : button,
    );
  }
}

/// 手机头部：头像轻度模糊当背景，铺到状态栏下面，往下渐隐成页面底色；
/// 右上角设置，[child] 压在底部。
class _Banner extends StatelessWidget {
  const _Banner({required this.avatarUrl, required this.child});

  final String avatarUrl;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final top = MediaQuery.paddingOf(context).top;
    // 下拉回弹拉伸时图层边缘取整会差一像素，头像底边露成一条线：
    // 渐变提前变成实色，头像收在实色里面
    final background = [
      if (avatarUrl.isNotEmpty)
        Positioned.fill(
          bottom: 8,
          child: RepaintBoundary(
            child: ClipRect(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: 8,
                  sigmaY: 8,
                  tileMode: TileMode.clamp,
                ),
                child: Cover(
                  _largeAvatar(avatarUrl),
                  radius: 0,
                  placeholderUrl: avatarUrl,
                  cacheWidth: 640,
                ),
              ),
            ),
          ),
        ),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [scheme.surface.withValues(alpha: 0.15), scheme.surface],
            stops: const [0, 0.88],
          ),
        ),
      ),
    ];
    return SizedBox(
      height: top + 170,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ...background,
          Positioned(left: 16, right: 16, bottom: 8, child: child),
        ],
      ),
    );
  }
}

/// 手机上设置钮钉在屏幕右上角，不跟着页面滚走。
class _PinnedSettings extends StatelessWidget {
  const _PinnedSettings({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      Positioned(
        top: MediaQuery.paddingOf(context).top + 8,
        right: 8,
        child: const _SettingsButton(onSurface: false),
      ),
    ],
  );
}

/// 头部的头像、名字和一行小字。
class _Identity extends StatelessWidget {
  const _Identity({
    required this.avatar,
    required this.title,
    required this.subtitle,
  });

  final Widget avatar;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        avatar,
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LoggedOut extends StatelessWidget {
  const _LoggedOut();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    void qr(LoginKind kind) => showKanadeDialog<void>(
      context,
      builder: (_) => QrLoginDialog(kind: kind),
    );
    // 头部和已登录时一样高，登录后页面不跳
    return _PinnedSettings(
      child: ListView(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        children: [
          _Banner(
            avatarUrl: '',
            child: _Identity(
              avatar: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.outline, width: 2),
                ),
                child: CircleAvatar(
                  radius: 30,
                  backgroundColor: scheme.surfaceContainerHigh,
                  child: Icon(
                    Icons.person_outline,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              title: l.notLoggedIn,
              subtitle: l.loginPrompt,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Text(
              l.loginMethods,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ),
          _LoginMethod(
            icon: Icons.qr_code,
            title: l.loginQq,
            hint: l.loginQqHint,
            primary: true,
            onTap: () => qr(LoginKind.qq),
          ),
          _LoginMethod(
            icon: Icons.qr_code_2,
            title: l.loginWechat,
            hint: l.loginWechatHint,
            onTap: () => qr(LoginKind.wechat),
          ),
          _LoginMethod(
            icon: Icons.music_note,
            title: l.loginQqMusic,
            hint: l.loginQqMusicHint,
            onTap: () => qr(LoginKind.qqMusic),
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: scheme.onSurfaceVariant,
              ),
              onPressed: () => showKanadeDialog<void>(
                context,
                builder: (_) => const CookieLoginDialog(),
              ),
              child: Text(l.loginCookie),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// 未登录页的一行登录方式。primary 的那行图标用抗色，其余灰色。
class _LoginMethod extends StatelessWidget {
  const _LoginMethod({
    required this.icon,
    required this.title,
    required this.hint,
    this.primary = false,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String hint;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: primary
                      ? KanadeColors.lime
                      : scheme.surfaceContainerHighest,
                  child: Icon(
                    icon,
                    size: 20,
                    color: primary ? Colors.black : scheme.onSurface,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hint,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LoggedIn extends StatefulWidget {
  const _LoggedIn(this.user, {super.key});

  final UserInfo user;

  @override
  State<_LoggedIn> createState() => _LoggedInState();
}

/// 全部歌单（含收藏的，不含“我喜欢”），以及自建歌单按 tid 查到的可写信息。
typedef _Playlists = (List<PlaylistBrief>, Map<String, MyPlaylist>);

/// 自建歌单的可写信息拿不到时，只是没有改名/删除入口，列表照常显示。
Future<_Playlists> _loadPlaylists(
  LibraryController library,
  Future<List<MyPlaylist>> mine,
) async {
  final own = mine.then(
    (l) => {for (final p in l) p.tid.toString(): p},
    onError: (_) => <String, MyPlaylist>{},
  );
  final all = await library.userPlaylists();
  final byId = await own;
  // “我喜欢”已经是上面的大卡
  final lists = all.where((p) {
    final o = byId[p.id];
    return o == null || !isLikedPlaylist(o);
  }).toList();
  return (lists, byId);
}

class _LoggedInState extends State<_LoggedIn> {
  /// false：自己创建的；true：收藏别人的。
  bool _collected = false;
  bool _creating = false;

  /// 有 Impeller 的高画质玻璃时，加号和歌单切换的槽放进同一个玻璃层，
  /// 加号按下鼓起来碰到槽就粘成一块；其他平台各画各的。
  static bool get _blend =>
      KanadeGlass.navigationQuality == GlassQuality.premium;

  Widget _blendGlass(BuildContext context, Widget child) => _blend
      ? AdaptiveLiquidGlassLayer(
          settings: KanadeGlass.navigationSettings(context),
          quality: KanadeGlass.navigationQuality,
          // 加号按下鼓出层的边界
          clipExpansion: const EdgeInsets.all(20),
          child: child,
        )
      : child;
  final _scroll = SmoothScrollController();

  /// 歌单列表改动后重新加载（[LibraryController.playlistsVersion]）。
  int? _version;
  late Future<_Playlists> _playlists;

  /// “我喜欢”的歌，大卡的封面和播放键用；拿不到时为 null。
  late Future<PlaylistDetail?> _liked;

  /// 加载 [_liked] 时的红心数，点播放时对不上说明之后加过或取消过红心。
  int _likedCountAtLoad = 0;

  void _load() {
    final library = context.read<LibraryController>();
    final mine = library.myPlaylists();
    _playlists = _loadPlaylists(library, mine);
    _loadLiked(mine);
  }

  void _loadLiked(Future<List<MyPlaylist>> mine) {
    _likedCountAtLoad = context.read<LibraryController>().likedCount;
    _liked = mine.then((l) async {
      final liked = l.where(isLikedPlaylist).firstOrNull;
      return liked == null
          ? null
          : api.getPlaylistDetail(id: liked.tid.toString());
    });
    // 出错时大卡只是没有封面，点播放时再报
    unawaited(_liked.then((_) {}, onError: (_) {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _precacheAvatar();
  }

  @override
  void didUpdateWidget(_LoggedIn old) {
    super.didUpdateWidget(old);
    if (old.user.avatarUrl != widget.user.avatarUrl) _precacheAvatar();
  }

  // 头像是 CircleAvatar 的背景图，要等第一次画出来才开始加载，
  // 第一次切到这一页时滑完了才冒出来。这一页在后台建好时就先加载
  void _precacheAvatar() {
    final url = widget.user.avatarUrl;
    if (url.isEmpty) return;
    unawaited(
      precacheImage(NetworkImage(httpsUrl(url)), context, onError: (_, _) {}),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _isCreated(PlaylistBrief p) =>
      p.creator.isEmpty || p.creator == widget.user.nickname;

  /// “我喜欢”是 dirId 201 的那个自建歌单，点开时才去取它的 id。
  Future<void> _openLiked() async {
    final l = AppLocalizations.of(context);
    final nav = Navigator.of(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    try {
      final liked = (await context.read<LibraryController>().myPlaylists())
          .where(isLikedPlaylist)
          .firstOrNull;
      if (liked != null) {
        nav.push(SongListPage.playlist(liked.tid.toString(), liked.name));
      }
    } catch (e) {
      Toast.show(overlay, l.loadFailed(errorText(l, e)), kind: ToastKind.error);
    }
  }

  Future<void> _playLiked() async {
    final l = AppLocalizations.of(context);
    final library = context.read<LibraryController>();
    final player = context.read<PlayerController>();
    final overlay = Overlay.of(context, rootOverlay: true);
    if (library.likedCount != _likedCountAtLoad) {
      setState(() => _loadLiked(library.myPlaylists()));
    }
    try {
      final songs = (await _liked)?.songs ?? const [];
      if (songs.isNotEmpty) {
        await player.playList(songs, 0, picked: false, liked: true);
      }
    } catch (e) {
      Toast.show(overlay, l.loadFailed(errorText(l, e)), kind: ToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final user = widget.user;
    final likedCount = context.select<LibraryController, int>(
      (c) => c.likedCount,
    );
    final downloading = context.select<DownloadController, int>(
      (c) => c.items.where((d) => d.state != DownloadState.done).length,
    );
    final playlistsVersion = context.select<LibraryController, int>(
      (c) => c.playlistsVersion,
    );
    // 改名、删除、加删歌之后重新加载，拉到之前 FutureBuilder 留着旧列表
    if (playlistsVersion != _version) {
      _version = playlistsVersion;
      _load();
    }
    final wide = MediaQuery.sizeOf(context).width >= 960;
    final padding = MediaQuery.paddingOf(context);
    // 系统字号放大时卡跟着长高
    final grow = math.max(1.0, MediaQuery.textScalerOf(context).scale(16) / 16);
    final avatar = GestureDetector(
      onTap: () => openPage(context, UserPage.route(user.uin, user.nickname)),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: scheme.onSurface, width: 2),
        ),
        child: CircleAvatar(
          radius: wide ? 40 : 30,
          backgroundColor: scheme.surfaceContainerHigh,
          backgroundImage: user.avatarUrl.isEmpty
              ? null
              : NetworkImage(httpsUrl(user.avatarUrl)),
          child: user.avatarUrl.isEmpty ? const Icon(Icons.person) : null,
        ),
      ),
    );
    String stats(AsyncSnapshot<_Playlists> snap) => switch (snap.data) {
      (final lists, _) => l.mineStats(lists.length, likedCount),
      null => '',
    };
    final liked = FutureBuilder(
      future: _liked,
      builder: (context, snap) => _LikedCard(
        cover: snap.data?.songs.firstOrNull?.coverUrl,
        count: likedCount,
        onTap: _openLiked,
        onPlay: _playLiked,
      ),
    );
    final recent = _SmallTile(
      icon: Icons.history,
      label: l.recentPlays,
      onTap: () => Navigator.of(context).push(RecentPage.route()),
    );
    final downloads = _SmallTile(
      icon: Icons.download_rounded,
      label: l.download,
      trailing: downloading > 0 ? '$downloading' : null,
      onTap: () => Navigator.of(context).push(DownloadsPage.route()),
    );
    final listPadding = EdgeInsets.symmetric(horizontal: wide ? 20 : 16);
    // 宽窗口的歌单放在和侧栏一样的底板上
    final panelColor = wide ? scheme.surfaceContainer : scheme.surface;
    final header = Row(
      children: [
        Expanded(
          child: Text(
            l.myPlaylists,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
          ),
        ),
        TransitionGlass(
          child: _blendGlass(
            context,
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: l.createPlaylist,
                  excludeFromSemantics: true,
                  child: GlassIconButton(
                    size: 36,
                    useOwnLayer: !_blend,
                    settings: KanadeGlass.navigationSettings(context),
                    quality: KanadeGlass.navigationQuality,
                    semanticLabel: l.createPlaylist,
                    icon: Icon(Icons.add_rounded, color: scheme.onSurface),
                    // 禁用态会给按钮套 Opacity，玻璃随之消失，所以在回调里挡连点。
                    onPressed: () async {
                      if (_creating) return;
                      _creating = true;
                      try {
                        await createPlaylist(context);
                      } finally {
                        _creating = false;
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 150,
                  height: 36,
                  // 槽和导航栏一样是一块玻璃，滑块用导航栏那颗透镜。
                  // 槽放在旁边而不是包在外面，包在玻璃里的滑块不折射。
                  // Windows 没有 shader 滤镜，滑块靠这个 scope 截下面的字来折射
                  child: LiquidGlassScope(
                    // 截下来的只有字，字之间是透明的，透镜会当成黑色；垫上底色
                    backdropColor: panelColor,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: GlassContainer(
                            useOwnLayer: !_blend,
                            settings: KanadeGlass.navigationSettings(context),
                            quality: KanadeGlass.navigationQuality,
                            shape: const LiquidRoundedRectangle(
                              borderRadius: 18,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                        GlassSegmentedControl(
                          height: 36,
                          useOwnLayer: true,
                          settings: KanadeGlass.navigationSettings(context),
                          quality: KanadeGlass.navigationQuality,
                          backgroundColor: Colors.transparent,
                          indicatorSettings: KanadeGlass.indicatorSettings,
                          indicatorColor: scheme.onSurface.withValues(
                            alpha: 0.1,
                          ),
                          selectedTextStyle: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                          unselectedTextStyle: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: scheme.onSurfaceVariant,
                          ),
                          segments: [
                            GlassSegment(label: l.playlistsCreated),
                            GlassSegment(label: l.playlistsCollected),
                          ],
                          selectedIndex: _collected ? 1 : 0,
                          onSegmentSelected: (i) =>
                              setState(() => _collected = i == 1),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (wide) ...[
          const SizedBox(width: 12),
          const _SettingsButton(size: 36),
        ],
      ],
    );
    final playlists = FutureBuilder(
      future: _playlists,
      builder: (context, snap) {
        if (snap.data case (final all, final own)) {
          final lists = all.where((p) => _isCreated(p) != _collected).toList();
          if (lists.isEmpty) {
            return const SliverToBoxAdapter(child: _EmptyPlaylists());
          }
          return _PlaylistGrid(
            lists: lists,
            subtitle: (p) => [
              if (p.songCount > 0) l.songCount(p.songCount),
              if (!_isCreated(p)) p.creator,
            ].join(' · '),
            own: own,
            padding: listPadding,
          );
        }
        return SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: snap.hasError
                ? Column(
                    children: [
                      Text(
                        l.loadFailed(errorText(l, snap.error!)),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonal(
                        onPressed: () => setState(_load),
                        child: Text(l.retry),
                      ),
                    ],
                  )
                : const PageLoading(),
          ),
        );
      },
    );
    if (wide) {
      // 和侧栏一样的一整块底板，上下和侧栏对齐，底部停在播放栏上面。
      // 左边个人栏不跟着歌单滚，右边只放歌单
      return Padding(
        padding: EdgeInsets.fromLTRB(16, padding.top + 8, 12, padding.bottom),
        child: Material(
          color: panelColor,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 320,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: avatar,
                        ),
                        const SizedBox(height: 14),
                        Text(
                          user.nickname,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        FutureBuilder(
                          future: _playlists,
                          builder: (context, snap) => Text(
                            stats(snap),
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(height: 150 * grow, child: liked),
                        const SizedBox(height: 10),
                        SizedBox(height: 52 * grow, child: recent),
                        const SizedBox(height: 8),
                        SizedBox(height: 52 * grow, child: downloads),
                      ],
                    ),
                  ),
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  indent: 20,
                  endIndent: 20,
                  color: scheme.outlineVariant,
                ),
                Expanded(
                  child: CustomScrollView(
                    controller: _scroll,
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: listPadding.copyWith(top: 20, bottom: 14),
                          child: header,
                        ),
                      ),
                      playlists,
                      const SliverPadding(padding: EdgeInsets.only(bottom: 20)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return _PinnedSettings(
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverToBoxAdapter(
            child: _Banner(
              avatarUrl: user.avatarUrl,
              child: FutureBuilder(
                future: _playlists,
                builder: (context, snap) => _Identity(
                  avatar: avatar,
                  title: user.nickname,
                  subtitle: stats(snap),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            sliver: SliverToBoxAdapter(
              child: SizedBox(
                height: 128 * grow,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 3, child: liked),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: recent),
                          const SizedBox(height: 8),
                          Expanded(child: downloads),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
              child: header,
            ),
          ),
          playlists,
          // 底部让出导航栏 / 播放栏盖住的部分
          SliverPadding(padding: EdgeInsets.only(bottom: padding.bottom + 16)),
        ],
      ),
    );
  }
}

/// “我喜欢”大卡：右上角斜放最近喜欢的那首歌的封面，右下角抗色播放键直接开播。
class _LikedCard extends StatelessWidget {
  const _LikedCard({
    required this.cover,
    required this.count,
    required this.onTap,
    required this.onPlay,
  });

  final String? cover;
  final int count;
  final VoidCallback onTap;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final cover = this.cover;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            if (cover != null)
              Positioned(
                right: 16,
                top: 14,
                child: Transform.rotate(
                  angle: 0.1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x55000000),
                          blurRadius: 10,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Cover(
                      cover,
                      size: 52,
                      radius: 10,
                      cacheWidth: (52 * MediaQuery.devicePixelRatioOf(context))
                          .round(),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.favorite, color: scheme.primary),
                  const Spacer(),
                  Text(
                    l.likedSongs,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (count > 0)
                    Text(
                      l.songCount(count),
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            Positioned(
              right: 12,
              bottom: 12,
              child: IconButton.filled(
                tooltip: l.play,
                style: IconButton.styleFrom(
                  backgroundColor: KanadeColors.lime,
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.play_arrow_rounded),
                onPressed: onPlay,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// “最近播放 / 下载”这种一行的小入口。
class _SmallTile extends StatelessWidget {
  const _SmallTile({
    required this.icon,
    required this.label,
    this.trailing,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (trailing case final t?)
                Text(
                  t,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 歌单封面网格：手机两列，宽窗口按宽度加列；[padding] 只用左右。
class _PlaylistGrid extends StatelessWidget {
  const _PlaylistGrid({
    required this.lists,
    required this.subtitle,
    required this.own,
    required this.padding,
  });

  final List<PlaylistBrief> lists;
  final String Function(PlaylistBrief) subtitle;
  final Map<String, MyPlaylist> own;
  final EdgeInsets padding;

  static const _gap = 12.0;
  static const _titleStyle = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
  );
  static const _subtitleStyle = TextStyle(fontSize: 12);

  /// 一行字实际排出来的高度，系统字号和中文回退字体都算在里面。
  static double _lineHeight(BuildContext context, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(
        text: '歌单 Ag',
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 封面下面两行字的高度
    final textHeight =
        6 +
        _lineHeight(context, _titleStyle) +
        _lineHeight(context, _subtitleStyle);
    return SliverPadding(
      padding: padding,
      sliver: SliverLayoutBuilder(
        builder: (context, c) {
          final width = c.crossAxisExtent;
          final columns = math.max(2, ((width + _gap) / (160 + _gap)).floor());
          final tile = (width - _gap * (columns - 1)) / columns;
          final cacheWidth = (tile * MediaQuery.devicePixelRatioOf(context))
              .round();
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: _gap,
              mainAxisSpacing: 16,
              mainAxisExtent: tile + textHeight,
            ),
            itemCount: lists.length,
            itemBuilder: (context, i) {
              final p = lists[i];
              final owned = own[p.id];
              return PlaylistMenuRegion(
                id: p.id,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () =>
                      openPage(context, SongListPage.playlist(p.id, p.title)),
                  onLongPress: canEditPlaylist(owned)
                      ? () => showPlaylistActions(context, owned!)
                      : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Cover(
                        p.coverUrl,
                        size: tile,
                        radius: 14,
                        cacheWidth: cacheWidth,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        p.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _titleStyle,
                      ),
                      Text(
                        subtitle(p),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _subtitleStyle.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// 还没有歌单时的小动画，只播一次：唱片从封套里滑出来转着停住，音符弹出来。
class _EmptyPlaylists extends StatefulWidget {
  const _EmptyPlaylists();

  @override
  State<_EmptyPlaylists> createState() => _EmptyPlaylistsState();
}

class _EmptyPlaylistsState extends State<_EmptyPlaylists>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 系统关了动画就直接停在最后一帧
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed &&
        // 三个标签页启动时一起建好，没显示的页面计时会空跑；等真正显示了再播
        TickerMode.valuesOf(context).enabled) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          RepaintBoundary(
            child: CustomPaint(
              size: const Size(180, 140),
              painter: _EmptyPlaylistsPainter(
                _controller,
                sleeve: scheme.surfaceContainerHighest,
                ink: scheme.onSurface,
                muted: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(l.noPlaylists, style: TextStyle(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _EmptyPlaylistsPainter extends CustomPainter {
  _EmptyPlaylistsPainter(
    this.progress, {
    required this.sleeve,
    required this.ink,
    required this.muted,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color sleeve;
  final Color ink;
  final Color muted;

  static const _turn = 2 * math.pi;

  /// 时间点按 2400ms 的总长换算。
  static double _at(int ms) => ms / 2400;

  static double _span(double t, int from, int to) =>
      ((t - _at(from)) / (_at(to) - _at(from))).clamp(0.0, 1.0);

  static double _pop(double t, int from, int to) =>
      Curves.easeOutBack.transform(_span(t, from, to));

  static double _ease(double t, int from, int to) =>
      Curves.easeOutCubic.transform(_span(t, from, to));

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final sleeveRect = Rect.fromCenter(
      center: Offset(size.width / 2 - 30, size.height / 2 + 14),
      width: 76,
      height: 76,
    );
    final sleeveScale = _pop(t, 0, 600);
    if (sleeveScale <= 0) return;
    // 唱片从封套后面滑出来，边滑边转，慢慢停住
    final slide = _ease(t, 450, 1500);
    final spin = _ease(t, 450, 2000) * _turn * 1.6;
    final disc = Offset(
      sleeveRect.center.dx + 48 * slide,
      sleeveRect.center.dy,
    );
    const radius = 34.0;
    if (slide > 0) {
      canvas.drawCircle(disc, radius, Paint()..color = const Color(0xFF0A0A0A));
      // 唱片和底板都是深色，描一圈边才看得出轮廓
      canvas.drawCircle(
        disc,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = ink.withValues(alpha: 0.16),
      );
      final groove = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = ink.withValues(alpha: 0.08);
      for (final r in [30.0, 25.0, 20.0]) {
        canvas.drawCircle(disc, r, groove);
      }
      // 纹路是同心圆，转起来看不出，靠两道反光转
      final sheen = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = ink.withValues(alpha: 0.22);
      final sheenRect = Rect.fromCircle(center: disc, radius: 27);
      for (final start in [0.0, math.pi]) {
        canvas.drawArc(sheenRect, start + spin, 0.7, false, sheen);
      }
      canvas.drawCircle(disc, 11, Paint()..color = KanadeColors.lime);
      canvas.drawCircle(disc, 2.5, Paint()..color = const Color(0xFF141414));
    }

    final pivot = sleeveRect.bottomCenter;
    canvas
      ..save()
      ..translate(pivot.dx, pivot.dy)
      ..scale(sleeveScale)
      ..translate(-pivot.dx, -pivot.dy);
    final sleeveShape = RRect.fromRectAndRadius(
      sleeveRect,
      const Radius.circular(12),
    );
    canvas.drawRRect(sleeveShape, Paint()..color = sleeve);
    canvas.drawRRect(
      sleeveShape,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = ink.withValues(alpha: 0.06),
    );
    _note(canvas, sleeveRect.center, 30, muted.withValues(alpha: 0.5));
    canvas.restore();

    // 唱片停稳前弹出两个音符，往上飘一点停住
    final grey = _pop(t, 1300, 1750);
    if (grey > 0) {
      _note(
        canvas,
        disc + Offset(-8, -radius - 6 - 14 * _ease(t, 1300, 2100)),
        16 * grey,
        muted.withValues(alpha: 0.6),
      );
    }
    final lime = _pop(t, 1500, 1950);
    if (lime > 0) {
      _note(
        canvas,
        disc + Offset(16, -radius + 2 - 18 * _ease(t, 1500, 2300)),
        18 * lime,
        KanadeColors.lime,
      );
    }
  }

  void _note(Canvas canvas, Offset center, double size, Color color) {
    final icon = Icons.music_note_rounded;
    final painter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: size,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
    painter.dispose();
  }

  @override
  bool shouldRepaint(_EmptyPlaylistsPainter old) =>
      old.progress != progress ||
      old.sleeve != sleeve ||
      old.ink != ink ||
      old.muted != muted;
}
