import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'baked_shadow.dart';
import 'bar_footer.dart';
import 'glass.dart';
import 'mini_player.dart';
import 'widgets.dart';

/// 手机布局底部导航栏和播放条的动画状态。由外壳持有，宽窄布局来回切换时不丢。
class MobileChromeMotion {
  MobileChromeMotion(TickerProvider vsync)
    : _merge = _Edges(vsync),
      _splitLeft = AnimationController.unbounded(vsync: vsync),
      _splitRight = AnimationController.unbounded(vsync: vsync),
      shift = AnimationController.unbounded(vsync: vsync),
      _bump = AnimationController.unbounded(vsync: vsync),
      _fuse = _Edges(vsync),
      _drop = _Edges(vsync),
      absorb = AnimationController.unbounded(vsync: vsync),
      navFace = AnimationController(vsync: vsync, value: 1),
      appear = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 640),
        value: 1,
      );

  /// 手机上滚动页面时播放条收成导航栏右边的圆球，只有点圆球才恢复。
  bool collapsed = false;
  bool _hadSong = false;
  double _scrolled = 0;

  /// 收起的第一段：播放条往下移、收窄，融进导航栏（每条边 0 原位，1 导航栏胶囊的位置）。
  final _Edges _merge;

  /// 第二段：融进去的那块从导航栏胶囊右端被拉出来成圆球（0 和胶囊重合，1 圆球的位置）。
  /// 右边先鼓出去，左边跟过去，离开胶囊时粘连拉出细脖子再断开。
  final AnimationController _splitLeft, _splitRight;

  /// 左边从胶囊右端那截（圆球大小）起步，而不是从胶囊左端：收起时只走这一小段，不在胶囊里干等。
  /// 展开时换回从胶囊左端算，左边一路扫回去，播放条升起来时跟着往左展开。
  bool _leftFromCap = false;

  /// 上一帧导航栏胶囊的宽度，左边换起点时用来换算进度。
  double _pillWidth = 0;

  /// 导航栏往左让出圆球位置的程度（0 居中，1 和圆球一起居中）。
  final AnimationController shift;

  /// 播放条落进来时导航栏被压扁往下沉（正），被拉出来时往上拉长（负），静止是 0。
  final AnimationController _bump;

  /// 进二级页面的第一段：播放条融进导航栏（每条边 0 原位，1 到导航栏胶囊的位置）。
  /// 四条边各挂一根弹簧：往哪边走哪条边先到，另一条慢半拍跟上，像橡皮筋。
  final _Edges _fuse;

  /// 第二段：融合后的那一块落成底部的胶囊（每条边 0 导航栏胶囊，1 底部胶囊）。
  final _Edges _drop;

  /// 导航栏被吸进播放条的程度（0 原样，1 缩小贴着播放条）。返回时用弹簧，冒出来会冲过头弹一下。
  final AnimationController absorb;

  /// 导航栏上图标和文字的显示程度。
  final AnimationController navFace;

  /// 播放条第一次出现：从导航栏右端分裂出来。
  final AnimationController appear;

  double _shapeTarget = 0;
  int _shapeRun = 0;
  bool _nestedShown = false;
  int _nestedRun = 0;
  bool _disposed = false;

  Listenable get animation => Listenable.merge([
    ..._merge.all,
    _splitLeft,
    _splitRight,
    shift,
    _bump,
    ..._fuse.all,
    ..._drop.all,
    absorb,
    navFace,
    appear,
  ]);

  // 往下融：左右两边比下边晚、也软，先被拉长再被吸窄；上边最软最晚，落进去时压扁
  static final _mergeSide = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 480,
    ratio: 0.72,
  );
  static final _mergeTrail = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 340,
    ratio: 0.62,
  );
  // 圆球被拉出来：右边先鼓出去，到位时冲过头弹一下；
  // 左边不冲过头，不然中间那截断开以后又会粘回导航栏
  static final _splitLead = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 620,
    ratio: 0.6,
  );
  static final _splitTrail = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 560,
    ratio: 0.95,
  );
  // 缩回去时左边不能冲过头，不然会从导航栏左边鼓出来
  static final _splitBack = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 720,
    ratio: 1,
  );
  // 展开时播放条从导航栏里升起来，起步要快，不然圆球吸回去以后会停一下
  static final _rise = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 700,
    ratio: 0.7,
  );
  static final _settle = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 360,
    ratio: 0.95,
  );
  static final _shiftSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 400,
    ratio: 0.8,
  );
  static final _bumpSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 520,
    ratio: 0.42,
  );

  // 进二级页面的边弹簧：前导边硬一点先到，后跟边软一点、晚一点出发
  static final _lead = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 520,
    ratio: 0.72,
  );
  static final _trail = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 260,
    ratio: 0.66,
  );
  static final _dropLead = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 560,
    ratio: 0.68,
  );
  static final _dropTrail = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 240,
    ratio: 0.6,
  );
  static final _side = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 480,
    ratio: 0.75,
  );
  static final _navBounce = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 420,
    ratio: 0.58,
  );

  void dispose() {
    _disposed = true;
    _merge.dispose();
    _splitLeft.dispose();
    _splitRight.dispose();
    shift.dispose();
    _bump.dispose();
    _fuse.dispose();
    _drop.dispose();
    absorb.dispose();
    navFace.dispose();
    appear.dispose();
  }

  TickerFuture _springTo(
    AnimationController c,
    double target,
    SpringDescription spring,
  ) => c.animateWith(SpringSimulation(spring, c.value, target, c.velocity));

  /// 每次构建外壳时调用，按有没有歌、在不在二级页面开始对应的动画。
  void sync({required bool hasSong, required bool nested}) {
    if (hasSong && !_hadSong) {
      collapsed = touchPlatform;
      _shapeTarget = collapsed ? 1 : 0;
      _shapeRun++;
      _merge.value = shift.value = _shapeTarget;
      _splitLeft.value = _splitRight.value = _shapeTarget;
      _nestedShown = nested;
      _fuse.value = _drop.value = absorb.value = nested ? 1 : 0;
      navFace.value = nested ? 0 : 1;
      appear.forward(from: 0);
    }
    _hadSong = hasSong;
    final target = collapsed ? 1.0 : 0.0;
    if (target != _shapeTarget) {
      _shapeTarget = target;
      _runShape(target == 1);
    }
    if (nested != _nestedShown) {
      _nestedShown = nested;
      _runNested(nested);
    }
  }

  /// 收起：播放条一边往下一边收窄，融进导航栏，下边先冲下去，左右两边和上边一个比一个晚、一个比一个软，
  /// 落进去时导航栏被压一下；上边快落定时那块玻璃的右边从导航栏右端鼓出去，像导航栏被拉长，
  /// 左边从胶囊右端那截跟过去，离开胶囊时粘连拉出细脖子断开成圆球。导航栏从一开始就往左让。
  /// 展开：圆球的左边伸回导航栏、一路扫回胶囊左端，右边跟着被吸回去，还没吸完播放条就从导航栏上面升起来，
  /// 导航栏被往上带一下。
  Future<void> _runShape(bool collapse) async {
    final run = ++_shapeRun;
    bool live() => !_disposed && run == _shapeRun;
    Future<bool> wait(int ms) async {
      await Future<void>.delayed(Duration(milliseconds: ms));
      return live();
    }

    if (collapse) {
      _springTo(_merge.bottom, 1, _lead);
      _springTo(shift, 1, _shiftSpring);
      if (!await wait(15)) return;
      _springTo(_merge.left, 1, _mergeSide);
      _springTo(_merge.right, 1, _mergeSide);
      if (!await wait(25)) return;
      final top = _merge.top.value;
      _springTo(_merge.top, 1, _mergeTrail);
      unawaited(() async {
        if (await _reached(_merge.top, top, 1, 0.6, live)) _kick(28);
      }());
      if (!await _reached(_merge.top, top, 1, 0.7, live)) return;
      final right = _splitRight.value;
      _springTo(_splitRight, 1, _splitLead);
      // 鼓出去一截以后上下边已经贴住导航栏胶囊，左边换到胶囊右端起步的那一下藏在胶囊里
      if (!await _reached(_splitRight, right, 1, 0.4, live)) return;
      if (_splitLeft.value <= 0) _leftFromCap = true;
      _springTo(_splitLeft, 1, _splitTrail);
    } else {
      _springTo(shift, 0, _shiftSpring);
      if (_leftFromCap) {
        // 换回从胶囊左端算，左边停在原地
        final w = _pillWidth;
        final x =
            w -
            MobileChrome._circleSize +
            _splitLeft.value *
                (MobileChrome._circleSize + MobileChrome._circleGap);
        _leftFromCap = false;
        _splitLeft.value = x / (w + MobileChrome._circleGap);
      }
      _springTo(_splitLeft, 0, _splitBack);
      if (!await wait(15)) return;
      final right = _splitRight.value;
      _springTo(_splitRight, 0, _splitLead);
      if (!await _reached(_splitRight, right, 0, 0.75, live)) return;
      _kick(-20);
      _springTo(_merge.top, 0, _rise);
      if (!await wait(15)) return;
      _springTo(_merge.left, 0, _mergeSide);
      _springTo(_merge.right, 0, _mergeSide);
      if (!await wait(25)) return;
      // 下边不冲过头：播放条被压矮时封面会跟着放大，最后会一涨一缩
      _springTo(_merge.bottom, 0, _settle);
    }
  }

  /// 给导航栏一下冲量，它自己弹几下回到原样。
  void _kick(double velocity) => _bump.animateWith(
    SpringSimulation(_bumpSpring, _bump.value, 0, _bump.velocity + velocity),
  );

  /// 进二级页面：播放条融进导航栏（导航栏缩小着被吸进去，两块玻璃粘成一块），
  /// 融到一半就往底部落。往下走时下边先到，上边慢半拍；圆球展开时左边先冲出去。
  /// 退出来倒着走：上边先往上，分出来以后导航栏带着回弹冒出来。
  /// 半路又切回去时，新的一轮从每条边当前的位置和速度接着走。
  Future<void> _runNested(bool nested) async {
    final run = ++_nestedRun;
    bool live() => !_disposed && run == _nestedRun;
    Future<bool> wait(int ms) async {
      await Future<void>.delayed(Duration(milliseconds: ms));
      return live();
    }

    final round = _shapeTarget == 1;
    if (nested) {
      _springTo(_fuse.bottom, 1, _lead);
      _springTo(_fuse.left, 1, round ? _lead : _side);
      _springTo(_fuse.right, 1, round ? _trail : _side);
      unawaited(_absorbNav(run));
      if (!await wait(20)) return;
      final top = _fuse.top.value;
      _springTo(_fuse.top, 1, _trail);
      if (!await _reached(_fuse.top, top, 1, 0.55, live)) return;
      _springTo(_drop.bottom, 1, _dropLead);
      _springTo(_drop.left, 1, _side);
      _springTo(_drop.right, 1, _side);
      if (!await _reached(_fuse.top, top, 1, 0.6, live)) return;
      _springTo(_drop.top, 1, _dropTrail);
    } else {
      absorb.stop();
      navFace.stop();
      _springTo(_drop.top, 0, _dropLead);
      _springTo(_drop.left, 0, _side);
      _springTo(_drop.right, 0, _side);
      if (!await wait(30)) return;
      final bottom = _drop.bottom.value;
      _springTo(_drop.bottom, 0, _dropTrail);
      if (!await _reached(_drop.bottom, bottom, 0, 0.5, live)) return;
      final top = _fuse.top.value;
      _springTo(_fuse.top, 0, _lead);
      _springTo(_fuse.left, 0, round ? _trail : _side);
      _springTo(_fuse.right, 0, round ? _lead : _side);
      if (!await _reached(_drop.bottom, bottom, 0, 0.55, live)) return;
      _springTo(_fuse.bottom, 0, _trail);
      if (!await _reached(_fuse.top, top, 0, 0.5, live)) return;
      _springTo(absorb, 0, _navBounce);
      navFace.animateTo(
        1,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// 进二级页面时导航栏缩小着被吸进去，图标稍晚一点淡掉。
  Future<void> _absorbNav(int run) async {
    await Future<void>.delayed(const Duration(milliseconds: 40));
    if (_disposed || run != _nestedRun) return;
    absorb.animateTo(
      1,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeInCubic,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (_disposed || run != _nestedRun) return;
    navFace.animateTo(0, duration: const Duration(milliseconds: 220));
  }

  /// 等 [c] 从 [from] 往 [to] 走到 [at] 成。它停下了、或者又开始了新的一轮，也不再等。
  /// 返回这一轮（[live]）是否还有效。
  Future<bool> _reached(
    AnimationController c,
    double from,
    double to,
    double at,
    bool Function() live,
  ) async {
    bool hit() =>
        (to - from).abs() < 1e-6 || (c.value - from) / (to - from) >= at;
    if (!hit() && c.isAnimating) {
      final done = Completer<void>();
      void check() {
        if (!live() || hit() || !c.isAnimating) {
          if (!done.isCompleted) done.complete();
        }
      }

      c.addListener(check);
      await done.future;
      c.removeListener(check);
    }
    return live();
  }

  /// 上下滑页面（手指拖动的）超过一点距离就该收起播放条。
  bool shouldCollapse(ScrollNotification n, {required bool nested}) {
    if (!touchPlatform ||
        collapsed ||
        nested ||
        !_hadSong ||
        n.metrics.axis != Axis.vertical) {
      return false;
    }
    if (n is ScrollStartNotification) _scrolled = 0;
    final delta = switch (n) {
      ScrollUpdateNotification(dragDetails: != null, :final scrollDelta) =>
        scrollDelta ?? 0,
      OverscrollNotification(dragDetails: != null, :final overscroll) =>
        overscroll,
      _ => 0.0,
    };
    _scrolled += delta.abs();
    return _scrolled > 24;
  }
}

/// 手机布局底部浮着的玻璃导航栏和播放条。
class MobileChrome extends StatelessWidget {
  const MobileChrome({
    super.key,
    required this.motion,
    required this.tab,
    required this.destinations,
    required this.onSelect,
    required this.nested,
    required this.hasSong,
    required this.footer,
    required this.onExpand,
  });

  final MobileChromeMotion motion;

  /// 二级页面放进播放条底下的那一排（[BarFooter]）；没在放歌时自己是底部一块胶囊。
  final BarFooterMotion footer;
  final int tab;
  final List<(IconData, IconData, String)> destinations;
  final ValueChanged<int> onSelect;
  final bool nested;
  final bool hasSong;
  final VoidCallback onExpand;

  static const navPad = 6.0;
  static const navHeight = KanadeGlass.navigationControlHeight + navPad * 2;
  static const miniGap = 2.0;
  // 导航栏的玻璃胶囊在组件里左右各缩进 12
  static const _pillInset = 12.0;
  static const _circleSize = KanadeGlass.navigationControlHeight;
  static const _circleGap = 8.0;

  /// 有 Impeller 的高画质玻璃时，导航栏和播放条放进同一个玻璃层，融合时真的粘成一块；
  /// 其他平台照旧各画各的，融合时导航栏整个淡掉。
  static bool get _blendGlass =>
      KanadeGlass.navigationQuality == GlassQuality.premium;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final screenHeight = MediaQuery.sizeOf(context).height;
    // 三个标签的胶囊不需要铺满整行，收窄后居中；手机上还要给右边的圆球留位置
    final navWidth =
        (screenWidth - 32 - (touchPlatform ? _circleSize + _circleGap : 0))
            .clamp(0.0, 300.0);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foreground = isDark ? Colors.white : Colors.black87;
    final shadows = [
      Shadow(color: isDark ? Colors.black54 : Colors.white54, blurRadius: 1.5),
    ];
    // Impeller 上图标和标签的阴影画成图缓存（见 BakedTextShadow），点导航栏时不用每帧重做模糊。
    // Skia（Windows 窄窗口）没有这个开销，缓存的阴影在那边也和直接画的不一样，照旧直接画。
    final bakeShadows = ImageFilter.isShaderFilterSupported;
    final labelStyle = TextStyle(
      decoration: TextDecoration.none,
      shadows: shadows,
    );
    // 组件库自己画的标签用不了这个缓存，所以缓存时标签和图标一起放在这里，
    // 字号、字重、间距照组件库默认的标签：11，未选中 w500、选中 w600，和图标隔 4
    Widget tabFace(IconData icon, String label, FontWeight weight) =>
        BakedTextShadow(
          shadows: shadows,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Icon(icon),
              Text(
                label,
                maxLines: 1,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: weight,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
        );
    final tabs = GlassTabBar.bottom(
      selectedIndex: tab,
      onTabSelected: onSelect,
      tabs: [
        for (final d in destinations)
          GlassTab(
            icon: bakeShadows
                ? tabFace(d.$1, d.$3, FontWeight.w500)
                : Icon(d.$1, shadows: shadows),
            activeIcon: bakeShadows
                ? tabFace(d.$2, d.$3, FontWeight.w600)
                : Icon(d.$2, shadows: shadows),
            label: bakeShadows ? null : d.$3,
            semanticLabel: d.$3,
          ),
      ],
      quality: KanadeGlass.navigationQuality,
      settings: KanadeGlass.navigationSettings(context),
      sharedLayer: _blendGlass,
      indicatorSettings: KanadeGlass.indicatorSettings,
      // 指示器是一颗透明透镜，选中态靠抗色图标区分
      indicatorColor: foreground.withValues(alpha: 0.1),
      selectedIconColor: scheme.primary,
      selectedLabelColor: scheme.primary,
      unselectedIconColor: foreground,
      unselectedLabelColor: foreground,
      selectedLabelStyle: labelStyle,
      unselectedLabelStyle: labelStyle,
      adaptiveBrightness: false,
      magnification: 1.2,
      // 上游 ios27 默认 27.5，保持原来的图标大小
      iconSize: 24,
      horizontalPadding: 12,
      verticalPadding: navPad,
      barHeight: KanadeGlass.navigationControlHeight,
      tabWidth: (navWidth - 24) / destinations.length,
      barBorderRadius: GlassDefaults.capsuleRadius,
      indicatorBorderRadius: GlassDefaults.capsuleRadius,
      // 按住时上下比默认多撑 2px，图标和文字不贴胶囊边
      indicatorExpansion: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 10,
      ),
    );
    final brightness = Theme.of(context).brightness;
    // 在 Builder 里读 MediaQuery，外壳不跟着键盘重建
    final tabBar = Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(platformBrightness: brightness),
        child: tabs,
      ),
    );
    final m = motion;
    return AnimatedBuilder(
      animation: Listenable.merge([m.animation, footer.controller]),
      builder: (context, _) {
        final footerChild = footer.build(context);
        final footerExtent = footerChild == null ? 0.0 : footer.extent;
        // 整体进度看上下两条边的平均
        final f = ((m._fuse.top.value + m._fuse.bottom.value) / 2).clamp(
          0.0,
          1.0,
        );
        final d = ((m._drop.top.value + m._drop.bottom.value) / 2).clamp(
          0.0,
          1.0,
        );
        final a = m.appear.value;
        final merge = ((m._merge.top.value + m._merge.bottom.value) / 2).clamp(
          0.0,
          1.0,
        );
        final sl = m._splitLeft.value, sr = m._splitRight.value;
        // 左边过半，这块已经差不多是导航栏旁边的圆球了
        final round = sl > 0.5;
        // 收起时导航栏往左让，和圆球一起居中；圆球和导航栏的玻璃胶囊一样高、对齐
        final shift = m.shift.value * Curves.easeOutCubic.transform(a);
        final navCentered = (screenWidth - navWidth) / 2;
        final navGrouped =
            (screenWidth -
                    (navWidth - _pillInset * 2 + _circleGap + _circleSize)) /
                2 -
            _pillInset;
        final navLeft = lerpDouble(navCentered, navGrouped, shift)!;
        final navTop = screenHeight - safeBottom - navHeight;
        // 导航栏里那块玻璃胶囊本身的位置
        final pill = Rect.fromLTWH(
          navLeft + _pillInset,
          navTop + navPad,
          navWidth - _pillInset * 2,
          _circleSize,
        );
        final circle = Rect.fromLTWH(
          pill.right + _circleGap,
          pill.top,
          _circleSize,
          _circleSize,
        );
        final capsule = Rect.fromLTWH(
          16,
          navTop - miniGap - MiniPlayer.height,
          screenWidth - 32,
          MiniPlayer.height,
        );
        // 底下长出一排按钮时往上长高
        final bottom = Rect.fromLTWH(
          16,
          screenHeight -
              safeBottom -
              8 -
              MiniPlayer.height -
              footerExtent +
              footer.sink,
          screenWidth - 32,
          MiniPlayer.height + footerExtent,
        );
        // 播放条落进来时导航栏被压扁、往下沉，被拉出去时往上拉长
        final b = m._bump.value;
        final squashed = Rect.fromCenter(
          center: pill.center.translate(0, 3 * b),
          width: pill.width * (1 + 0.04 * b),
          height: pill.height * (1 - 0.09 * b),
        );
        m._pillWidth = pill.width;
        // 一级页面里的样子：胶囊往下融进导航栏胶囊，再从胶囊右端被拉出来成圆球。
        // 鼓出去以后上下边钉在导航栏胶囊上，露在外面的那截和导航栏一样高，像导航栏被拉长
        final pin = (sr / 0.3).clamp(0.0, 1.0);
        final start = Rect.fromLTRB(
          lerpDouble(
            m._leftFromCap
                ? squashed.right - _circleSize
                : lerpDouble(capsule.left, squashed.left, m._merge.left.value)!,
            circle.left,
            sl,
          )!,
          lerpDouble(
            lerpDouble(capsule.top, squashed.top, m._merge.top.value)!,
            squashed.top,
            pin,
          )!,
          lerpDouble(
            lerpDouble(capsule.right, squashed.right, m._merge.right.value)!,
            circle.right,
            sr,
          )!,
          lerpDouble(
            lerpDouble(capsule.bottom, squashed.bottom, m._merge.bottom.value)!,
            squashed.bottom,
            pin,
          )!,
        );
        // 左边离开胶囊右端以后粘连还在，拉出一截细脖子，缝拉到圆球停下的位置时退完、断开；
        // 缩回去时碰到胶囊前细脖子先连上
        final pinch = ((start.left - squashed.right + 4) / (_circleGap + 4))
            .clamp(0.0, 1.0);
        // 一级页面里的样子 → 融成导航栏那块 → 落成底部胶囊，每条边各走各的
        double edge(
          double a,
          double b,
          double c,
          AnimationController fuse,
          AnimationController drop,
        ) => lerpDouble(lerpDouble(a, b, fuse.value)!, c, drop.value)!;
        final left = edge(
          start.left,
          pill.left,
          bottom.left,
          m._fuse.left,
          m._drop.left,
        );
        final top = edge(
          start.top,
          pill.top,
          bottom.top,
          m._fuse.top,
          m._drop.top,
        );
        final right = edge(
          start.right,
          pill.right,
          bottom.right,
          m._fuse.right,
          m._drop.right,
        );
        final bottomEdge = edge(
          start.bottom,
          pill.bottom,
          bottom.bottom,
          m._fuse.bottom,
          m._drop.bottom,
        );
        var bar = Rect.fromLTRB(
          left,
          top,
          math.max(left, right),
          math.max(top, bottomEdge),
        );
        // 歌名和按钮：往下融、融进二级页面时淡掉，落到底部时再错开出来；返回时等它和导航栏快分开了才出来
        final face = math.max(
          (1 - merge / 0.3).clamp(0.0, 1.0) *
              (1 - const Interval(0, 0.25).transform(f)),
          const Interval(0.35, 0.85).transform(d),
        );
        // 封面往下融时跟着淡掉，不压在导航栏的图标上；圆球快断开时再出现
        final cover = math.max(
          math.max(
            (1 - merge / 0.3).clamp(0.0, 1.0),
            const Interval(0.7, 1).transform(sl.clamp(0.0, 1.0)),
          ),
          const Interval(0.35, 0.85).transform(d),
        );
        // 被拉出来的途中封面待在右端（圆球那头）；从圆球融进二级页面时，融到一半快速挪到左端
        // 跟左边走：右边缩回去时会来回弹，跟它走封面会被往右拽两下
        final coverShift =
            (sl / 0.5).clamp(0.0, 1.0) *
            (1 -
                const Interval(0.4, 0.8, curve: Curves.easeInOut).transform(f));
        // 有播放条时导航栏缩小着被吸进去，落到底部时藏进胶囊里；没有播放条就像原来一样整条往下滑走
        final Rect navRect;
        if (hasSong) {
          final k = m.absorb.value;
          final sx = lerpDouble(1, 0.78, k)!, sy = lerpDouble(1, 0.8, k)!;
          final ox = bar.center.dx, oy = squashed.center.dy + 4 * k;
          final absorbed = Rect.fromLTRB(
            ox + (squashed.left - ox) * sx,
            oy + (squashed.top - squashed.center.dy) * sy,
            ox + (squashed.right - ox) * sx,
            oy + (squashed.bottom - squashed.center.dy) * sy,
          );
          navRect = Rect.lerp(absorbed, bar.deflate(4), d)!;
        } else {
          navRect = pill.translate(0, f * navHeight * 1.6);
        }
        // 把导航栏里那块胶囊（组件内的位置）映射到 navRect
        final navScaleX = navRect.width / pill.width,
            navScaleY = navRect.height / pill.height;
        final navTransform = Matrix4.translationValues(
          navRect.left - navLeft - _pillInset * navScaleX,
          navRect.top - navTop - navPad * navScaleY,
          0,
        )..multiply(Matrix4.diagonal3Values(navScaleX, navScaleY, 1));
        // 导航栏的图标在播放条压上来之前就淡完，不和歌名叠在一起
        final navFace = hasSong
            ? math.min(
                m.navFace.value,
                1 - const Interval(0.2, 0.6).transform(f),
              )
            : 1.0;
        // 同一个玻璃层里两块玻璃靠近时才开始粘连，一级页面里分开的时候不粘：
        // 圆球和导航栏之间按 pinch 断开、接上。
        // 落成底部胶囊的最后一段粘连退掉：缩在里面 4 像素的导航栏会把轮廓撑大近 3 像素，
        // 播放页从播放条本身的大小变形出来，拖动时下半段会露出一圈多出来的玻璃
        final blend =
            18 *
            math.max(
              (f / 0.15).clamp(0.0, 1.0),
              (merge / 0.15).clamp(0.0, 1.0) * (1 - pinch),
            ) *
            (1 - const Interval(0.85, 1).transform(d));
        var opacity = 1.0;
        if (a < 1) {
          // 第一次出现：一颗小圆从导航栏胶囊的右端分裂出来，长大挪到位（二级页面里从胶囊右端长出来）
          final seed = Rect.fromCircle(
            center: d > 0.5
                ? bottom.centerRight - const Offset(MiniPlayer.height / 2, 0)
                : round
                ? Offset(pill.right - _circleSize / 2, pill.center.dy)
                : capsule.centerRight - const Offset(MiniPlayer.height / 2, 0),
            radius: 12,
          );
          bar = Rect.lerp(seed, bar, Curves.easeOutBack.transform(a))!;
          opacity = (a / 0.2).clamp(0.0, 1.0);
        }
        final stack = Stack(
          children: [
            if (hasSong)
              Positioned.fromRect(
                rect: bar,
                // 融在导航栏胶囊里、圆球还没分出来时不挡导航栏的点击
                child: IgnorePointer(
                  ignoring: !round && merge > 0.5 && f < 0.5,
                  child: Opacity(
                    opacity: opacity,
                    child: MiniPlayer(
                      round: round && f < 0.5,
                      faceOpacity: face,
                      coverOpacity: cover,
                      coverShift: coverShift,
                      capsuleWidth: capsule.width,
                      grouped: _blendGlass,
                      faceStagger: f > 0.001 || d > 0.001,
                      footer: footerChild,
                      footerExtent: footerExtent,
                      onExpand: onExpand,
                    ),
                  ),
                ),
              ),
            if (!hasSong && footerChild != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: safeBottom + 8,
                height: footerExtent,
                child: GlassContainer(
                  useOwnLayer: !_blendGlass,
                  settings: _blendGlass
                      ? null
                      : KanadeGlass.navigationSettings(context),
                  quality: KanadeGlass.navigationQuality,
                  shape: const LiquidRoundedRectangle(
                    borderRadius: BarFooter.height / 2,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Stack(
                      children: [
                        BarFooterSlot(extent: footerExtent, child: footerChild),
                      ],
                    ),
                  ),
                ),
              ),
            // 融合时导航栏缩小着贴到播放条上。同一个玻璃层里 Opacity 只淡掉图标，玻璃留着和播放条粘在一起；
            // 各画各的时候整个导航栏淡掉
            Positioned(
              left: navLeft,
              top: navTop,
              width: navWidth,
              height: navHeight,
              child: IgnorePointer(
                ignoring: nested,
                child: Transform(
                  transform: navTransform,
                  child: Opacity(
                    opacity: navFace.clamp(0.0, 1.0),
                    child: tabBar,
                  ),
                ),
              ),
            ),
          ],
        );
        if (!_blendGlass) return stack;
        return AdaptiveLiquidGlassLayer(
          settings: KanadeGlass.navigationSettings(context),
          quality: KanadeGlass.navigationQuality,
          blendAmount: blend,
          child: stack,
        );
      },
    );
  }
}

/// 播放条矩形的四条边，各自一个弹簧驱动的进度（0 起点，1 终点）。
class _Edges {
  _Edges(TickerProvider vsync)
    : top = AnimationController.unbounded(vsync: vsync),
      bottom = AnimationController.unbounded(vsync: vsync),
      left = AnimationController.unbounded(vsync: vsync),
      right = AnimationController.unbounded(vsync: vsync);

  final AnimationController top, bottom, left, right;

  List<AnimationController> get all => [top, bottom, left, right];

  set value(double v) {
    for (final c in all) {
      c.value = v;
    }
  }

  void dispose() {
    for (final c in all) {
      c.dispose();
    }
  }
}
