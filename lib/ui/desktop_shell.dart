import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../data/data_ext.dart';
import '../l10n/l10n_ext.dart';
import '../library/library_controller.dart';
import '../player/player_controller.dart';
import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';
import 'desktop_queue_popup.dart';
import 'glass.dart';
import 'glass_dropdown.dart';
import 'play_pause_button.dart';
import 'player_background.dart';
import 'player_route.dart';
import 'playlist_actions.dart';
import 'quality_menu.dart';
import 'smooth_scroll.dart';
import 'song_actions.dart';
import 'widgets.dart';

/// 桌面宽屏的左侧栏：三个标签 + 我的歌单。实心卡片，不用玻璃（它不浮在内容上）。
class DesktopSidebar extends StatelessWidget {
  const DesktopSidebar({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelect,
    this.openPlaylist,
    required this.onOpenPlaylist,
  });

  static const width = 228.0;

  final List<(IconData, IconData, String)> destinations;
  final int selected;
  final ValueChanged<int> onSelect;

  /// 当前标签页最上面打开的歌单。它在侧栏里时选中底色落在它上面，三个标签都不亮。
  final String? openPlaylist;
  final void Function(PlaylistBrief) onOpenPlaylist;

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
      loggedIn: user != null,
      playlistsVersion: playlistsVersion,
    );
  }
}

class _Sidebar extends StatefulWidget {
  const _Sidebar({
    super.key,
    required this.sidebar,
    required this.loggedIn,
    required this.playlistsVersion,
  });

  final DesktopSidebar sidebar;
  final bool loggedIn;
  final int playlistsVersion;

  @override
  State<_Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<_Sidebar> {
  /// 歌单改动后重新拉取，拉到之前留着旧的，增删的行再动画进出。
  List<PlaylistBrief>? _lists;
  int _request = 0;
  bool _onPlaylist = false;

  /// 选中底色已经完全淡出。
  bool _navGone = false;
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

  /// 右键：自建歌单（“我喜欢”除外）可以改名、删除。
  Future<void> _showActions(PlaylistBrief p) async {
    final own = await context.read<LibraryController>().ownPlaylist(p.id);
    if (mounted && canEditPlaylist(own)) {
      await showPlaylistActions(context, own!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final s = widget.sidebar;
    final lists = _lists;
    final open = s.openPlaylist;
    final onPlaylist =
        open != null && (lists?.any((p) => p.id == open) ?? false);
    _onPlaylist = onPlaylist;
    // 底色完全淡出后换标签不滑，直接在新位置淡入；还没淡完就照常滑过去
    final slide = !_navGone;
    if (!onPlaylist) _navGone = false;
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
                  top: s.selected * (_NavItem.height + _NavItem.gap),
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
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                child: Text(
                  l.myPlaylists,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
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
                          onSecondaryTap: () => _showActions(p),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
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
  final VoidCallback onSecondaryTap;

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
          onSecondaryTap: onSecondaryTap,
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

/// 桌面底部整宽的玻璃播放栏：左边歌曲信息，中间播放控制和进度，右边队列和音量。
/// 玻璃里只放普通控件，并且图标颜色要显式给（玻璃层会改写继承的图标颜色）。
class DesktopPlayerBar extends StatefulWidget {
  const DesktopPlayerBar({super.key, this.barAnchor});

  static const height = 84.0;

  /// 窗口底部那条播放栏的锚点，播放页从这里变形出来。
  static final anchor = newAnchor();

  /// 另外摆一条播放栏时（比如从播放页进的歌手页）给它自己的锚点。
  static PlayerBarAnchor newAnchor() {
    late final PlayerBarAnchor a;
    a = PlayerBarAnchor(
      coverRadius: 12,
      face: (_) => Material(
        type: MaterialType.transparency,
        child: _DesktopBarContent(anchor: a, showCover: false),
      ),
    );
    return a;
  }

  /// 不给就是 [DesktopPlayerBar.anchor]。
  final PlayerBarAnchor? barAnchor;

  @override
  State<DesktopPlayerBar> createState() => _DesktopPlayerBarState();
}

class _DesktopPlayerBarState extends State<DesktopPlayerBar>
    with TickerProviderStateMixin {
  late final _anchor = widget.barAnchor ?? DesktopPlayerBar.anchor;
  late final _drag = PlayerBarDrag(_anchor, this);
  late final _visibility = Listenable.merge([_anchor.hidden, _anchor.growing]);

  @override
  Widget build(BuildContext context) {
    final hasSong = context.select<PlayerController, bool>(
      (p) => p.current != null,
    );
    final bar = GestureDetector(
      key: _anchor.barKey,
      // 栏里的空白处也要接住点击，不能漏到下面的列表上
      behavior: HitTestBehavior.opaque,
      // 点空白处打开播放页；栏里的按钮和滑条会先接住自己的点击
      onTap: hasSong ? () => PlayerRoute.open(context, anchor: _anchor) : null,
      // 按住往上拖打开播放页
      onVerticalDragUpdate: hasSong ? (d) => _drag.update(context, d) : null,
      onVerticalDragEnd: hasSong
          ? (d) => _drag.end(context, d.velocity.pixelsPerSecond.dy)
          : null,
      onVerticalDragCancel: hasSong ? () => _drag.end(context, 0) : null,
      child: SizedBox(
        height: DesktopPlayerBar.height,
        // 变形开头玻璃跟着长成播放页的形状，栏里的内容这时由转场层画
        child: PlayerBarGrowth(
          anchor: _anchor,
          builder: (growing, shapeT) => GlassContainer(
            useOwnLayer: true,
            settings: KanadeGlass.navigationSettings(context),
            quality: KanadeGlass.navigationQuality,
            shape: LiquidRoundedRectangle(
              borderRadius: PlayerMorph.radiusAt(
                DesktopPlayerBar.height,
                shapeT,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Opacity(
              opacity: growing ? 0 : 1,
              child: PlayerBarGrowth.pin(
                Material(
                  type: MaterialType.transparency,
                  child: hasSong
                      ? _DesktopBarContent(anchor: _anchor, showCover: true)
                      : const _DesktopBarIdle(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // 播放页盖在上面时由转场层画它，这里藏起来；变形开头只留长大的玻璃
    return ListenableBuilder(
      listenable: _visibility,
      child: bar,
      builder: (_, bar) => Opacity(
        opacity: _anchor.hidden.value && _anchor.growing.value == null ? 0 : 1,
        child: bar,
      ),
    );
  }
}

/// 播放栏里的内容。[showCover] 为 false 时是变形转场画的副本，封面由转场层单独飞。
class _DesktopBarContent extends StatelessWidget {
  const _DesktopBarContent({required this.anchor, required this.showCover});

  final PlayerBarAnchor anchor;
  final bool showCover;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerController>();
    final song = p.current;
    if (song == null) return const SizedBox.shrink();
    prefetchPlayerArt(context, song);
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final liked = context.select<LibraryController, bool>(
      (c) => c.isLiked(song),
    );
    final muted = scheme.onSurfaceVariant;

    return Padding(
      // 两端是半圆，内容往里收一点
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          SizedBox(
            width: 300,
            child: Row(
              children: [
                // 封面和歌名的点击交给外层播放栏打开播放页，不画水波纹
                showCover
                    ? KeyedSubtree(
                        key: anchor.coverKey,
                        child: Cover(song.coverUrl, size: 54, radius: 12),
                      )
                    : const SizedBox.square(dimension: 54),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        p.error == null
                            ? singerNames(song)
                            : playerErrorText(l, p.error!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: p.error != null ? scheme.error : muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: switch (p.mode) {
                        PlayMode.sequence => l.modeSequence,
                        PlayMode.repeatOne => l.modeRepeatOne,
                        PlayMode.shuffle => l.modeShuffle,
                      },
                      onPressed: p.cycleMode,
                      icon: Icon(
                        switch (p.mode) {
                          PlayMode.sequence => Icons.repeat_rounded,
                          PlayMode.repeatOne => Icons.repeat_one_rounded,
                          PlayMode.shuffle => Icons.shuffle_rounded,
                        },
                        size: 20,
                        color: p.mode == PlayMode.sequence
                            ? muted
                            : scheme.onSurface,
                      ),
                    ),
                    IconButton(
                      onPressed: p.previous,
                      icon: Icon(
                        Icons.skip_previous_rounded,
                        color: scheme.onSurface,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 4),
                    PlayPauseButton(
                      dimension: 44,
                      playing: p.playing,
                      loading: p.loading || p.buffering,
                      onPressed: p.toggle,
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: p.next,
                      icon: Icon(
                        Icons.skip_next_rounded,
                        color: scheme.onSurface,
                        size: 26,
                      ),
                    ),
                    // 和左边的播放模式一样宽，播放键落在正中
                    IconButton(
                      tooltip: liked ? l.unlike : l.like,
                      onPressed: () => toggleLike(context, song),
                      icon: Icon(
                        liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 20,
                        color: liked ? scheme.primary : muted,
                      ),
                    ),
                  ],
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: const _ProgressRow(),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 300,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(child: _QualityButton(color: muted)),
                DesktopQueueButton(color: muted),
                const SizedBox(width: 4),
                _VolumeControl(iconColor: muted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 还没放过歌时的播放栏：占位封面、提示文字和不能点的播放键。
class _DesktopBarIdle extends StatelessWidget {
  const _DesktopBarIdle();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          SizedBox(
            width: 300,
            child: Row(
              children: [
                const Cover('', size: 54, radius: 12),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    AppLocalizations.of(context).nothingPlaying,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const IconButton(
                  onPressed: null,
                  icon: Icon(Icons.skip_previous_rounded, size: 26),
                ),
                const SizedBox(width: 4),
                SizedBox.square(
                  dimension: 44,
                  child: IconButton.filled(
                    padding: EdgeInsets.zero,
                    onPressed: null,
                    icon: Icon(Icons.play_arrow_rounded, color: muted),
                  ),
                ),
                const SizedBox(width: 4),
                const IconButton(
                  onPressed: null,
                  icon: Icon(Icons.skip_next_rounded, size: 26),
                ),
              ],
            ),
          ),
          const SizedBox(width: 300),
        ],
      ),
    );
  }
}

/// 播放栏右边、队列左边的音质按钮，点开往上长出 [GlassDropdown]，只列这首歌能放的档位。
class _QualityButton extends StatefulWidget {
  const _QualityButton({required this.color});

  final Color color;

  @override
  State<_QualityButton> createState() => _QualityButtonState();
}

class _QualityButtonState extends State<_QualityButton> {
  final _menu = GlobalKey<GlassDropdownState<Quality?>>();

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerController>();
    final l = AppLocalizations.of(context);
    final options = p.qualityOptions.where((o) => o.available).toList();
    final shown = shownQuality(p, options);
    final label = shown == null ? l.quality : qualityLabel(l, shown);
    final error = p.qualitiesError;
    final VoidCallback? onTap = p.qualitiesLoading
        ? null
        : error != null
        ? p.refreshQualities
        : options.isEmpty
        ? null
        : () => _menu.currentState?.open();
    return Tooltip(
      message: p.qualitiesLoading
          ? l.qualityLoading
          : error != null
          ? l.qualityFailedRetry
          : options.isEmpty
          ? l.qualityNoneForSong
          : '${l.quality} · $label',
      child: InkWell(
        onTap: onTap,
        // 和 GlassDropdown 的按钮同样大小、同样圆角，点下去的水波纹正好是玻璃长出来的形状
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: GlassDropdown<Quality?>(
            key: _menu,
            title: l.quality,
            values: [for (final o in options) o.quality],
            selected: shown,
            label: (q) => q == null ? '' : qualityLabel(l, q),
            onSelected: (q) {
              if (q != null) unawaited(p.setQuality(q));
            },
            child: SizedBox(
              height: 20,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: widget.color,
                      ),
                    ),
                  ),
                  if (p.qualitiesLoading)
                    Padding(
                      padding: const EdgeInsets.only(left: 5),
                      child: SizedBox.square(
                        dimension: 10,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          color: widget.color,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 进度条 + 两侧时间。拖动时只改本地值，松手才 seek。
class _ProgressRow extends StatefulWidget {
  const _ProgressRow();

  @override
  State<_ProgressRow> createState() => _ProgressRowState();
}

class _ProgressRowState extends State<_ProgressRow> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final p = context.read<PlayerController>();
    final total = context.select<PlayerController, Duration>((p) => p.duration);
    final chorusMs = context.select<PlayerController, int?>(
      (p) => p.chorus?.startMs,
    );
    final scheme = Theme.of(context).colorScheme;
    final timeStyle = TextStyle(
      fontSize: 11,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return ValueListenableBuilder(
      valueListenable: p.position,
      builder: (context, pos, _) {
        final ms = total.inMilliseconds;
        final value =
            _drag ??
            (ms == 0 ? 0.0 : (pos.inMilliseconds / ms).clamp(0.0, 1.0));
        return Row(
          children: [
            SizedBox(
              width: 40,
              child: Text(
                formatDuration(Duration(milliseconds: (value * ms).round())),
                textAlign: TextAlign.right,
                style: timeStyle,
              ),
            ),
            Expanded(
              child: _ThinSlider(
                value: value,
                color: scheme.primary,
                mark: chorusMs != null && chorusMs < ms ? chorusMs / ms : null,
                onChanged: (v) => setState(() => _drag = v),
                onChangeEnd: (v) {
                  p.seek(Duration(milliseconds: (v * ms).round()));
                  setState(() => _drag = null);
                },
              ),
            ),
            SizedBox(
              width: 40,
              child: Text(formatDuration(total), style: timeStyle),
            ),
          ],
        );
      },
    );
  }
}

/// 播放栏右边的音量。点图标静音，再点回到静音前的音量。
/// 鼠标悬停在圆点上或拖动时，圆点正上方浮出一个玻璃气泡显示音量。
class _VolumeControl extends StatefulWidget {
  const _VolumeControl({required this.iconColor});

  final Color iconColor;

  @override
  State<_VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends State<_VolumeControl>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const _sliderWidth = 110.0;
  static const _sliderPadding = 8.0;

  /// 高度正好是两倍圆角、圆角和 [GlassDropdown] 的按钮一样，Windows 上不多编 shader。
  static const _bubbleSize = Size(48, 36);
  static const _bubbleRadius = 18.0;
  static const _bubbleGap = 6.0;
  static const _thumbRadius = 5.0;

  /// 鼠标离圆点圆心这么近就算悬停在圆点上，比圆点本身大一圈好对准。
  static const _thumbHoverRadius = 10.0;

  /// 静音前的音量。音量 0 会存下来，这个也得存，不然重启后取消静音只能猜。
  static const _unmutedVolumeKey = 'volume_before_mute';

  final _sliderKey = GlobalKey();
  final _portal = OverlayPortalController();
  late final _shown = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 120),
  );
  bool _inside = false;
  bool _hovering = false;
  bool _dragging = false;

  /// 点图标静音/取消静音时，音量（声音和音量条一起）滑到目标值，不一下跳过去。
  late final _ramp = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  )..addListener(_onRamp);
  double _rampFrom = 0;
  double _rampTo = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shown.dispose();
    _ramp.dispose();
    super.dispose();
  }

  void _onRamp() {
    final t = Curves.easeOutCubic.transform(_ramp.value);
    unawaited(
      context.read<PlayerController>().setVolume(
        _rampFrom + (_rampTo - _rampFrom) * t,
      ),
    );
  }

  /// 滑动途中按目标算，图标一点下去就换。
  bool _muted(double volume) => _ramp.isAnimating ? _rampTo == 0 : volume == 0;

  // 气泡位置是 build 时按音量条上一帧的布局算的；窗口大小变了，等这帧排好版再重算
  @override
  void didChangeMetrics() {
    if (!_portal.isShowing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _portal.isShowing) setState(() {});
    });
  }

  /// 圆点圆心离音量条左边的距离。Slider 给了 padding 时轨道占满 padding 里面的宽度。
  static double _thumbX(double volume) =>
      _sliderPadding + volume / 100 * (_sliderWidth - _sliderPadding * 2);

  bool _overThumb(Offset local) {
    final box = _sliderKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return false;
    final volume = context.read<PlayerController>().volume;
    final center = Offset(_thumbX(volume), box.size.height / 2);
    return (local - center).distance <= _thumbHoverRadius;
  }

  void _update({bool? hovering, bool? dragging}) {
    final was = _hovering || _dragging;
    _hovering = hovering ?? _hovering;
    _dragging = dragging ?? _dragging;
    if (was == (_hovering || _dragging)) return;
    if (_hovering || _dragging) {
      if (!_portal.isShowing) setState(_portal.show);
      unawaited(_shown.forward());
    } else {
      unawaited(
        _shown.reverse().orCancel.then((_) {
          if (mounted && _portal.isShowing) setState(_portal.hide);
        }, onError: (_) {}),
      );
    }
  }

  void _toggleMute(PlayerController p) {
    final double target;
    if (!_muted(p.volume)) {
      // 取消静音还没滑完又点了静音，记下要回到的音量而不是半路的值
      final before = _ramp.isAnimating ? _rampTo : p.volume;
      api.setPref(key: _unmutedVolumeKey, value: before.toStringAsFixed(1));
      target = 0;
    } else {
      final saved = double.tryParse(api.getPref(key: _unmutedVolumeKey) ?? '');
      // 没点过静音、是拖到 0 的，别一下回到最响
      target = saved ?? 50;
    }
    setState(() {
      _rampFrom = p.volume;
      _rampTo = target;
    });
    unawaited(_ramp.forward(from: 0));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.read<PlayerController>();
    final volume = context.select<PlayerController, double>((p) => p.volume);
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final muted = _muted(volume);
    return OverlayPortal(
      overlayLocation: OverlayChildLocation.rootOverlay,
      controller: _portal,
      overlayChildBuilder: (context) => _buildBubble(context, volume),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: muted ? l.unmute : l.mute,
            onPressed: () => _toggleMute(p),
            iconSize: 20,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tight(const Size.square(32)),
            // 换图标时旧的缩小淡出，新的带一点回弹弹出来
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              // 回弹只给缩放，透明度不能冲过 1
              transitionBuilder: (child, animation) => ScaleTransition(
                scale: Tween(begin: 0.5, end: 1.0).animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutBack,
                    reverseCurve: Curves.easeInCubic,
                  ),
                ),
                child: FadeTransition(
                  opacity: CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOut,
                    reverseCurve: Curves.easeIn,
                  ),
                  child: child,
                ),
              ),
              child: Icon(
                muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                key: ValueKey(muted),
                color: widget.iconColor,
              ),
            ),
          ),
          MouseRegion(
            onEnter: (_) => _inside = true,
            onHover: (e) => _update(hovering: _overThumb(e.localPosition)),
            onExit: (_) {
              _inside = false;
              _update(hovering: false);
            },
            child: SizedBox(
              key: _sliderKey,
              width: _sliderWidth,
              child: _ThinSlider(
                value: volume / 100,
                color: scheme.onSurface,
                label: l.volume,
                onChangeStart: (_) {
                  _ramp.stop();
                  _update(dragging: true);
                },
                onChanged: (v) => p.setVolume(v * 100),
                // 拖动时圆点跟着鼠标，松手时鼠标还在音量条上就还在圆点上
                onChangeEnd: (_) => _update(hovering: _inside, dragging: false),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBubble(BuildContext context, double volume) {
    final overlay =
        Overlay.of(context, rootOverlay: true).context.findRenderObject()
            as RenderBox?;
    final slider = _sliderKey.currentContext?.findRenderObject() as RenderBox?;
    if (overlay == null || slider == null || !slider.hasSize) {
      return const SizedBox.shrink();
    }
    final thumb = slider.localToGlobal(
      Offset(_thumbX(volume), slider.size.height / 2),
      ancestor: overlay,
    );
    final dpr = View.of(context).devicePixelRatio;
    double snap(double x) => (x * dpr).roundToDouble() / dpr;
    final scheme = Theme.of(context).colorScheme;
    final settings = KanadeGlass.surfaceSettings(
      context,
      quality: KanadeGlass.navigationQuality,
    ).copyWith(glassColor: scheme.surfaceContainerHigh.withValues(alpha: 0.82));
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            left: snap(thumb.dx - _bubbleSize.width / 2),
            top: snap(
              thumb.dy - _thumbRadius - _bubbleGap - _bubbleSize.height,
            ),
            width: _bubbleSize.width,
            height: _bubbleSize.height,
            child: AnimatedBuilder(
              animation: _shown,
              builder: (context, child) => GlassContainer(
                useOwnLayer: true,
                settings: GlassDropdownState.dissolve(
                  settings,
                  1 - _shown.value,
                ),
                quality: KanadeGlass.navigationQuality,
                shape: const LiquidRoundedRectangle(
                  borderRadius: _bubbleRadius,
                ),
                child: Opacity(opacity: _shown.value, child: child),
              ),
              child: Center(
                child: _RollingNumber(
                  value: volume.round(),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 数字变化时每一位单独滚动：变大时新数字从下面滚上来，变小时从上面滚下来。
class _RollingNumber extends StatefulWidget {
  const _RollingNumber({required this.value, required this.style});

  final int value;
  final TextStyle style;

  @override
  State<_RollingNumber> createState() => _RollingNumberState();
}

class _RollingNumberState extends State<_RollingNumber> {
  /// 每一位（从右数第几位）上次变的时候往哪滚：1 是变大，新数字从下面滚上来。
  final _dirs = <int, double>{};

  /// 滚出去的数字一离开就定下方向，之后来回拖也不再掉头。
  final _exitDirs = Expando<double>();

  @override
  void didUpdateWidget(_RollingNumber old) {
    super.didUpdateWidget(old);
    if (widget.value == old.value) return;
    final dir = widget.value > old.value ? 1.0 : -1.0;
    final now = '${widget.value}';
    final before = '${old.value}';
    for (var place = 1; place <= now.length; place++) {
      if (place > before.length ||
          now[now.length - place] != before[before.length - place]) {
        _dirs[place] = dir;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final digits = '${widget.value}';
    return ClipRect(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [for (var i = 0; i < digits.length; i++) _digit(digits, i)],
      ),
    );
  }

  Widget _digit(String digits, int i) {
    final place = digits.length - i;
    final dir = _dirs[place] ?? 1.0;
    final text = Text(digits[i], key: ValueKey(digits[i]), style: widget.style);
    // 按从右数第几位给 key，位数变了个位也还是原来那一格
    return KeyedSubtree(
      key: ValueKey(place),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        // 按引用认新数字：3→4→3 时滚出去的旧 3 和新 3 的 key 一样
        transitionBuilder: (child, animation) => SlideTransition(
          position: Tween(
            begin: Offset(
              0,
              identical(child, text) ? dir : (_exitDirs[child] ??= -dir),
            ),
            end: Offset.zero,
          ).animate(animation),
          child: FadeTransition(opacity: animation, child: child),
        ),
        child: text,
      ),
    );
  }
}

class _ThinSlider extends StatelessWidget {
  const _ThinSlider({
    required this.value,
    required this.color,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.label,
    this.mark,
  });

  final double value;
  final Color color;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;
  final String? label;

  /// 轨道里标一个小点的位置（0–1），进度条用来标高潮开始处。
  final double? mark;

  @override
  Widget build(BuildContext context) {
    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: color,
        inactiveTrackColor: Theme.of(context).colorScheme.onSurface
            .withValues(alpha: 0.16),
        thumbColor: color,
        overlayShape: SliderComponentShape.noOverlay,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
        trackShape: mark == null
            ? const RoundedRectSliderTrackShape()
            : _MarkedTrackShape(mark!),
      ),
      child: Slider(
        value: value,
        onChanged: onChanged,
        onChangeStart: onChangeStart,
        onChangeEnd: onChangeEnd,
        semanticFormatterCallback: label == null
            ? null
            : (v) => '$label ${(v * 100).round()}',
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
    );
  }
}

/// 在轨道里画一个和轨道等高、约两倍宽的小胶囊，比底色亮一档；已播放处用深色。
class _MarkedTrackShape extends RoundedRectSliderTrackShape {
  const _MarkedTrackShape(this.mark);

  final double mark;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final x = rect.left + rect.width * mark;
    final h = rect.height;
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(x, rect.center.dy),
          width: h * 1.8,
          height: h,
        ),
        Radius.circular(h / 2),
      ),
      Paint()
        ..color = x <= thumbCenter.dx
            ? Colors.black.withValues(alpha: 0.25)
            : sliderTheme.inactiveTrackColor!.withValues(alpha: 0.45),
    );
  }
}
