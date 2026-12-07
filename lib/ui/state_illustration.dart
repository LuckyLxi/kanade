import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n_ext.dart';
import 'theme.dart';

/// 没有搜索结果：灰卡片里几条虚线，放大镜在上面绕一圈。
class SearchEmptyState extends StatelessWidget {
  const SearchEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return _IllustratedState(
      duration: const Duration(milliseconds: 2400),
      painter: (progress) => _SearchEmptyPainter(
        progress,
        card: scheme.surfaceContainerHighest,
        ink: scheme.onSurface,
        muted: scheme.onSurfaceVariant,
        hole: scheme.surface,
      ),
      children: [
        Text(
          l.searchNoResults,
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

enum _ErrorPhase { intro, retrying, failed }

/// 加载出错：云里的信号格亮起又变暗，右上角弹出感叹号。
/// `retrying` 为真时感叹号缩回，信号格循环点亮；变回假时把这一轮放完，
/// 再暗下去、弹出感叹号。重试成功时调用方直接换掉这个组件。
class ErrorState extends StatefulWidget {
  const ErrorState({
    super.key,
    required this.message,
    required this.onRetry,
    this.retrying = false,
  });

  final String message;
  final VoidCallback onRetry;
  final bool retrying;

  @override
  State<ErrorState> createState() => _ErrorStateState();
}

class _ErrorStateState extends State<ErrorState> with TickerProviderStateMixin {
  late final _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  late final _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..addStatusListener(_onLoopStatus);

  /// 感叹号：1 是显示。重试时 220ms 缩回，失败时 700ms 弹出。
  late final _badge = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
    value: 1,
  );
  var _phase = _ErrorPhase.intro;
  var _failPending = false;
  late bool _still;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _intro.value = 1;
    } else if (_intro.isDismissed && TickerMode.valuesOf(context).enabled) {
      _intro.forward();
    }
  }

  @override
  void didUpdateWidget(ErrorState old) {
    super.didUpdateWidget(old);
    if (widget.retrying && !old.retrying) {
      _startRetry();
    } else if (!widget.retrying && old.retrying) {
      _failPending = true;
      if (!_loop.isAnimating) _fail();
    }
  }

  void _startRetry() {
    _phase = _ErrorPhase.retrying;
    _failPending = false;
    _intro.value = 1;
    if (_still) {
      _badge.value = 0;
      return;
    }
    _badge.animateBack(0, duration: const Duration(milliseconds: 220));
    _loop.forward(from: 0);
  }

  void _onLoopStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (_failPending) {
      setState(_fail);
    } else {
      _loop.forward(from: 0);
    }
  }

  void _fail() {
    _phase = _ErrorPhase.failed;
    _failPending = false;
    if (_still) {
      _badge.value = 1;
    } else {
      _badge.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    _loop.dispose();
    _badge.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return _IllustrationLayout(
      painter: _ErrorPainter(
        phase: _phase,
        intro: _intro,
        loop: _loop,
        badge: _badge,
        cloud: scheme.surfaceContainerHighest,
        muted: scheme.onSurfaceVariant,
      ),
      children: [
        Text(
          widget.retrying ? l.retrying : widget.message,
          textAlign: TextAlign.center,
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        FilledButton.tonal(
          onPressed: () {
            if (!widget.retrying) widget.onRetry();
          },
          child: Text(l.retry),
        ),
      ],
    );
  }
}

/// 插画只播一次，停在最后一帧。
class _IllustratedState extends StatefulWidget {
  const _IllustratedState({
    required this.duration,
    required this.painter,
    required this.children,
  });

  final Duration duration;
  final CustomPainter Function(Animation<double> progress) painter;
  final List<Widget> children;

  @override
  State<_IllustratedState> createState() => _IllustratedStateState();
}

class _IllustratedStateState extends State<_IllustratedState>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed &&
        TickerMode.valuesOf(context).enabled) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _IllustrationLayout(
    painter: widget.painter(_controller),
    children: widget.children,
  );
}

class _IllustrationLayout extends StatelessWidget {
  const _IllustrationLayout({required this.painter, required this.children});

  final CustomPainter painter;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    // 正中偏低，往上挪一些
    return Align(
      alignment: const Alignment(0, -0.35),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RepaintBoundary(
              child: CustomPaint(size: const Size(180, 120), painter: painter),
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// `t` 在 [begin, end] 里归一到 0..1，区间外夹住。
double _span(double t, double begin, double end) =>
    ((t - begin) / (end - begin)).clamp(0.0, 1.0);

double _popIn(double t, double begin, double end) =>
    Curves.easeOutBack.transform(_span(t, begin, end));

void _scaledAt(Canvas canvas, Offset pivot, double scale, VoidCallback draw) {
  if (scale <= 0) return;
  canvas
    ..save()
    ..translate(pivot.dx, pivot.dy)
    ..scale(scale)
    ..translate(-pivot.dx, -pivot.dy);
  draw();
  canvas.restore();
}

class _SearchEmptyPainter extends CustomPainter {
  _SearchEmptyPainter(
    this.progress, {
    required this.card,
    required this.ink,
    required this.muted,
    required this.hole,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color card;
  final Color ink;
  final Color muted;
  final Color hole;

  // 时间点按 2400ms 的总长换算
  static double _at(int ms) => ms / 2400;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final rect = Rect.fromCenter(
      center: Offset(size.width / 2 - 12, size.height / 2 + 4),
      width: 96,
      height: 72,
    );
    _scaledAt(canvas, rect.bottomCenter, _popIn(t, 0, _at(640)), () {
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(16));
      canvas.drawRRect(rrect, Paint()..color = card);
      canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = ink.withValues(alpha: 0.06),
      );
      final dot = Paint()..color = muted.withValues(alpha: 0.6);
      const lengths = [56.0, 40.0, 48.0];
      for (var i = 0; i < lengths.length; i++) {
        final s = Curves.easeOutCubic.transform(
          _span(t, _at(480 + i * 130), _at(880 + i * 130)),
        );
        if (s <= 0) continue;
        // 虚线：圆点每 11px 一个，随进度向右长出来
        final y = rect.top + 20 + i * 16;
        for (var x = 0.0; x <= lengths[i] * s; x += 11) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(rect.left + 15 + x, y - 3, 8, 6),
              const Radius.circular(3),
            ),
            dot,
          );
        }
      }
    });

    final scale = _popIn(t, _at(560), _at(960));
    if (scale <= 0) return;
    final angle =
        Curves.easeInOutCubic.transform(_span(t, _at(800), 1)) * 2 * pi;
    final orbit = Offset(rect.right - 4, rect.top + 26);
    final center = orbit + Offset(16 * cos(angle), -16 * sin(angle));
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(-0.2)
      ..scale(scale);
    final lime = Paint()
      ..color = KanadeColors.lime
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      const Offset(14, 14),
      const Offset(30, 30),
      lime..strokeWidth = 8,
    );
    canvas.drawCircle(
      Offset.zero,
      19,
      Paint()..color = hole.withValues(alpha: 0.85),
    );
    canvas.drawCircle(Offset.zero, 19, lime..strokeWidth = 6);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SearchEmptyPainter old) =>
      old.progress != progress ||
      old.card != card ||
      old.ink != ink ||
      old.muted != muted ||
      old.hole != hole;
}

class _ErrorPainter extends CustomPainter {
  _ErrorPainter({
    required this.phase,
    required this.intro,
    required this.loop,
    required this.badge,
    required this.cloud,
    required this.muted,
  }) : super(repaint: Listenable.merge([intro, loop, badge]));

  final _ErrorPhase phase;
  final Animation<double> intro;
  final Animation<double> loop;
  final Animation<double> badge;
  final Color cloud;
  final Color muted;

  @override
  void paint(Canvas canvas, Size size) {
    final t = intro.value;
    final c = Offset(size.width / 2 - 6, size.height / 2 + 2);
    _scaledAt(canvas, c + const Offset(0, 30), _popIn(t, 0, 0.4), () {
      final fill = Paint()..color = cloud;
      canvas
        ..drawCircle(c + const Offset(-26, 8), 22, fill)
        ..drawCircle(c + const Offset(2, -8), 30, fill)
        ..drawCircle(c + const Offset(32, 8), 22, fill)
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(c.dx - 48, c.dy + 6, 102, 24),
            const Radius.circular(12),
          ),
          fill,
        );
      _signal(canvas, c + const Offset(2, 18), t);
    });

    final double scale;
    final double settle;
    switch (phase) {
      case _ErrorPhase.intro:
        scale = _popIn(t, 0.72, 1);
        settle = _span(t, 0.82, 1);
      case _ErrorPhase.retrying:
        scale = 1 - Curves.easeOutCubic.transform(1 - badge.value);
        settle = 1;
      case _ErrorPhase.failed:
        scale = _popIn(badge.value, 0, 0.6);
        settle = _span(badge.value, 0.35, 1);
    }
    if (scale <= 0) return;
    final shake = sin(settle * pi * 4) * 0.2 * (1 - settle);
    final dark = const Color(0xFF141414).withValues(alpha: 0.75);
    canvas
      ..save()
      ..translate(c.dx + 44, c.dy - 22)
      ..rotate(shake)
      ..scale(scale)
      ..drawCircle(Offset.zero, 16, Paint()..color = KanadeColors.lime)
      ..drawLine(
        const Offset(0, -7),
        const Offset(0, 2),
        Paint()
          ..color = dark
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      )
      ..drawCircle(const Offset(0, 8), 2.4, Paint()..color = dark)
      ..restore();
  }

  /// 信号：中心一个点，外面三道弧。第 0 格是点，1..3 是弧。
  void _signal(Canvas canvas, Offset base, double t) {
    // 断开时的暗色，也是开场动画结束时的颜色
    final dim = muted.withValues(alpha: 0.27);
    for (var i = 0; i < 4; i++) {
      double grow;
      Color color;
      switch (phase) {
        case _ErrorPhase.intro:
          grow = i == 0
              ? _popIn(t, 0.25, 0.45)
              : Curves.easeOutCubic.transform(
                  _span(t, 0.2 + i * 0.1, 0.4 + i * 0.1),
                );
          final fade = 1 - 0.55 * _span(t, 0.7, 0.85);
          color = muted.withValues(alpha: 0.6 * fade);
        case _ErrorPhase.retrying:
          // 一格格亮成绿色，最后一起暗下去，循环
          final p = loop.value;
          final lit =
              _span(p, i * 0.15, i * 0.15 + 0.15) * (1 - _span(p, 0.8, 1));
          grow = 1;
          color = Color.lerp(dim, KanadeColors.lime, lit)!;
        case _ErrorPhase.failed:
          grow = 1;
          color = dim;
      }
      if (grow <= 0) continue;
      if (i == 0) {
        canvas.drawCircle(base, 4 * grow, Paint()..color = color);
        continue;
      }
      canvas.drawArc(
        Rect.fromCircle(center: base, radius: 8.0 + (i - 1) * 10),
        -pi / 2 - 0.75 * grow,
        1.5 * grow,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_ErrorPainter old) =>
      old.phase != phase ||
      old.intro != intro ||
      old.loop != loop ||
      old.badge != badge ||
      old.cloud != cloud ||
      old.muted != muted;
}
