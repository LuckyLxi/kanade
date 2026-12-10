import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'rise_route.dart';

/// 液态玻璃的统一参数。
abstract final class KanadeGlass {
  static const double navigationControlHeight = 58;

  static final bool _isFlutterTest = Platform.environment.containsKey(
    'FLUTTER_TEST',
  );

  /// Windows 没有 shader image filter，用共享内容纹理做折射；
  /// 玻璃控件要放在 [backdropSource] 外面，否则会采样到自己。
  /// 纹理截下来先做一次真正的高斯模糊，和安卓 premium 的背景模糊一致；
  /// 玻璃 shader 自带的五点近似模糊会让背后的文字出重影。
  static Widget backdropScope({required Widget child, double blur = _blur}) =>
      Platform.isWindows
      ? GlassBackdropScope(blurSigma: blur, child: child)
      : child;

  static const double _blur = 2;

  static Widget backdropSource({
    required Widget child,
    Rect Function(Size size)? captureBounds,
  }) => Platform.isWindows
      ? GlassBackdropSource(captureBounds: captureBounds, child: child)
      : child;

  /// 里面的玻璃不采样外层的共享纹理，和播放栏一样直接模糊背后。
  /// Windows 上采样共享纹理、直接画进窗口的玻璃要一个别处都没编过的 GL 程序，
  /// 第一次弹出现编卡 100ms 以上。播放栏的弹层底色几乎不透明，两种画法看不出区别。
  static Widget liveBackdrop({required Widget child}) =>
      Platform.isWindows ? GlassBackdropScope(child: child) : child;

  static GlassQuality get navigationQuality =>
      !_isFlutterTest &&
          !Platform.isWindows &&
          !Platform.isLinux &&
          ui.ImageFilter.isShaderFilterSupported
      ? GlassQuality.premium
      : GlassQuality.standard;

  static bool _usesPremiumRenderer(BuildContext context, GlassQuality quality) {
    final ceiling = GlassAdaptiveScopeData.maybeOf(context)?.effectiveQuality;
    return quality == GlassQuality.premium &&
        navigationQuality == GlassQuality.premium &&
        (ceiling == null || ceiling == GlassQuality.premium);
  }

  /// Windows 上是宽圆弧透镜，bevel 以 3 倍基准像素计，72 ≈ 24 逻辑像素过渡。
  static LiquidGlassSettings surfaceSettings(
    BuildContext context, {
    GlassQuality quality = GlassQuality.standard,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_usesPremiumRenderer(context, quality)) {
      // iOS 原生材质的边缘折回和高光，但取透明那一档：不加雾，背后内容只柔化一点，
      // 外沿一圈细亮边。浅色发白一些，下面垫一圈柔和投影显得浮起来
      return (isDark
              ? LiquidGlassSettings.ios27Dark
              : LiquidGlassSettings.ios27Light)
          .copyWith(
            frost: 0,
            blur: 3,
            ambientRim: 1,
            glassColor: isDark
                ? const Color(0x14FFFFFF)
                : const Color(0x80FFFFFF),
            bodyMode: GlassBodyMode.clear,
            shadow: const [
              BoxShadow(
                color: Color(0x1A000000),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          );
    }
    final circularLens = Platform.isWindows;
    return LiquidGlassSettings(
      thickness: circularLens ? 72 : 10,
      blur: _blur,
      refractiveIndex: 1.18,
      lensModel: circularLens
          ? GlassLensModel.circularArc
          : GlassLensModel.spherical,
      refractionAmount: circularLens ? 24 : 0,
      chromaticAberration: 0,
      lightAngle: 2.356194490192345,
      lightIntensity: circularLens ? 0.65 : 0.9,
      fresnelStrength: 1.2,
      edgeAbsorption: isDark ? 0.14 : 0.12,
      rimShade: circularLens ? (isDark ? 0.45 : 0.65) : 0,
      rimShadeEnds: isDark ? 0 : 0.2,
      rimLight: circularLens ? (isDark ? 1.05 : 0.85) : 0,
      ambientStrength: 0,
      saturation: 1.15,
      glassColor: isDark ? const Color(0x20141820) : const Color(0x14FFFFFF),
      bodyMode: GlassBodyMode.clear,
      glowIntensity: 0,
      shadowElevation: 0.35,
    );
  }

  /// 导航栏里滑动的那颗透镜。栏本身已经是玻璃，里面别再放玻璃控件。
  static const indicatorSettings = LiquidGlassSettings(
    thickness: 36,
    blur: 0,
    refractiveIndex: 1.15,
    lensModel: GlassLensModel.circularArcWithDepth,
    refractionAmount: 14,
    chromaticAberration: 0.3,
    lightIntensity: 0.75,
    fresnelStrength: 1,
    edgeAbsorption: 0.05,
    rimShade: 0.35,
    rimLight: 0.75,
    ambientStrength: 0,
    saturation: 1,
    bodyMode: GlassBodyMode.clear,
    glowIntensity: 0,
    shadowElevation: 0,
  );

  /// 着色压得很淡，让后面的封面透得出来；iOS 材质用它自己实测的底色。
  static LiquidGlassSettings navigationSettings(BuildContext context) {
    final settings = surfaceSettings(context, quality: navigationQuality);
    if (_usesPremiumRenderer(context, navigationQuality)) return settings;
    return settings.copyWith(
      glassColor: Theme.of(context).colorScheme.surfaceContainer
          .withValues(alpha: 0.16),
    );
  }

  static Future<void> initialize() async {
    await LiquidGlassWidgets.initialize(enablePerformanceMonitor: false);
    if (Platform.isWindows) {
      // 窗口首帧完成后再预热实际 GPU 绘制，不只把 shader 文件加载进内存。
      unawaited(
        WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) async {
          await LightweightLiquidGlass.warmUpRendering();
          // 设置页的开关拇指静止时也画这个 shader，第一次进设置页现编要 60ms
          await GlassEffect.warmUpRendering();
        }),
      );
    }
  }

  static Widget wrap({required Widget child}) => LiquidGlassWidgets.wrap(
    brightnessResolver: Theme.maybeBrightnessOf,
    respectSystemAccessibility: true,
    // 自适应画质的测速会把滚动、解码图片的帧也算进去，容易把透镜降级成普通毛玻璃
    adaptiveQuality: false,
    theme: GlassThemeData.simple(quality: GlassQuality.standard),
    child: child,
  );
}

/// 玻璃开关，开启时轨道用主题主色。
class KanadeSwitch extends StatelessWidget {
  const KanadeSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => GlassSwitch(
    value: value,
    onChanged: onChanged,
    activeColor: Theme.of(context).colorScheme.primary,
    quality: KanadeGlass.navigationQuality,
    width: 50,
    height: 28,
  );
}

/// 告诉下面的 [TransitionGlass] 还有一段页面转场在跑（标签页之间的滑动）。
class GlassTransitionScope extends InheritedWidget {
  const GlassTransitionScope({
    super.key,
    required this.animation,
    required super.child,
  });

  final Animation<double> animation;

  static Animation<double>? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<GlassTransitionScope>()
      ?.animation;

  @override
  bool updateShouldNotify(GlassTransitionScope oldWidget) =>
      animation != oldWidget.animation;
}

/// 页面底色上的玻璃控件：切标签、进出二级页（含右滑返回）时拍成一张图，转场里只贴图，
/// 不再每帧读背后的画面重算玻璃。图里垫着页面底色，和实时画的一样。
/// 转场停了导航栏、播放条往往还在弹，等所有动画停下再换回实时；手指一按到玻璃就立刻换回。
class TransitionGlass extends StatefulWidget {
  const TransitionGlass({super.key, required this.child});

  final Widget child;

  @override
  State<TransitionGlass> createState() => _TransitionGlassState();
}

class _TransitionGlassState extends State<TransitionGlass> {
  final _snapshot = SnapshotController();
  var _watched = <Animation<double>>[];
  var _waitingForIdle = false;
  final _idleWait = Stopwatch();

  /// 播放跳动条、加载圈这类循环动画会一直排着下一帧，等不到全停，过了这么久就不等了
  static const _maxIdleWait = Duration(seconds: 1);

  /// 按下时玻璃长 17（LiquidStretch.nativePressGrowth），每边一半再留点余量
  static const _pressHeadroom = 10.0;

  bool get _transitioning => _watched.any((a) => a.isAnimating);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 主题变了，图要重拍
    _snapshot.clear();
    final route = ModalRoute.of(context);
    final watched = [
      ?route?.animation,
      ?route?.secondaryAnimation,
      ?GlassTransitionScope.maybeOf(context),
    ];
    if (listEquals(watched, _watched)) return;
    _unwatch();
    _watched = watched;
    for (final a in watched) {
      a.addStatusListener(_onStatus);
    }
    _onStatus(AnimationStatus.completed);
  }

  @override
  void didUpdateWidget(TransitionGlass oldWidget) {
    super.didUpdateWidget(oldWidget);
    _snapshot.clear();
  }

  void _unwatch() {
    for (final a in _watched) {
      a.removeStatusListener(_onStatus);
    }
  }

  void _onStatus(AnimationStatus _) {
    if (_transitioning) {
      if (!_snapshot.allowSnapshotting) _snapshot.clear();
      _snapshot.allowSnapshotting = true;
    } else if (_snapshot.allowSnapshotting) {
      _idleWait
        ..reset()
        ..start();
      _waitForIdle();
    }
  }

  /// 每帧画完看一眼：还有动画在跑（下一帧已经排上了）就再等一帧。
  void _waitForIdle() {
    if (_waitingForIdle) return;
    _waitingForIdle = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _waitingForIdle = false;
      if (!mounted || _transitioning || !_snapshot.allowSnapshotting) return;
      if (SchedulerBinding.instance.transientCallbackCount > 0 &&
          _idleWait.elapsed < _maxIdleWait) {
        _waitForIdle();
      } else {
        _snapshot.allowSnapshotting = false;
      }
    });
  }

  @override
  void dispose() {
    _unwatch();
    _snapshot.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) {
      if (!_transitioning) _snapshot.allowSnapshotting = false;
    },
    // 玻璃的边会画出布局框两个像素，四周多拍一圈，否则图里的边被切掉。
    // 点了按钮就进二级页时，转场开拍那会儿按钮还鼓着（每边约 8.5），也要拍进去
    child: _Outset(
      margin: 2 + _pressHeadroom,
      child: GlassSnapshot(
        controller: _snapshot,
        child: Padding(
          padding: const EdgeInsets.all(_pressHeadroom),
          // 底色只在拍图时垫，也只垫贴着玻璃的那两个像素：平时一直画着、或者垫满整张图，
          // 都会盖住旁边玻璃按下时鼓出来的部分
          child: ListenableBuilder(
            listenable: _snapshot,
            builder: (context, child) => ColoredBox(
              color: _snapshot.allowSnapshotting
                  ? Theme.of(context).colorScheme.surface
                  : const Color(0x00000000),
              child: child,
            ),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: widget.child,
            ),
          ),
        ),
      ),
    ),
  );
}

/// 子组件比自己四周各大 [margin]，自己的大小和位置照旧按去掉这圈算。
class _Outset extends SingleChildRenderObjectWidget {
  const _Outset({required this.margin, super.child});

  final double margin;

  @override
  _RenderOutset createRenderObject(BuildContext context) =>
      _RenderOutset(margin);

  @override
  void updateRenderObject(BuildContext context, _RenderOutset renderObject) {
    renderObject.margin = margin;
  }
}

class _RenderOutset extends RenderShiftedBox {
  _RenderOutset(this._margin) : super(null);

  double _margin;
  set margin(double value) {
    if (value == _margin) return;
    _margin = value;
    markNeedsLayout();
  }

  BoxConstraints _inflate(BoxConstraints c) {
    final m2 = _margin * 2;
    return BoxConstraints(
      minWidth: c.minWidth + m2,
      maxWidth: c.maxWidth + m2,
      minHeight: c.minHeight + m2,
      maxHeight: c.maxHeight + m2,
    );
  }

  Size _deflate(BoxConstraints c, Size childSize) {
    final m2 = _margin * 2;
    return c.constrain(Size(childSize.width - m2, childSize.height - m2));
  }

  double _intrinsic(double childExtent) =>
      (childExtent - _margin * 2).clamp(0.0, double.infinity);

  @override
  double computeMinIntrinsicWidth(double height) =>
      _intrinsic(super.computeMinIntrinsicWidth(height + _margin * 2));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _intrinsic(super.computeMaxIntrinsicWidth(height + _margin * 2));

  @override
  double computeMinIntrinsicHeight(double width) =>
      _intrinsic(super.computeMinIntrinsicHeight(width + _margin * 2));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _intrinsic(super.computeMaxIntrinsicHeight(width + _margin * 2));

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _deflate(constraints, child!.getDryLayout(_inflate(constraints)));

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final childBaseline = child!.getDryBaseline(
      _inflate(constraints),
      baseline,
    );
    return childBaseline == null ? null : childBaseline - _margin;
  }

  @override
  void performLayout() {
    child!.layout(_inflate(constraints), parentUsesSize: true);
    (child!.parentData! as BoxParentData).offset = Offset(-_margin, -_margin);
    size = _deflate(constraints, child!.size);
  }
}

/// 详情页（歌单、专辑）：不要顶栏，左上角浮一颗玻璃返回钮，内容从它下面滚过。
/// 内容的第一项要自己在顶部留出按钮的高度（[topInset]）。
class GlassBackScaffold extends StatelessWidget {
  const GlassBackScaffold({
    super.key,
    required this.body,
    this.trailing,
    this.trailingLabel,
    this.onTrailing,
  });

  static const topInset = 60.0;

  /// 侧栏打开的页面（[RisePageRoute]）和标签平级，换页点侧栏，不带返回钮；
  /// 页面里给返回钮让出的左边空位也跟着收掉。
  static bool showsBack(BuildContext context) =>
      ModalRoute.of(context) is! RisePageRoute;

  final Widget body;

  /// 右上角和返回钮对称的另一颗玻璃圆钮里的图标，比如多选页的全选。
  final Widget? trailing;
  final String? trailingLabel;
  final VoidCallback? onTrailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final trailing = this.trailing;
    return Scaffold(
      body: KanadeGlass.backdropScope(
        child: Stack(
          children: [
            Positioned.fill(
              child: KanadeGlass.backdropSource(
                // Only the floating back button samples this source. Keep its
                // lens/blur margin without copying the whole fullscreen list.
                // 右上角也有圆钮时截一整条
                captureBounds: (size) => Rect.fromLTWH(
                  0,
                  0,
                  trailing == null ? 112 : size.width,
                  MediaQuery.paddingOf(context).top + 112,
                ),
                // Material rather than ColoredBox so list tiles in the body keep their ink.
                child: Material(color: scheme.surface, child: body),
              ),
            ),
            if (showsBack(context))
              Positioned(
                left: 16,
                top: MediaQuery.paddingOf(context).top + 8,
                child: GlassIconButton(
                  useOwnLayer: true,
                  settings: KanadeGlass.navigationSettings(context),
                  quality: KanadeGlass.navigationQuality,
                  semanticLabel: MaterialLocalizations.of(context)
                      .backButtonTooltip,
                  onPressed: () async {
                    final nav = Navigator.of(context);
                    // 套在 PlayerBarPage 里的第一页：里面那层退不了，交给外面那层
                    final outer = nav.context
                        .findAncestorStateOfType<NavigatorState>();
                    if (!await nav.maybePop()) outer?.maybePop();
                  },
                  icon: Icon(Icons.arrow_back_rounded, color: scheme.onSurface),
                ),
              ),
            if (trailing != null)
              Positioned(
                right: 16,
                top: MediaQuery.paddingOf(context).top + 8,
                child: GlassIconButton(
                  useOwnLayer: true,
                  settings: KanadeGlass.navigationSettings(context),
                  quality: KanadeGlass.navigationQuality,
                  semanticLabel: trailingLabel,
                  onPressed: onTrailing,
                  icon: trailing,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
