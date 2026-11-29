import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// 播放和暂停之间来回形变的图标。[rounded] 时自己画一个圆角版本。
class PlayPauseIcon extends StatefulWidget {
  const PlayPauseIcon({
    super.key,
    required this.playing,
    this.size,
    this.color,
    this.rounded = false,
  });

  final bool playing;
  final double? size;
  final Color? color;
  final bool rounded;

  @override
  State<PlayPauseIcon> createState() => _PlayPauseIconState();
}

class _PlayPauseIconState extends State<PlayPauseIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: widget.playing ? 1 : 0,
  );
  late final _progress = CurvedAnimation(
    parent: _c,
    curve: Curves.easeInOutCubic,
  );

  @override
  void didUpdateWidget(PlayPauseIcon old) {
    super.didUpdateWidget(old);
    if (old.playing != widget.playing) {
      widget.playing ? _c.forward() : _c.reverse();
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.rounded) {
      return AnimatedIcon(
        icon: AnimatedIcons.play_pause,
        progress: _progress,
        size: widget.size,
        color: widget.color,
      );
    }
    final icon = IconTheme.of(context);
    return SizedBox.square(
      dimension: widget.size ?? icon.size ?? 24,
      child: CustomPaint(
        painter: _RoundedPlayPausePainter(
          progress: _progress,
          color: widget.color ?? icon.color ?? const Color(0xFFFFFFFF),
        ),
      ),
    );
  }
}

/// 和 [AnimatedIcons.play_pause] 同样的走法：三角形上下两半各压成一条横杠，
/// 同时整体顺时针转 90° 成为暂停的两条竖杠。轮廓先内缩 [_radius]，
/// 再用圆角描边补回去，尺寸不变、角变圆。坐标按 48×48 画布。
class _RoundedPlayPausePainter extends CustomPainter {
  _RoundedPlayPausePainter({required this.progress, required this.color})
    : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  static const _radius = 3.0;

  // 每个四边形：播放时的点，和转 90° 之前的暂停点
  static const _quads = [
    [
      (Offset(19, 15.47), Offset(13, 15)),
      (Offset(19, 24), Offset(13, 17)),
      (Offset(32.41, 24), Offset(35, 17)),
      (Offset(32.41, 24), Offset(35, 15)),
    ],
    [
      (Offset(32.41, 24), Offset(35, 31)),
      (Offset(19, 24), Offset(13, 31)),
      (Offset(19, 32.53), Offset(13, 33)),
      (Offset(32.41, 24), Offset(35, 33)),
    ],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final path = Path();
    for (final quad in _quads) {
      for (final (i, (play, pause)) in quad.indexed) {
        final p = Offset.lerp(play, pause, t)!;
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      path.close();
    }
    canvas
      ..scale(size.width / 48)
      ..translate(24, 24)
      ..rotate(lerpDouble(0, math.pi / 2, t)!)
      ..translate(-24, -24)
      ..drawPath(path, Paint()..color = color)
      ..drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = _radius * 2
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_RoundedPlayPausePainter old) =>
      old.progress != progress || old.color != color;
}

/// 播放条上不带底的播放键，颜色跟随前景色。加载时按钮不消失：稍微缩小、图标变淡，外面绕一圈细弧在转。
class PlayPauseButton extends StatelessWidget {
  const PlayPauseButton({
    super.key,
    required this.dimension,
    required this.playing,
    required this.loading,
    required this.onPressed,
  });

  final double dimension;
  final bool playing;
  final bool loading;
  final VoidCallback onPressed;

  static const _ringGap = 6.0;
  static const _duration = Duration(milliseconds: 250);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: dimension,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            left: -_ringGap,
            top: -_ringGap,
            right: -_ringGap,
            bottom: -_ringGap,
            child: AnimatedSwitcher(
              duration: _duration,
              // 不加载时整个转圈拿掉，免得它在透明状态下一直刷新
              child: loading
                  ? CircularProgressIndicator(
                      strokeWidth: 2,
                      strokeCap: StrokeCap.round,
                      color: scheme.onSurface,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          Positioned.fill(
            child: AnimatedScale(
              scale: loading ? 0.86 : 1,
              duration: _duration,
              curve: Curves.easeOutCubic,
              child: IgnorePointer(
                ignoring: loading,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  onPressed: onPressed,
                  // 玻璃层会改写继承的图标颜色，这里显式指定
                  icon: AnimatedOpacity(
                    opacity: loading ? 0.45 : 1,
                    duration: _duration,
                    child: PlayPauseIcon(
                      playing: playing,
                      size: dimension * 0.8,
                      color: scheme.onSurface,
                      rounded: true,
                    ),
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
