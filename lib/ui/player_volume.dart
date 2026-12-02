part of 'player_page.dart';

IconData _volumeIcon(double volume) => volume == 0
    ? Icons.volume_off_rounded
    : volume < 50
    ? Icons.volume_down_rounded
    : Icons.volume_up_rounded;

/// 音量按钮：点开时按钮本身长成一条竖着的音量条，点外面再缩回按钮。
class _VolumeButton extends StatefulWidget {
  const _VolumeButton();

  @override
  State<_VolumeButton> createState() => _VolumeButtonState();
}

class _VolumeButtonState extends State<_VolumeButton> {
  bool _open = false;

  void _openPanel() {
    final box = context.findRenderObject()! as RenderBox;
    final route = _VolumeRoute(
      anchor: box.localToGlobal(Offset.zero) & box.size,
      player: context.read<PlayerController>(),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    );
    // 展开期间按钮藏起来，看起来就是它自己变成了音量条；缩回去落地了再露出来
    setState(() => _open = true);
    unawaited(Navigator.of(context, rootNavigator: true).push(route));
    // completed 要等路由销毁后才到，比音量条消失晚一帧，中间那帧按钮也没画，看着就是闪了一下
    route.animation!.addStatusListener((status) {
      if (status.isDismissed && mounted) setState(() => _open = false);
    });
    unawaited(
      route.completed.then((_) {
        if (mounted) setState(() => _open = false);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final volume = context.select<PlayerController, double>((p) => p.volume);
    return Tooltip(
      message: l.volume,
      child: Opacity(
        opacity: _open ? 0 : 1,
        child: _PressButton(
          size: 32,
          onTap: _openPanel,
          child: Icon(_volumeIcon(volume), size: 24, color: Colors.white70),
        ),
      ),
    );
  }
}

class _VolumeRoute extends PopupRoute<void> {
  _VolumeRoute({
    required this.anchor,
    required this.player,
    required this.barrierLabel,
  });

  /// 音量按钮在屏幕上的位置，音量条从这里长出来、缩回这里。
  final Rect anchor;
  final PlayerController player;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 380);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 260);

  late final CurvedAnimation _curved = CurvedAnimation(
    parent: animation!,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  @override
  void dispose() {
    _curved.dispose();
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _VolumePanel(
    anchor: anchor,
    player: player,
    animation: _curved,
    route: animation,
  );
}

class _VolumePanel extends StatelessWidget {
  const _VolumePanel({
    required this.anchor,
    required this.player,
    required this.animation,
    required this.route,
  });

  final Rect anchor;
  final PlayerController player;

  /// 加了曲线的进度：0 是按钮，1 是展开的音量条。
  final Animation<double> animation;

  /// 路由本身的动画，只用来判断是在展开还是在收起。
  final Animation<double> route;

  static const _width = 56.0, _height = 220.0;

  void _set(double v) => unawaited(player.setVolume(v * 100));

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    final c = anchor.center;
    // 底部那一格放图标，正好盖在按钮原来的位置上
    final left = (c.dx - _width / 2).clamp(8.0, screen.width - _width - 8);
    final bottom = c.dy + _width / 2;
    final panel = Rect.fromLTRB(
      left,
      max(top + 8, bottom - _height),
      left + _width,
      bottom,
    );
    return Material(
      type: MaterialType.transparency,
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) {
          final t = animation.value;
          final rect = Rect.lerp(anchor, panel, t)!;
          final radius = lerpDouble(anchor.shortestSide / 2, _width / 2, t)!;
          final content = ((t - 0.35) / 0.65).clamp(0.0, 1.0);
          return Stack(
            children: [
              Positioned.fromRect(
                rect: rect,
                child: IgnorePointer(
                  // 收起途中不再接受拖动
                  ignoring: route.status == AnimationStatus.reverse,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 24 * t, sigmaY: 24 * t),
                      child: ColoredBox(
                        color: Colors.white.withValues(alpha: 0.16 * t),
                        child: LayoutBuilder(
                          builder: (context, box) {
                            double at(Offset o) =>
                                (1 - o.dy / box.maxHeight).clamp(0.0, 1.0);
                            return Listener(
                              onPointerSignal: (e) {
                                if (e is PointerScrollEvent) {
                                  _set(
                                    (player.volume - e.scrollDelta.dy / 8) /
                                        100,
                                  );
                                }
                              },
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onVerticalDragStart: (d) =>
                                    _set(at(d.localPosition)),
                                onVerticalDragUpdate: (d) =>
                                    _set(at(d.localPosition)),
                                onTapUp: (d) => _set(at(d.localPosition)),
                                child: ListenableBuilder(
                                  listenable: player,
                                  builder: (context, _) => _VolumeFill(
                                    volume: player.volume,
                                    content: content,
                                    iconBox: lerpDouble(
                                      anchor.height,
                                      _width,
                                      t,
                                    )!,
                                  ),
                                ),
                              ),
                            );
                          },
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

/// 音量条里面：从下往上的填充、顶上的数值、底部的图标。图标被填充盖住时换成深色。
class _VolumeFill extends StatelessWidget {
  const _VolumeFill({
    required this.volume,
    required this.content,
    required this.iconBox,
  });

  final double volume;
  final double content;
  final double iconBox;

  @override
  Widget build(BuildContext context) {
    final v = volume / 100;
    return LayoutBuilder(
      builder: (context, box) {
        final filled = v * box.maxHeight;
        Color on(bool covered) =>
            Color.lerp(Colors.white70, Colors.black87, covered ? content : 0)!;
        return Stack(
          fit: StackFit.expand,
          children: [
            Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                height: filled,
                width: double.infinity,
                child: ColoredBox(
                  color: Colors.white.withValues(alpha: 0.9 * content),
                ),
              ),
            ),
            Positioned(
              top: 12,
              left: 0,
              right: 0,
              child: Opacity(
                opacity: content,
                child: Text(
                  '${volume.round()}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: on(filled > box.maxHeight - 22),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: iconBox,
              child: Center(
                child: Icon(
                  _volumeIcon(volume),
                  size: 24,
                  color: on(filled > iconBox / 2),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
