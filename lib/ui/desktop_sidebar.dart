import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../data/data_ext.dart';
import '../l10n/l10n_ext.dart';
import '../library/library_controller.dart';
import '../src/rust/api/types.dart';
import 'context_menu.dart';
import 'kanade_dialog.dart';
import 'login_dialog.dart';
import 'playlist_actions.dart';
import 'sliding_segments.dart';
import 'smooth_scroll.dart';
import 'widgets.dart';

/// 桌面宽屏的左侧栏：标签和排行榜、最近播放、下载 + 我的歌单。实心卡片，不用玻璃（它不浮在内容上）。
class DesktopSidebar extends StatelessWidget {
  const DesktopSidebar({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelect,
    this.openPlaylist,
    required this.onOpenPlaylist,
    required this.onOpenProfile,
  });

  static const width = 228.0;

  final List<(IconData, IconData, String)> destinations;
  final int selected;
  final ValueChanged<int> onSelect;

  /// 当前标签页最上面打开的歌单。它在侧栏里时选中底色落在它上面，上面的按钮都不亮。
  final String? openPlaylist;
  final void Function(PlaylistBrief) onOpenPlaylist;
  final void Function(UserInfo) onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final user = context.select<AuthController, UserInfo?>((a) => a.user);
    final playlistsVersion = context.select<LibraryController, int>(
      (c) => c.playlistsVersion,
    );
    // 换账号时整个重建，歌单和滚动位置从头来
    return _Sidebar(
      key: ValueKey(user?.uin),
      sidebar: this,
      user: user,
      playlistsVersion: playlistsVersion,
    );
  }
}

class _Sidebar extends StatefulWidget {
  const _Sidebar({
    super.key,
    required this.sidebar,
    required this.user,
    required this.playlistsVersion,
  });

  final DesktopSidebar sidebar;
  final UserInfo? user;
  bool get loggedIn => user != null;
  final int playlistsVersion;

  @override
  State<_Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<_Sidebar> {
  /// 歌单改动后重新拉取，拉到之前留着旧的，增删的行再动画进出。
  List<PlaylistBrief>? _lists;
  int _request = 0;
  bool _onPlaylist = false;

  /// false：自己创建的；true：收藏别人的。
  bool _collected = false;
  bool _creating = false;

  /// 选中底色已经完全淡出。
  bool _navGone = false;

  /// 选中底色停在第几个按钮。开着侧栏歌单时不动：歌单换掉了侧栏页面，
  /// 选中项会退回当前标签，跟过去就成了边滑边淡出。
  late int _pill = widget.sidebar.selected;
  final _scroll = SmoothScrollController();

  @override
  void initState() {
    super.initState();
    if (widget.loggedIn) _load();
  }

  @override
  void didUpdateWidget(_Sidebar old) {
    super.didUpdateWidget(old);
    if (widget.loggedIn && old.playlistsVersion != widget.playlistsVersion) {
      _load();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _load() {
    final request = ++_request;
    // 侧栏只是快捷入口，加载失败就保持原样，完整列表在“我的”里
    unawaited(
      context.read<LibraryController>().userPlaylists().then<void>((lists) {
        if (mounted && request == _request) setState(() => _lists = lists);
      }, onError: (_) {}),
    );
  }

  Future<void> _create() async {
    if (_creating) return;
    _creating = true;
    try {
      // 新建的歌单在「创建的」里，切过去才看得到
      if (await createPlaylist(context) != null && mounted) {
        setState(() => _collected = false);
      }
    } finally {
      _creating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final s = widget.sidebar;
    final user = widget.user;
    final lists = user == null
        ? null
        : _lists?.where((p) => isCreatedBy(p, user) != _collected).toList();
    final open = s.openPlaylist;
    final onPlaylist =
        open != null && (lists?.any((p) => p.id == open) ?? false);
    _onPlaylist = onPlaylist;
    // 底色完全淡出后换标签不滑，直接在新位置淡入；还没淡完就照常滑过去
    final slide = !_navGone;
    if (!onPlaylist) {
      _navGone = false;
      _pill = s.selected;
    }
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                // 选中的底色是单独一块，切换时从原来的按钮上下滑到新按钮
                AnimatedPositioned(
                  duration: slide ? _NavItem.motion : Duration.zero,
                  curve: Curves.easeOutCubic,
                  left: 0,
                  right: 0,
                  top: _pill * (_NavItem.height + _NavItem.gap),
                  height: _NavItem.height,
                  child: AnimatedOpacity(
                    opacity: onPlaylist ? 0 : 1,
                    duration: _NavItem.motion,
                    curve: Curves.easeOutCubic,
                    onEnd: () => _navGone = _onPlaylist,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, d) in s.destinations.indexed)
                      _NavItem(
                        icon: !onPlaylist && i == s.selected ? d.$2 : d.$1,
                        label: d.$3,
                        selected: !onPlaylist && i == s.selected,
                        onTap: () => s.onSelect(i),
                      ),
                  ],
                ),
              ],
            ),
            if (widget.loggedIn) ...[
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 4,
                ),
                child: Divider(height: 1, color: scheme.outlineVariant),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 0, 6),
                child: Row(
                  children: [
                    SlidingSegments(
                      labels: [l.playlistsCreated, l.playlistsCollected],
                      selected: _collected ? 1 : 0,
                      onSelect: (i) => setState(() => _collected = i == 1),
                      expand: false,
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: l.createPlaylist,
                      icon: const Icon(Icons.add_rounded),
                      onPressed: _create,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: CustomScrollView(
                  controller: _scroll,
                  slivers: [
                    if (lists != null)
                      AnimatedRows<PlaylistBrief>.sliver(
                        items: lists,
                        keyOf: (p) => p.id,
                        itemBuilder: (context, p) => _SidebarPlaylist(
                          p,
                          selected: p.id == open,
                          onTap: () => s.onOpenPlaylist(p),
                          onSecondaryTap: (position) =>
                              showPlaylistMenu(context, position, p.id),
                        ),
                      ),
                  ],
                ),
              ),
            ] else
              const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
              child: Divider(height: 1, color: scheme.outlineVariant),
            ),
            _Account(widget.user, onOpenProfile: s.onOpenProfile),
          ],
        ),
      ),
    );
  }
}

/// 侧栏最底下的头像和名字。点了在光标处弹菜单：未登录时选登录方式，登录后是个人主页和退出登录。
class _Account extends StatelessWidget {
  const _Account(this.user, {required this.onOpenProfile});

  final UserInfo? user;
  final void Function(UserInfo) onOpenProfile;

  void _showMenu(BuildContext context, Offset position) {
    final l = AppLocalizations.of(context);
    final user = this.user;
    void qr(LoginKind kind) => showKanadeDialog<void>(
      context,
      builder: (_) => QrLoginDialog(kind: kind),
    );
    showContextMenu(context, position, [
      if (user == null) ...[
        ContextMenuItem(
          icon: Icons.qr_code,
          label: l.loginQq,
          onTap: () => qr(LoginKind.qq),
        ),
        ContextMenuItem(
          icon: Icons.qr_code_2,
          label: l.loginWechat,
          onTap: () => qr(LoginKind.wechat),
        ),
        ContextMenuItem(
          icon: Icons.music_note,
          label: l.loginQqMusic,
          onTap: () => qr(LoginKind.qqMusic),
        ),
        ContextMenuItem(
          icon: Icons.cookie_outlined,
          label: l.loginCookie,
          onTap: () => showKanadeDialog<void>(
            context,
            builder: (_) => const CookieLoginDialog(),
          ),
        ),
      ] else ...[
        ContextMenuItem(
          icon: Icons.person_outline,
          label: l.myProfile,
          onTap: () => onOpenProfile(user),
        ),
        ContextMenuItem(
          icon: Icons.logout_rounded,
          label: l.logout,
          destructive: true,
          onTap: () => _logout(context),
        ),
      ],
    ]);
  }

  Future<void> _logout(BuildContext context) async {
    final l = AppLocalizations.of(context);
    final auth = context.read<AuthController>();
    if (await showConfirmDialog(
      context,
      l.logoutConfirm,
      l.logout,
      icon: Icons.logout_rounded,
      danger: true,
    )) {
      await auth.logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final avatarUrl = user?.avatarUrl ?? '';
    return Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTapUp: (d) => _showMenu(context, d.globalPosition),
        onTap: () {},
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        child: SizedBox(
          height: _NavItem.height + 6,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor: scheme.surfaceContainerHigh,
                  backgroundImage: avatarUrl.isEmpty
                      ? null
                      : NetworkImage(httpsUrl(avatarUrl)),
                  child: avatarUrl.isEmpty
                      ? Icon(
                          Icons.person_outline,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        )
                      : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    user?.nickname ?? l.notLoggedIn,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: user == null
                          ? scheme.onSurfaceVariant
                          : scheme.onSurface,
                    ),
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

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  static const height = 42.0;
  static const gap = 4.0;
  static const motion = Duration(milliseconds: 300);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 选中态：白底黑字；底色由侧栏画，这里只跟着它渐变文字颜色
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(
        end: selected ? scheme.onSecondaryContainer : scheme.onSurface,
      ),
      duration: motion,
      curve: Curves.easeOutCubic,
      builder: (context, fg, _) => Padding(
        padding: const EdgeInsets.only(bottom: gap),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Icon(icon, size: 20, color: fg),
                    const SizedBox(width: 12),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarPlaylist extends StatelessWidget {
  const _SidebarPlaylist(
    this.p, {
    required this.selected,
    required this.onTap,
    required this.onSecondaryTap,
  });

  final PlaylistBrief p;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<Offset> onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    // 选中时和上面的标签一样白底黑字，底色淡入淡出
    return TweenAnimationBuilder<double>(
      tween: Tween(end: selected ? 1 : 0),
      duration: _NavItem.motion,
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => Material(
        color: scheme.secondaryContainer.withValues(alpha: t),
        borderRadius: BorderRadius.circular(12),
        animationDuration: Duration.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          onSecondaryTapUp: (d) => onSecondaryTap(d.globalPosition),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Cover(p.coverUrl, size: 36, radius: 8),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color.lerp(
                            scheme.onSurface,
                            scheme.onSecondaryContainer,
                            t,
                          ),
                        ),
                      ),
                      if (p.songCount > 0)
                        Text(
                          l.songCount(p.songCount),
                          style: TextStyle(
                            fontSize: 11,
                            color: Color.lerp(
                              scheme.onSurfaceVariant,
                              scheme.onSecondaryContainer.withValues(
                                alpha: 0.7,
                              ),
                              t,
                            ),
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
