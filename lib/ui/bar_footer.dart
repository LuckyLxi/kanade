import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'player_route.dart';

/// 页面借播放条底下放的一排按钮（多选页的操作）。页面挂上以后，
/// 它所在那层的播放条（外壳的，或者 [PlayerBarPage] 里的）往下长出这一排。
class BarFooter {
  BarFooter(this.route, this.builder);

  /// 挂它的页面。只在这一页是它那个 Navigator 的最上面一页时显示。
  final Route<dynamic> route;
  final WidgetBuilder builder;

  static const height = 56.0;

  static final current = ValueNotifier<BarFooter?>(null);

  /// 现在该在 [navigator] 那一层的播放条底下显示的那一排。
  static BarFooter? of(NavigatorState? navigator) {
    final f = current.value;
    return f != null && f.route.navigator == navigator && f.route.isCurrent
        ? f
        : null;
  }
}

/// 播放条长出、收回这一排的动画，由放播放条的那一层持有。收回的途中还画着刚才那一排。
class BarFooterMotion {
  BarFooterMotion(TickerProvider vsync)
    : controller = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 420),
      );

  final AnimationController controller;
  late final _curve = CurvedAnimation(
    parent: controller,
    curve: _lift,
    reverseCurve: _lift.flipped,
  );

  BarFooter? _last;
  Widget? _built;

  /// 要显示（不算收回途中）。
  bool get on => controller.status.isForwardOrCompleted;

  /// 抬起时冲过头一点再回来（约 4px），落下时反过来往下沉一点再回来。
  static const _lift = Cubic(0.25, 1.45, 0.5, 1);

  var _pixelRatio = 1.0;

  // 对齐到整像素：玻璃边缘落在小数像素上，Windows 的 Skia 每种都要现编一次着色器（约 400ms）
  double _snap(double v) => (v * _pixelRatio).roundToDouble() / _pixelRatio;

  /// 播放条底下现在多出来的高度。
  double get extent => _snap(BarFooter.height * math.max(_curve.value, 0));

  /// 落下回弹时播放条往下沉的距离。
  double get sink => _snap(BarFooter.height * math.max(-_curve.value, 0));

  /// 这一排的内容；完全收回以后是 null。
  /// 收回时页面可能已经关掉，不再找它重建，接着用最后建好的那份，也不再接点击。
  Widget? build(BuildContext context) {
    final last = _last;
    if (last == null || controller.isDismissed) return _built = null;
    if (on) _built = last.builder(context);
    final built = _built;
    return built == null ? null : IgnorePointer(ignoring: !on, child: built);
  }

  void sync(BarFooter? footer, double pixelRatio) {
    _pixelRatio = pixelRatio;
    if (footer != null) {
      _last = footer;
      controller.forward();
    } else {
      controller.reverse();
    }
  }

  void dispose() {
    _curve.dispose();
    controller.dispose();
  }
}

/// 播放条玻璃里底下那一排的位置：随 [extent] 从播放条底边露出来。
/// 空白处接住点击，不让它落到播放条上打开播放页。
class BarFooterSlot extends StatelessWidget {
  const BarFooterSlot({
    super.key,
    required this.extent,
    required this.child,
    this.anchor,
  });

  final double extent;
  final Widget child;

  /// 播放条的锚点。拖着播放条往播放页变时，这一排跟着进度淡出（播放条别的内容那时整个藏起来，
  /// 换转场层画，转场层里没有这一排）。
  final PlayerBarAnchor? anchor;

  @override
  Widget build(BuildContext context) {
    final anchor = this.anchor;
    Widget slot = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: child,
    );
    if (anchor != null) {
      slot = ValueListenableBuilder(
        valueListenable: anchor.growing,
        child: slot,
        builder: (_, morph, slot) => morph == null
            ? slot!
            : AnimatedBuilder(
                animation: morph.motion,
                child: slot,
                builder: (_, slot) => Opacity(
                  opacity: (1 - morph.progress / (PlayerMorph.glassUntil * 0.6))
                      .clamp(0.0, 1.0),
                  child: slot,
                ),
              ),
      );
    }
    return Positioned(
      left: 0,
      right: 0,
      bottom: extent - BarFooter.height,
      height: BarFooter.height,
      child: Opacity(
        opacity: (extent / BarFooter.height).clamp(0.0, 1.0),
        child: slot,
      ),
    );
  }
}
