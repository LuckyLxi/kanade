import 'dart:io' show Platform;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

/// Windows 上右键时在 [child] 上弹出 [show]，其它平台原样返回 [child]。
class ContextMenuRegion extends StatelessWidget {
  const ContextMenuRegion({super.key, required this.show, required this.child});

  final void Function(Offset position) show;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!Platform.isWindows) return child;
    return GestureDetector(
      onSecondaryTapUp: (d) => show(d.globalPosition),
      child: child,
    );
  }
}

/// 在 [position]（全局坐标）弹出菜单，默认往右下展开，碰到窗口边缘就往左或往上翻。
Future<void> showContextMenu(
  BuildContext context,
  Offset position,
  List<Widget> items,
) {
  return Navigator.of(
    context,
    rootNavigator: true,
  ).push(_ContextMenuRoute(position: position, items: items));
}

/// 菜单里的一项；点了先关菜单再执行 [onTap]。[onTap] 为 null 时显示成不可用。
class ContextMenuItem extends StatelessWidget {
  const ContextMenuItem({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final color = (destructive ? scheme.error : scheme.onSurface).withValues(
      alpha: enabled ? 1 : 0.38,
    );
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      splashFactory: NoSplash.splashFactory,
      onTap: enabled
          ? () {
              Navigator.pop(context);
              onTap!();
            }
          : null,
      child: SizedBox(
        height: 36,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 12),
              Text(label, style: TextStyle(fontSize: 13.5, color: color)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContextMenuRoute extends PopupRoute<void> {
  _ContextMenuRoute({required this.position, required this.items});

  final Offset position;
  final List<Widget> items;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 120);

  @override
  Widget buildPage(context, animation, secondaryAnimation) {
    final scheme = Theme.of(context).colorScheme;
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 180, maxWidth: 280),
      child: IntrinsicWidth(
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: items,
          ),
        ),
      ),
    );
    // 以光标为原点从小放大。不在模糊外面套 Opacity：Skia 上 saveLayer 里的
    // BackdropFilter 取不到背后的画面，所以淡入靠模糊强度、底色和内容各自渐变。
    return AnimatedBuilder(
      animation: curved,
      builder: (context, child) {
        final t = curved.value;
        final scale = 0.88 + 0.12 * t;
        return Transform(
          origin: position,
          transform: Matrix4.diagonal3Values(scale, scale, 1),
          child: CustomSingleChildLayout(
            delegate: _MenuLayout(position),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25 * t),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 24 * t, sigmaY: 24 * t),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh.withValues(
                        alpha: 0.6 * t,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: scheme.onSurface.withValues(alpha: 0.1 * t),
                        width: 0.5,
                      ),
                    ),
                    child: Opacity(opacity: t, child: child),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: Material(type: MaterialType.transparency, child: content),
    );
  }
}

class _MenuLayout extends SingleChildLayoutDelegate {
  _MenuLayout(this.position);

  final Offset position;

  static const _margin = 8.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(constraints.biggest)
          .deflate(const EdgeInsets.all(_margin));

  @override
  Offset getPositionForChild(Size size, Size child) {
    var x = position.dx;
    var y = position.dy;
    if (x + child.width > size.width - _margin) x -= child.width;
    if (y + child.height > size.height - _margin) y -= child.height;
    return Offset(
      x.clamp(_margin, size.width - child.width - _margin),
      y.clamp(_margin, size.height - child.height - _margin),
    );
  }

  @override
  bool shouldRelayout(_MenuLayout old) => old.position != position;
}
