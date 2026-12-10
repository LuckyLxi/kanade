import 'package:material_ui/material_ui.dart';

/// 侧栏打开的页面：从下面浮上来一小段同时淡入，关掉时反过来。
/// 不带 Material 的转场混入，底下的首页不跟着往左让；
/// 在它上面再开二级页时，它自己照主题的样子让开。
class RisePageRoute<T> extends PageRoute<T> {
  RisePageRoute({required this.builder, super.settings});

  final WidgetBuilder builder;

  static const _rise = 40.0;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  // 侧栏页面互相替换时，被换掉的那页不跟着照主题的样子让开，只让新页面浮上来
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final risen = AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.status == AnimationStatus.reverse
            ? Curves.easeInCubic.transform(animation.value)
            : Curves.easeOutCubic.transform(animation.value);
        // Windows 会把图层偏移取整，不对齐像素时文字一抖一抖的
        final dy = (_rise * (1 - t) * dpr).roundToDouble() / dpr;
        return Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, dy), child: child),
        );
      },
    );
    return Theme.of(context).pageTransitionsTheme.buildTransitions(
      this,
      context,
      kAlwaysCompleteAnimation,
      secondaryAnimation,
      risen,
    );
  }
}
