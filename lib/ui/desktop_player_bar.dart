import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';

import '../data/data_ext.dart';
import '../l10n/l10n_ext.dart';
import '../library/library_controller.dart';
import '../player/player_controller.dart';
import '../settings/audio_settings.dart';
import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';
import 'bar_footer.dart';
import 'desktop_queue_popup.dart';
import 'glass.dart';
import 'glass_dropdown.dart';
import 'play_pause_button.dart';
import 'player_background.dart';
import 'player_route.dart';
import 'quality_menu.dart';
import 'song_actions.dart';
import 'widgets.dart';

/// 桌面底部整宽的玻璃播放栏：左边歌曲信息，中间播放控制和进度，右边队列和音量。
/// 玻璃里只放普通控件，并且图标颜色要显式给（玻璃层会改写继承的图标颜色）。
class DesktopPlayerBar extends StatefulWidget {
  const DesktopPlayerBar({
    super.key,
    this.barAnchor,
    this.footer,
    this.footerExtent = 0,
  });

  static const height = 76.0;

  /// 两侧栏位的宽度。栏变窄时两侧先收，给中间那排播放按钮（约 244）留够地方。
  static double _sideWidth(BoxConstraints c) =>
      ((c.maxWidth - 36 - 244) / 2).clamp(0.0, 300.0);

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

  /// 栏底下长出来的一排按钮（见 [BarFooter]），栏的高度加上 [footerExtent]。
  final Widget? footer;
  final double footerExtent;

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
    final footer = widget.footer;
    final footerExtent = footer == null ? 0.0 : widget.footerExtent;
    _anchor.footer = footerExtent;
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
        height: DesktopPlayerBar.height + footerExtent,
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
            child: PlayerBarGrowth.pin(
              Material(
                type: MaterialType.transparency,
                child: Stack(
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: DesktopPlayerBar.height,
                      child: Opacity(
                        opacity: growing ? 0 : 1,
                        child: hasSong
                            ? _DesktopBarContent(
                                anchor: _anchor,
                                showCover: true,
                              )
                            : const _DesktopBarIdle(),
                      ),
                    ),
                    if (footer != null && footerExtent > 0)
                      BarFooterSlot(
                        extent: footerExtent,
                        anchor: _anchor,
                        child: footer,
                      ),
                  ],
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

    return LayoutBuilder(
      builder: (context, c) => Padding(
        // 两端是半圆，内容往里收一点
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(
          children: [
            SizedBox(
              width: DesktopPlayerBar._sideWidth(c),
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
              width: DesktopPlayerBar._sideWidth(c),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: KanadeGlass.liveBackdrop(
                      child: _QualityButton(color: muted),
                    ),
                  ),
                  KanadeGlass.liveBackdrop(
                    child: DesktopQueueButton(color: muted),
                  ),
                  const SizedBox(width: 4),
                  _VolumeControl(iconColor: muted),
                ],
              ),
            ),
          ],
        ),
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
    return LayoutBuilder(
      builder: (context, c) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(
          children: [
            SizedBox(
              width: DesktopPlayerBar._sideWidth(c),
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
            SizedBox(width: DesktopPlayerBar._sideWidth(c)),
          ],
        ),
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
  static const _duration = Duration(milliseconds: 260);
  static const _curve = Curves.easeOutCubic;

  final _menu = GlobalKey<GlassDropdownState<Quality?>>();

  /// 切歌时档位列表和实际音质都会先清空，加载期间沿用上一个档位，没降级就不换字
  Quality? _held;

  /// 只按新内容的尺寸排版，旧内容叠在上面退场，宽度交给外层 AnimatedSize 过渡
  static Widget _layout(Widget? current, List<Widget> previous) => Stack(
    alignment: Alignment.centerLeft,
    clipBehavior: Clip.none,
    children: [
      for (final child in previous) Positioned(left: 0, child: child),
      ?current,
    ],
  );

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerController>();
    final l = AppLocalizations.of(context);
    final options = p.qualityOptions.where((o) => o.available).toList();
    final shown =
        shownQuality(p, options) ??
        (p.loading || p.qualitiesLoading ? _held : null);
    _held = shown;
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
              child: AnimatedSize(
                duration: _duration,
                curve: _curve,
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: ClipRect(
                        child: AnimatedSwitcher(
                          duration: _duration,
                          switchInCurve: _curve,
                          switchOutCurve: _curve,
                          layoutBuilder: _layout,
                          // 新字从下面滑上来，旧字往上滑走
                          transitionBuilder: (child, animation) {
                            final incoming = child.key == ValueKey(label);
                            return SlideTransition(
                              position: Tween(
                                begin: Offset(0, incoming ? 0.8 : -0.8),
                                end: Offset.zero,
                              ).animate(animation),
                              child: FadeTransition(
                                opacity: animation,
                                child: child,
                              ),
                            );
                          },
                          child: Text(
                            label,
                            key: ValueKey(label),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: widget.color,
                            ),
                          ),
                        ),
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: _duration,
                      switchInCurve: _curve,
                      switchOutCurve: _curve,
                      layoutBuilder: _layout,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(scale: animation, child: child),
                      ),
                      child: p.qualitiesLoading
                          ? Padding(
                              key: const ValueKey(true),
                              padding: const EdgeInsets.only(left: 5),
                              child: SizedBox.square(
                                dimension: 10,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.5,
                                  color: widget.color,
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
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
    context.read<AudioSettings>().setVolume(
      _rampFrom + (_rampTo - _rampFrom) * t,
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
    final volume = context.read<AudioSettings>().volume;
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

  void _toggleMute(AudioSettings a) {
    final double target;
    if (!_muted(a.volume)) {
      // 取消静音还没滑完又点了静音，记下要回到的音量而不是半路的值
      final before = _ramp.isAnimating ? _rampTo : a.volume;
      api.setPref(key: _unmutedVolumeKey, value: before.toStringAsFixed(1));
      target = 0;
    } else {
      final saved = double.tryParse(api.getPref(key: _unmutedVolumeKey) ?? '');
      // 没点过静音、是拖到 0 的，别一下回到最响
      target = saved ?? 50;
    }
    setState(() {
      _rampFrom = a.volume;
      _rampTo = target;
    });
    unawaited(_ramp.forward(from: 0));
  }

  @override
  Widget build(BuildContext context) {
    final audio = context.read<AudioSettings>();
    final volume = context.select<AudioSettings, double>((a) => a.volume);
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
            onPressed: () => _toggleMute(audio),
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
                onChanged: (v) => audio.setVolume(v * 100),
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
