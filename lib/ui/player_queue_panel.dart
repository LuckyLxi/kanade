part of 'player_page.dart';

class _QueuePanel extends StatefulWidget {
  const _QueuePanel({super.key, this.onPullStart, this.onPull, this.onPullEnd});

  /// 窄屏：列表已经在最顶上还往下拉时，这次拖动改成翻回主页面，跟着手指走。
  /// [onPull] 给竖直位移，[onPullEnd] 给松手时的竖直速度。
  final VoidCallback? onPullStart;
  final ValueChanged<double>? onPull;
  final ValueChanged<double>? onPullEnd;

  @override
  State<_QueuePanel> createState() => _QueuePanelState();
}

class _QueuePanelState extends State<_QueuePanel> {
  late final ScrollController _scroll = SmoothScrollController(
    initialScrollOffset: QueueList.initialOffset(
      context.read<PlayerController>().index,
    ),
  );

  /// 直接看手指，不进手势竞争：比列表的滚动手势先一步判断是不是在顶上往下拉。
  VelocityTracker? _tracker;
  double _moved = 0;
  bool _decided = false;
  bool _pulling = false;

  /// 这次按在了拖动手柄上。手柄里的监听比这里的 [_onDown] 先收到按下。
  bool _onHandle = false;

  void _onDown(PointerDownEvent e) {
    final onHandle = _onHandle;
    _onHandle = false;
    if (widget.onPull == null || onHandle) return;
    _tracker = VelocityTracker.withKind(e.kind)
      ..addPosition(e.timeStamp, e.position);
    _moved = 0;
    _decided = false;
  }

  void _onMove(PointerMoveEvent e) {
    final tracker = _tracker;
    if (tracker == null) return;
    tracker.addPosition(e.timeStamp, e.position);
    if (_pulling) {
      widget.onPull!(e.delta.dy);
      return;
    }
    if (_decided) return;
    _moved += e.delta.dy;
    // 比列表滚动的判定距离小，列表还没开始滚就决定好
    if (_moved.abs() < 8) return;
    _decided = true;
    final atTop =
        _scroll.hasClients &&
        _scroll.position.pixels <= _scroll.position.minScrollExtent;
    if (_moved < 0 || !atTop) return;
    // 拉的时候列表本身不能滚，换掉滚动物理也会结束列表已经开始的那次滚动
    setState(() => _pulling = true);
    widget.onPullStart!();
    widget.onPull!(_moved);
  }

  void _onUp(PointerEvent e, {required bool cancel}) {
    final tracker = _tracker;
    _tracker = null;
    if (!_pulling) return;
    setState(() => _pulling = false);
    widget.onPullEnd!(
      cancel || tracker == null ? 0 : tracker.getVelocity().pixelsPerSecond.dy,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 20, 12),
          child: Text(
            l.upNext,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ),
        Expanded(
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (r) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.black,
                Colors.black,
                Colors.transparent,
              ],
              stops: [0, 0.04, 0.9, 1],
            ).createShader(r),
            child: Listener(
              onPointerDown: _onDown,
              onPointerMove: _onMove,
              onPointerUp: (e) => _onUp(e, cancel: false),
              onPointerCancel: (e) => _onUp(e, cancel: true),
              child: QueueList(
                controller: _scroll,
                physics: _pulling ? const NeverScrollableScrollPhysics() : null,
                color: Colors.white,
                dragTint: const Color(0x59303030),
                // 在手柄上按下是要拖动排序，不当成往下拉翻回主页面
                onHandleDown: () => _onHandle = true,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
