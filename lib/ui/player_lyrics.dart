import 'dart:io' show Platform;
import 'dart:math' show max, min, pi, sin;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../player/player_controller.dart';
import '../settings/lyric_settings.dart';
import '../src/rust/api/types.dart';
import 'smooth_scroll.dart';

/// Apple Music 式歌词：大号粗体，当前行从左到右逐渐点亮，
/// 离当前行越远越暗越模糊。用户手动滚动时调亮歌词并取消模糊，3 秒后恢复自动跟随。
/// 字号、粗细、对齐、模糊和波浪错开按 [LyricSettings] 来。
class LyricView extends StatefulWidget {
  const LyricView({super.key, this.fontSize = 28});

  /// 默认字号。用户调过时按 [LyricSettings.fontSize] 相对默认 28 的比例缩放，宽屏的 36 也跟着变。
  final double fontSize;

  @override
  State<LyricView> createState() => _LyricViewState();
}

/// 换句时每一行滑到新位置、放大缩小用的时长。
const _glide = Duration(milliseconds: 700);

/// 往下每一行比上一行晚这么久出发，一句接一句像波浪传下去；最多错开 [_staggerSteps] 步。
const _stagger = Duration(milliseconds: 45);
const _staggerSteps = 8;

class _LyricViewState extends State<LyricView> with TickerProviderStateMixin {
  late final PlayerController _player = context.read<PlayerController>();
  final _scroll = SmoothScrollController();
  List<GlobalKey> _keys = [];
  Lyric? _lyric;
  int _current = -1;

  /// 用户正在手动滚动（停手 3 秒内）：歌词都调亮方便看。只有各行的明暗听它，切换时不用整页重建。
  final _free = ValueNotifier(false);
  DateTime _userScrolledAt = DateTime(0);

  /// 模糊的强弱：手动滚动时渐渐变清楚，回到自动跟随时再糊回去。
  late final _blur = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: 1,
  );

  /// 刚打开或换了歌词：直接停到当前行，不从第一行滚下来。
  bool _jump = true;

  /// 罗马音、翻译显示到几成，0 收起、1 展开。开关一变，各行下面的小字跟着慢慢展开或收起。
  late final AnimationController _romajiShown;
  late final AnimationController _transShown;
  late bool _romaji;
  late bool _translation;

  /// 展开收起期间各行高度一直在变，排版时把当前行按在原地，见 [_KeepAnchor]。
  bool _anchoring = false;

  /// 换句时整页先一下跳到位，每行再从原来的位置滑过去。
  /// 每行各自记着离新位置还差多远（[_off]）、滑得多快（[_vel]）、什么时候出发（[_startAt]）。
  /// 连着换句（比如开头 0.2 秒一句的制作人员名单）时在各行眼下的位置上接着算：
  /// 正在滑的行接着滑，停着的行按波浪顺序出发，哪一行都不会往回跳。
  List<double> _off = [];
  List<double> _vel = [];
  List<Duration> _startAt = [];
  final _clock = Stopwatch()..start();
  Duration _lastTick = Duration.zero;
  late final Ticker _waveTicker = createTicker(_onWaveTick);

  /// 每帧滑动后通知各行挪位置。
  final _waveTick = ValueNotifier(0);

  /// 这一波从哪一句开始、往哪边滑（内容往上滑为 1）。
  int _waveFrom = 0;
  int _waveDir = 1;

  /// 关掉时所有行同时出发。
  bool _staggered = true;

  /// 各行拉回原位的弹簧：临界阻尼不回弹，大约半秒滑到位。
  static const _omega = 11.0;

  @override
  void initState() {
    super.initState();
    _player.position.addListener(_onPosition);
    _free.addListener(() => _free.value ? _blur.reverse() : _blur.forward());
    final s = context.read<LyricSettings>();
    _romaji = s.romaji;
    _translation = s.translation;
    _romajiShown = _revealController(_romaji);
    _transShown = _revealController(_translation);
  }

  AnimationController _revealController(bool shown) =>
      AnimationController(vsync: this, duration: _glide, value: shown ? 1 : 0)
        ..addStatusListener(_onRevealStatus);

  bool get _revealing => _romajiShown.isAnimating || _transShown.isAnimating;

  void _reveal(AnimationController c, bool shown) {
    _anchoring = true;
    c.animateTo(shown ? 1 : 0, curve: Curves.easeOutCubic);
  }

  void _onRevealStatus(AnimationStatus _) {
    if (_revealing) return;
    // 停下的这一帧高度还在变，排完这一帧再放开
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_revealing) _anchoring = false;
    });
  }

  (double, FontWeight, bool)? _font;
  Size? _size;

  void _anchorOneFrame() {
    _anchoring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_revealing) _anchoring = false;
    });
  }

  @override
  void dispose() {
    _romajiShown.dispose();
    _transShown.dispose();
    _player.position.removeListener(_onPosition);
    _free.dispose();
    _blur.dispose();
    _waveTicker.dispose();
    _waveTick.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onPosition() {
    final free =
        DateTime.now().difference(_userScrolledAt) < const Duration(seconds: 3);
    final i = _player.lyricIndexAt(_player.position.value);
    if (_free.value != free) {
      _free.value = free;
      // 手动滚动结束，回到当前行
      if (!free) _follow(i);
    }
    if (i == _current) return;
    setState(() {
      _current = i;
      _waveFrom = i;
    });
    if (free) return;
    _follow(i);
  }

  /// 第 [i] 行在这一波里第几个出发：顺着滑动方向在前面的先走，往后一行晚一步，
  /// 这样各行只会拉开、不会叠到一起。往下翻（内容往上滑）时上面的先走，往回跳时下面的先走。
  int _step(int i) => !_staggered
      ? 0
      : (_waveDir > 0 ? i - _waveFrom + 1 : _waveFrom - i + 1).clamp(
          0,
          _staggerSteps,
        );

  /// 第 [i] 行这一刻离它的新位置还差多少。
  double _offset(int i) => i < _off.length ? _off[i] : 0;

  void _resetWave(int lines) {
    _waveTicker.stop();
    _off = List.filled(lines, 0);
    _vel = List.filled(lines, 0);
    _startAt = List.filled(lines, Duration.zero);
  }

  void _follow(int i) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = i >= 0 && i < _keys.length ? _keys[i].currentContext : null;
      if (ctx == null || !_scroll.hasClients) return;
      final jump = _jump;
      _jump = false;
      final before = _scroll.position.pixels;
      Scrollable.ensureVisible(ctx, alignment: 0.3);
      final moved = _scroll.position.pixels - before;
      if (jump || moved == 0) return;
      // 内容一下挪了 moved，每行先原地补回这段，再自己滑过去
      final now = _clock.elapsed;
      _waveDir = moved > 0 ? 1 : -1;
      for (var j = 0; j < _off.length; j++) {
        if (_off[j] == 0 && _vel[j] == 0) {
          _startAt[j] = now + _stagger * _step(j);
        }
        _off[j] += moved;
      }
      if (!_waveTicker.isActive) {
        _lastTick = now;
        _waveTicker.start();
      }
    });
  }

  void _onWaveTick(Duration _) {
    final now = _clock.elapsed;
    // 掉帧时步长也别太大，弹簧算式才稳
    final dt = min((now - _lastTick).inMicroseconds / 1e6, 1 / 30);
    _lastTick = now;
    var moving = false;
    // 滑动中的行按小数像素画（见 _RenderLyricBlur.paint），剩不到 0.05 个物理像素才收到 0，看不出来
    final px = View.of(context).devicePixelRatio;
    for (var j = 0; j < _off.length; j++) {
      if (_off[j] == 0 && _vel[j] == 0) continue;
      moving = true;
      if (now < _startAt[j]) continue;
      _vel[j] += (-_omega * _omega * _off[j] - 2 * _omega * _vel[j]) * dt;
      _off[j] += _vel[j] * dt;
      if (_off[j].abs() * px < 0.05 && _vel[j].abs() * px < 3) {
        _off[j] = 0;
        _vel[j] = 0;
      }
    }
    _waveTick.value++;
    if (!moving) _waveTicker.stop();
  }

  @override
  Widget build(BuildContext context) {
    final lyric = context.select<PlayerController, Lyric?>((p) => p.lyric);
    if (!identical(lyric, _lyric)) {
      _lyric = lyric;
      _keys = List.generate(lyric?.lines.length ?? 0, (_) => GlobalKey());
      _resetWave(_keys.length);
      _current = _player.lyricIndexAt(_player.position.value);
      _jump = true;
      _follow(_current);
    }
    final romaji = context.select<LyricSettings, bool>((s) => s.romaji);
    final translation = context.select<LyricSettings, bool>(
      (s) => s.translation,
    );
    final wordByWord = context.select<LyricSettings, bool>((s) => s.wordByWord);
    final fontScale = context.select<LyricSettings, double>(
      (s) => s.fontSize / LyricSettings.defaultFontSize,
    );
    final weight = context.select<LyricSettings, FontWeight>((s) => s.weight);
    final centered = context.select<LyricSettings, bool>((s) => s.centered);
    final blur = context.select<LyricSettings, bool>((s) => s.blur);
    _staggered = context.select<LyricSettings, bool>((s) => s.stagger);
    final font = (fontScale, weight, centered);
    if (font != _font) {
      // 字号、粗细、对齐一变各行高度都变，当前行按在原地，不被挤出屏幕
      if (_font != null) _anchorOneFrame();
      _font = font;
    }
    if (romaji != _romaji) {
      _romaji = romaji;
      _reveal(_romajiShown, romaji);
    }
    if (translation != _translation) {
      _translation = translation;
      _reveal(_transShown, translation);
    }
    final l = AppLocalizations.of(context);
    final big = TextStyle(
      fontSize: widget.fontSize * fontScale,
      fontWeight: weight,
      height: 1.25,
    );
    if (lyric == null || (lyric.lines.isEmpty && lyric.plain.isEmpty)) {
      return Center(
        child: Text(
          l.noLyrics,
          style: big.copyWith(color: Colors.white54, fontSize: 20),
        ),
      );
    }
    // 桌面端默认会给可滚动区域加滚动条，歌词不需要
    final noScrollbar = ScrollConfiguration.of(context)
        .copyWith(scrollbars: false);
    if (lyric.lines.isEmpty) {
      return ScrollConfiguration(
        behavior: noScrollbar,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 120),
          child: Text(
            lyric.plain,
            textAlign: centered ? TextAlign.center : TextAlign.start,
            style: big.copyWith(
              fontSize: big.fontSize! * 0.7,
              color: Colors.white70,
            ),
          ),
        ),
      );
    }

    return NotificationListener<UserScrollNotification>(
      onNotification: (_) {
        _userScrolledAt = DateTime.now();
        _free.value = true;
        return false;
      },
      child: ShaderMask(
        shaderCallback: (r) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.black,
            Colors.black,
            Colors.transparent,
          ],
          stops: [0, 0.1, 0.85, 1],
        ).createShader(r),
        blendMode: BlendMode.dstIn,
        child: LayoutBuilder(
          builder: (context, c) {
            // 窗口大小一变上面各行折行跟着变，当前行按在原地，不先跑开再等换句时回正
            if (_size != null && _size != c.biggest) _anchorOneFrame();
            _size = c.biggest;
            return ScrollConfiguration(
              behavior: noScrollbar,
              child: SingleChildScrollView(
                controller: _scroll,
                padding: EdgeInsets.fromLTRB(
                  12,
                  c.maxHeight * 0.3,
                  12,
                  c.maxHeight * 0.6,
                ),
                child: _KeepAnchor(
                  anchor: _current >= 0 && _current < _keys.length
                      ? _keys[_current]
                      : null,
                  scroll: _scroll,
                  active: () => _anchoring,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, line) in lyric.lines.indexed)
                        // key 挂在平移外面：找当前行位置时不算还没滑完的那段
                        KeyedSubtree(
                          key: _keys[i],
                          child: AnimatedBuilder(
                            animation: _waveTick,
                            builder: (_, child) => Transform.translate(
                              offset: Offset(0, _offset(i)),
                              child: child,
                            ),
                            child: _Line(
                              line: line,
                              nextMs: i + 1 < lyric.lines.length
                                  ? lyric.lines[i + 1].timeMs
                                  : null,
                              distance: _current < 0
                                  ? i + 1
                                  : (i - _current).abs(),
                              active: i == _current,
                              wave: () => _offset(i),
                              romaji: _romajiShown,
                              translation: _transShown,
                              wordByWord: wordByWord,
                              centered: centered,
                              free: _free,
                              blur: blur ? _blur : kAlwaysDismissedAnimation,
                              // 上一波还没滑完又换句：大小明暗也直接接着变，不再停下来等
                              delay: _free.value || _waveTicker.isActive
                                  ? Duration.zero
                                  : _stagger * _step(i),
                              style: big,
                              onTap: () {
                                _userScrolledAt = DateTime(0);
                                _player.seek(
                                  Duration(milliseconds: line.timeMs),
                                );
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 每次排版后量一下 [anchor] 这一行挪了多少，[active] 时把滚动位置补上同样的距离：
/// 罗马音、翻译展开收起时当前行停在原地，上面的行往上长、下面的行往下推。
/// 在排版里直接改滚动位置，这一帧画出来就是补好的，不会先跳一下再回来。
class _KeepAnchor extends SingleChildRenderObjectWidget {
  const _KeepAnchor({
    required this.anchor,
    required this.scroll,
    required this.active,
    super.child,
  });

  final GlobalKey? anchor;
  final ScrollController scroll;
  final bool Function() active;

  @override
  _RenderKeepAnchor createRenderObject(BuildContext context) =>
      _RenderKeepAnchor(anchor, scroll, active);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderKeepAnchor renderObject,
  ) {
    renderObject
      ..anchor = anchor
      ..scroll = scroll
      ..active = active;
  }
}

class _RenderKeepAnchor extends RenderProxyBox {
  _RenderKeepAnchor(this._anchor, this.scroll, this.active);

  GlobalKey? _anchor;
  set anchor(GlobalKey? value) {
    if (_anchor == value) return;
    _anchor = value;
    _lastY = null;
  }

  ScrollController scroll;
  bool Function() active;
  double? _lastY;

  @override
  void performLayout() {
    super.performLayout();
    final box = _anchor?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) {
      _lastY = null;
      return;
    }
    // 不算换句时那段还没滑完的平移
    final y = box.localToGlobal(Offset.zero, ancestor: this).dy;
    final last = _lastY;
    _lastY = y;
    if (last == null || y == last || !active() || !scroll.hasClients) return;
    final position = scroll.position;
    if (position.hasPixels) position.correctBy(y - last);
  }
}

/// 罗马音、翻译这种跟在歌词下面的小字：随 [shown] 从上往下展开、淡入，收起时反过来。
/// 完全收起时不建，不排版也不画。
class _Reveal extends StatelessWidget {
  const _Reveal({required this.shown, required this.child});

  final Animation<double> shown;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: shown,
    builder: (_, child) {
      final t = shown.value;
      if (t == 0) return const SizedBox.shrink();
      return ClipRect(
        clipBehavior: t < 1 ? Clip.hardEdge : Clip.none,
        child: Align(
          alignment: AlignmentDirectional.topStart,
          widthFactor: 1,
          heightFactor: t,
          // 比高度晚一点亮起来，收起时先暗下去
          child: Opacity(opacity: t * t, child: child),
        ),
      );
    },
    child: child,
  );
}

/// 离当前行越远越模糊：按这一行在屏幕上的位置算，当前行附近是清楚的，往上往下逐渐变糊。
/// 滤镜加在行的重绘边界外面，行本身不用重画；只有屏幕里看得见、而且需要糊的行才有滤镜。
///
/// 这一行的缩放也在这里做：大小在变的时候和模糊合成同一个滤镜。分开成两层套着的话
/// （模糊滤镜里面再套一层按图片缩放的滤镜），Windows 上这一行滑动时会整行消失几帧，看着就是闪。
/// 模糊都是按缩放之前的大小算的，所以小一号的行实际糊得也略轻一点。
class _LyricBlur extends SingleChildRenderObjectWidget {
  const _LyricBlur({
    required this.active,
    required this.strength,
    required this.scale,
    required this.scaling,
    required this.wave,
    required this.centered,
    super.child,
  });

  final bool active;

  /// 这一行离新位置还差多少，见 [_Line.wave]。
  final ValueGetter<double> wave;

  /// 1 是正常模糊，0 是完全不糊（手动滚动时）。
  final Animation<double> strength;

  /// 这一行眼下的大小，左对齐时以左边中点为准，居中时以中间略偏上为准。
  final double scale;

  /// 按图片缩放、模糊；false 时直接画字，只用于停稳的当前句（原大小、不糊），见 [_Line]。
  final bool scaling;
  final bool centered;

  @override
  _RenderLyricBlur createRenderObject(BuildContext context) => _RenderLyricBlur(
    active,
    strength,
    scale,
    scaling,
    wave,
    centered,
    MediaQuery.devicePixelRatioOf(context),
  );

  @override
  void updateRenderObject(BuildContext context, _RenderLyricBlur renderObject) {
    renderObject
      ..active = active
      ..strength = strength
      ..scale = scale
      ..scaling = scaling
      ..wave = wave
      ..centered = centered
      ..pixelRatio = MediaQuery.devicePixelRatioOf(context);
  }
}

class _RenderLyricBlur extends RenderProxyBox {
  _RenderLyricBlur(
    this._active,
    this._strength,
    this._scale,
    this._scaling,
    this.wave,
    this._centered,
    this._pixelRatio,
  );

  /// 滑动时外面的平移每帧都会让这一行重画，到时候读最新的值，换了也不用另外重画
  ValueGetter<double> wave;

  double _pixelRatio;
  set pixelRatio(double value) {
    if (_pixelRatio == value) return;
    _pixelRatio = value;
    markNeedsPaint();
  }

  bool _centered;
  set centered(bool value) {
    if (_centered == value) return;
    _centered = value;
    markNeedsPaint();
  }

  /// 缩放的原点。居中时放在中间偏上：下面跟着翻译、罗马音时，原文看着是从自己的中心放大。
  Offset get _origin => _centered
      ? Offset(size.width / 2, size.height * 0.4)
      : Offset(0, size.height / 2);

  double _scale;
  set scale(double value) {
    if (_scale == value) return;
    _scale = value;
    markNeedsPaint();
  }

  bool _scaling;
  set scaling(bool value) {
    if (_scaling == value) return;
    _scaling = value;
    markNeedsPaint();
  }

  Matrix4 get _matrix {
    final o = _origin;
    return Matrix4.translationValues(o.dx, o.dy, 0)
      ..scaleByDouble(_scale, _scale, 1, 1)
      ..translateByDouble(-o.dx, -o.dy, 0, 1);
  }

  final _transformLayer = LayerHandle<TransformLayer>();

  bool _active;
  set active(bool value) {
    if (_active == value) return;
    _active = value;
    markNeedsPaint();
  }

  Animation<double> _strength;
  set strength(Animation<double> value) {
    if (_strength == value) return;
    if (attached) _strength.removeListener(markNeedsPaint);
    _strength = value;
    if (attached) _strength.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  final _filterLayer = LayerHandle<ImageFilterLayer>();

  /// 滤镜按模糊程度存着复用，不会每帧新建。每 0.05 个像素一档，最糊 4.8 个逻辑像素：
  /// 档位要细，粗了（比如 0.6 一档）歌词滑过档位时清晰度会突然跳一下，看着就是在闪。
  static const _step = 0.05;
  static const _maxSteps = 96;
  static final _filters = <int, ui.ImageFilter>{};

  static ui.ImageFilter _filter(int steps) =>
      _filters[steps] ??= ui.ImageFilter.blur(
        sigmaX: steps * _step,
        sigmaY: steps * _step,
        tileMode: TileMode.decal,
      );

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _strength.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _strength.removeListener(markNeedsPaint);
    super.detach();
  }

  int _blurSteps() {
    if (_active || _strength.value == 0) return 0;
    final viewport = RenderAbstractViewport.of(this) as RenderBox;
    final height = viewport.size.height;
    if (height == 0) return 0;
    final y = localToGlobal(size.center(Offset.zero), ancestor: viewport).dy;
    if (y + size.height / 2 <= 0 || y - size.height / 2 >= height) return 0;
    // 当前行停在离顶 30% 的地方，从它往外逐渐变糊，紧挨着的上一句下一句也带一点。
    // 往上糊得快，到离顶 8% 最糊；往下慢一些，到离顶 84% 才最糊。
    final away = y - height * 0.3;
    final t = away < 0 ? -away / (height * 0.22) : away / (height * 0.54);
    return (t.clamp(0.0, 1.0) * _strength.value * _maxSteps).round();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // 这一行停下的位置对齐到整数物理像素。不对齐的话，按图片画时字落在小数像素上，
    // 直接画字时又落到整像素上：当前句停稳换画法那一下会挪 1 像素。
    // 只对齐终点、整段滑动都补同样的量，滑动中还是按小数像素走：按整像素走的话最后几个像素一格一格地挪，看着发僵
    final shift = wave();
    final rest = (localToGlobal(Offset.zero) - Offset(0, shift)) * _pixelRatio;
    offset +=
        Offset(
          rest.dx.roundToDouble() - rest.dx,
          rest.dy.roundToDouble() - rest.dy,
        ) /
        _pixelRatio;
    // 滑动中的当前句也按图片画：直接画字会落到整像素上
    if (_scaling || shift != 0) {
      // 缩放和模糊合成一个滤镜，先糊再缩。写成先缩再糊的话，手机上实际出来的还是先糊再缩，模糊对不上写的强度
      final steps = _blurSteps();
      _transformLayer.layer = null;
      // 图层本身停在终点，还没滑完的那段也放进滤镜里挪：Windows 上图层的位置会取整，滤镜里的才按小数像素插值
      final resize = ui.ImageFilter.matrix(
        (Matrix4.translationValues(0, shift, 0)..multiply(_matrix)).storage,
        filterQuality: FilterQuality.medium,
      );
      final layer = _filterLayer.layer ??= ImageFilterLayer();
      layer
        ..offset = offset - Offset(0, shift)
        ..imageFilter = steps == 0
            ? resize
            : ui.ImageFilter.compose(outer: resize, inner: _filter(steps));
      context.pushLayer(
        layer,
        super.paint,
        Offset.zero,
        childPaintBounds: paintBounds,
      );
      return;
    }
    // 停稳的当前句：直接画字
    _filterLayer.layer = null;
    _transformLayer.layer = context.pushTransform(
      needsCompositing,
      offset,
      _matrix,
      super.paint,
      oldLayer: _transformLayer.layer,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(_matrix);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return result.addWithPaintTransform(
      transform: _matrix,
      position: position,
      hitTest: (result, position) =>
          super.hitTestChildren(result, position: position),
    );
  }

  @override
  void dispose() {
    _filterLayer.layer = null;
    _transformLayer.layer = null;
    super.dispose();
  }
}

/// 一句歌词：当前句最大最亮，往外一级比一级小、一级比一级暗。
/// 缩小的行一直当成图片缩放，不在每个中间尺寸重新画字（那样中日文字多时显存会暴涨）；
/// 停稳的当前句按原大小直接画。
/// 明暗用透明度图层调，字本身一直是白色：改文字颜色会让这一行重新排版，
/// 开始手动滚动时全部歌词一起变亮，每帧重排上百行就会卡。
class _Line extends StatelessWidget {
  const _Line({
    required this.line,
    required this.nextMs,
    required this.distance,
    required this.active,
    required this.wave,
    required this.romaji,
    required this.translation,
    required this.wordByWord,
    required this.centered,
    required this.free,
    required this.blur,
    required this.delay,
    required this.style,
    required this.onTap,
  });

  final LyricLine line;
  final int? nextMs;
  final int distance;
  final bool active;

  /// 这一行眼下离新位置还差多少（外面的平移），滑完是 0。
  final ValueGetter<double> wave;

  /// 罗马音、翻译显示到几成，见 [_Reveal]。
  final Animation<double> romaji;
  final Animation<double> translation;
  final bool wordByWord;
  final bool centered;
  final ValueListenable<bool> free;

  /// 模糊的强弱，见 [_LyricBlur.strength]。
  final Animation<double> blur;

  /// 换句时这一行晚多久开始变，跟着整页的波浪一起。
  final Duration delay;
  final TextStyle style;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    double opacity(bool free) => active
        ? 1.0
        : free
        ? 0.55
        : (0.4 - distance * 0.05).clamp(0.12, 0.4);
    // 当前句 1，旁边一句 0.88，再往外每句小 0.03，最小 0.8。
    // 手动滚动时不改大小：那一下全部歌词一起缩放，每行都要当图片缩，会卡
    final scale = active ? 1.0 : (0.91 - distance * 0.03).clamp(0.8, 0.88);
    final empty = line.text.trim().isEmpty;
    // 小字比原文细两档，默认 w800 时就是 w600；最细到 w300，再细小字就看不清了
    final transStyle = style.copyWith(
      fontSize: style.fontSize! * 0.6,
      fontWeight: FontWeight.values[max(2, style.fontWeight!.value ~/ 100 - 3)],
    );
    final align = centered ? TextAlign.center : TextAlign.start;
    final duration = _glide + delay;
    final curve = Interval(
      delay.inMilliseconds / duration.inMilliseconds,
      1,
      curve: Curves.easeOutCubic,
    );

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        hoverColor: Colors.white10,
        splashColor: Colors.white12,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: scale),
          duration: duration,
          curve: curve,
          builder: (_, s, child) => _LyricBlur(
            active: active,
            strength: blur,
            scale: s,
            // 只有停稳的当前句直接画字，其余一直按图片缩放：两种画法缩小后落的像素差零点几到一个多像素，
            // 停稳那一刻一换，字就往上或往旁边挪一下。当前句要等完全到 1 才换，差一点点（0.999）时直接画字也会偏 1 像素
            scaling: !active || s != scale,
            wave: wave,
            centered: centered,
            // 每行的内容单独一层：滑动、缩放、模糊都只动图层，当前行逐帧点亮也只重画它自己
            child: RepaintBoundary(
              // Windows 上手动滚动时，内容窄的行（“男：”这种）会被引擎当成在屏幕外整行跳过不画。
              // 垫一层几乎透明的整行底色，让每行的内容范围都和行一样宽
              child: Platform.isWindows
                  ? DecoratedBox(
                      decoration: const BoxDecoration(color: Color(0x01000000)),
                      child: child,
                    )
                  : child,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: empty
                ? _InterludeDots(
                    active: active,
                    startMs: line.timeMs,
                    nextMs: nextMs,
                    size: style.fontSize! * 0.35,
                    centered: centered,
                  )
                : ValueListenableBuilder(
                    valueListenable: free,
                    builder: (_, free, child) => TweenAnimationBuilder<double>(
                      tween: Tween(end: opacity(free)),
                      duration: duration,
                      curve: curve,
                      builder: (_, o, child) =>
                          Opacity(opacity: o, child: child),
                      child: child,
                    ),
                    child: Column(
                      crossAxisAlignment: centered
                          ? CrossAxisAlignment.center
                          : CrossAxisAlignment.start,
                      children: [
                        active
                            ? _Sweep(
                                line: line,
                                nextMs: nextMs,
                                words: wordByWord ? line.words : const [],
                                style: style,
                                centered: centered,
                              )
                            : Text(
                                line.text,
                                textAlign: align,
                                style: style.copyWith(color: Colors.white),
                              ),
                        if (line.roma.isNotEmpty)
                          _Reveal(
                            shown: romaji,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                line.roma,
                                textAlign: align,
                                style: transStyle.copyWith(
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                          ),
                        if (line.trans.isNotEmpty)
                          _Reveal(
                            shown: translation,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                line.trans,
                                textAlign: align,
                                style: transStyle.copyWith(
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// 当前行从左往右点亮：有逐字时间就亮到正在唱的字，否则按本行到下一行的时间比例推进。
/// 一句歌词折成好几行时一行一行亮，每行分到的时间按这一行的字数算。
class _Sweep extends StatefulWidget {
  const _Sweep({
    required this.line,
    required this.nextMs,
    required this.words,
    required this.style,
    required this.centered,
  });

  final LyricLine line;
  final int? nextMs;

  /// 空的就按整行时间亮。
  final List<LyricWord> words;
  final TextStyle style;
  final bool centered;

  @override
  State<_Sweep> createState() => _SweepState();
}

class _SweepState extends State<_Sweep> with SingleTickerProviderStateMixin {
  _SweepText? _text;

  // 播放器几十毫秒才报一次进度。两次之间按经过的时间往前推，
  // 每个字到点就亮，唱完的句子在换句前已经全亮，换句时不会一下变白
  late final PlayerController _player = context.read<PlayerController>();
  late final Ticker _ticker = createTicker((_) => _advance());
  final _clock = Stopwatch()..start();
  final _ms = ValueNotifier<double>(0);
  Duration? _reported;
  int _reportedAt = 0;

  /// [_ms] 比它所依据的那次进度多推了多少毫秒。
  int _lead = 0;

  @override
  void initState() {
    super.initState();
    _player.position.addListener(_advance);
    _player.addListener(_onPlaying);
    _onPlaying();
    _advance();
  }

  // 和 LyricsFeed 一样：缓冲、加载时进度不走；暂停淡出时 playing 已是 false，进度还在走
  bool get _moving =>
      _player.advancing && !_player.buffering && !_player.loading;

  void _onPlaying() {
    final moving = _moving;
    if (moving == _ticker.isActive) return;
    // 停着的那段时间不能算进往前推的量，否则一恢复就跳出去一截
    _reportedAt = _clock.elapsedMilliseconds;
    moving ? _ticker.start() : _ticker.stop();
  }

  void _advance() {
    final pos = _player.position.value;
    if (pos != _reported) {
      _reported = pos;
      _reportedAt = _clock.elapsedMilliseconds;
    }
    final ahead = _ticker.isActive
        ? min(_clock.elapsedMilliseconds - _reportedAt, 300)
        : 0;
    final ms = (pos.inMilliseconds + ahead).toDouble();
    // 推过头后播放器报回来的会小一点，少得不超过推过的量就不往回退；再多是拖了进度条，要跟过去
    if (ms < _ms.value && _ms.value - ms <= _lead) return;
    _lead = ahead;
    _ms.value = ms;
  }

  /// 文字、字体和宽度不变就沿用上次的排版，播放进度变化时只重画。
  _SweepText _layout(
    TextStyle style,
    TextScaler scaler,
    Locale? locale,
    TextHeightBehavior? heights,
    double width,
  ) {
    final t = _text;
    if (t != null &&
        t.width == width &&
        t.text == widget.line.text &&
        t.style == style &&
        t.scaler == scaler &&
        t.locale == locale &&
        t.heights == heights &&
        t.centered == widget.centered) {
      return t;
    }
    t?.dispose();
    return _text = _SweepText(
      widget.line.text,
      style,
      scaler,
      locale,
      heights,
      width,
      widget.centered,
    );
  }

  @override
  void dispose() {
    _player.position.removeListener(_advance);
    _player.removeListener(_onPlaying);
    _ticker.dispose();
    _ms.dispose();
    _text?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final words = widget.words;
    // 行间隔太长（间奏）时只按 6 秒算，避免长时间半亮
    final span = ((widget.nextMs ?? line.timeMs + 5000) - line.timeMs).clamp(
      800,
      6000,
    );
    double progress(double ms) => words.isEmpty
        ? ((ms - line.timeMs) / span).clamp(0.0, 1.0)
        : _sungChars(words, ms);
    // 自己排版不会自动带上主题字体、字号缩放和语言（中文标点选哪套字体），要和旁边用 Text 的行一致
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final scaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    final heights = DefaultTextStyle.of(context).textHeightBehavior;
    return LayoutBuilder(
      builder: (context, c) {
        final text = _layout(style, scaler, locale, heights, c.maxWidth);
        return Semantics(
          label: line.text,
          child: ValueListenableBuilder(
            valueListenable: _ms,
            builder: (_, ms, _) => CustomPaint(
              size: Size(text.lit.width, text.lit.height),
              painter: _SweepPainter(
                text,
                progress(ms),
                byChars: words.isNotEmpty,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 一句歌词排好版的亮、暗两份，以及每一行的位置和它在整句进度里占的区间。
class _SweepText {
  _SweepText(
    this.text,
    this.style,
    this.scaler,
    this.locale,
    this.heights,
    this.width,
    this.centered,
  ) {
    // 居中时占满整宽，每行在里面居中，和旁边居中的 Text 位置一致
    TextPainter painter(InlineSpan span) => TextPainter(
      text: span,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      locale: locale,
      textHeightBehavior: heights,
    )..layout(minWidth: centered ? width : 0, maxWidth: width);
    lit = painter(
      TextSpan(
        text: text,
        style: style.copyWith(color: Colors.white),
      ),
    );

    final metrics = lit.computeLineMetrics();
    final ranges = <TextRange>[];
    final rows = <Rect>[];
    var top = 0.0;
    for (final m in metrics) {
      final start = lit.getPositionForOffset(
        Offset(m.left + 1, top + m.height / 2),
      );
      ranges.add(lit.getLineBoundary(start));
      rows.add(Rect.fromLTWH(m.left, top, m.width, m.height));
      top += m.height;
    }
    final chars = [for (final r in ranges) max(1, r.end - r.start)];
    final total = chars.fold(0, (a, b) => a + b);
    var done = 0;
    for (final (i, row) in rows.indexed) {
      lines.add((
        row: row,
        from: done / total,
        to: (done + chars[i]) / total,
        start: ranges[i].start,
        end: ranges[i].end,
      ));
      done += chars[i];
    }
    // 每行单独一份，只有这一行的字是白的：按行盖遮罩时，切不到上下行伸过来的笔画（比如 y 的尾巴）
    for (final l in lines) {
      rowText.add(
        lines.length == 1
            ? lit
            : painter(
                TextSpan(
                  style: style.copyWith(color: Colors.transparent),
                  children: [
                    TextSpan(text: text.substring(0, l.start)),
                    TextSpan(
                      text: text.substring(l.start, l.end),
                      style: const TextStyle(color: Colors.white),
                    ),
                    TextSpan(text: text.substring(l.end)),
                  ],
                ),
              ),
      );
    }
  }

  final String text;
  final TextStyle style;
  final TextScaler scaler;
  final Locale? locale;
  final TextHeightBehavior? heights;
  final double width;
  final bool centered;
  late final TextPainter lit;
  final lines = <({Rect row, double from, double to, int start, int end})>[];

  /// 和 [lines] 一一对应，见构造里的说明。
  final rowText = <TextPainter>[];

  /// 第 [i] 行亮到哪（0~1，按行宽）。[byChars] 时 [v] 是唱到第几个字，否则是整句的进度。
  double rowProgress(int i, double v, bool byChars) {
    final l = lines[i];
    if (!byChars) return ((v - l.from) / (l.to - l.from)).clamp(0.0, 1.0);
    if (v >= l.end) return 1;
    if (v <= l.start) return 0;
    // 行首的位置算在这一行开头，其余的算在前一个字后面，折行处才不会跑到下一行去
    double x(int k) => lit
        .getOffsetForCaret(
          TextPosition(
            offset: k,
            affinity: k == l.start
                ? TextAffinity.downstream
                : TextAffinity.upstream,
          ),
          Rect.zero,
        )
        .dx;
    final k = v.floor();
    final at = x(k) + (x(min(k + 1, l.end)) - x(k)) * (v - k);
    return ((at - l.row.left) / max(l.row.width, 1)).clamp(0.0, 1.0);
  }

  void dispose() {
    lit.dispose();
    for (final p in rowText) {
      if (p != lit) p.dispose();
    }
  }
}

/// 按行画：亮完的行整行亮，没轮到的行整行暗，正在亮的行亮到进度位置并带一段渐变，后面是暗的。
/// 亮的地方底下不垫暗字：两份叠着画，笔画边缘半透明的像素会叠得更实，字看着发硬、有锯齿。
class _SweepPainter extends CustomPainter {
  _SweepPainter(this.text, this.progress, {required this.byChars});

  final _SweepText text;
  final double progress;
  final bool byChars;

  static final _dim = Paint()..color = const Color(0x88FFFFFF);

  @override
  void paint(Canvas canvas, Size size) {
    // 字形会伸出行框一点，四周多留些
    final bounds = (Offset.zero & size).inflate(12);
    for (final (i, l) in text.lines.indexed) {
      final row = text.rowText[i];
      final p = text.rowProgress(i, progress, byChars);
      if (p >= 1) {
        row.paint(canvas, Offset.zero);
        continue;
      }
      canvas.saveLayer(bounds, _dim);
      row.paint(canvas, Offset.zero);
      if (p <= 0) {
        canvas.restore();
        continue;
      }
      // 逐字时渐变只拖半个字宽，不然还没唱的下一两个字也跟着亮
      final feather = byChars
          ? min(0.15, (text.style.fontSize ?? 14) * 0.5 / max(l.row.width, 1))
          : 0.15;
      final shader = ui.Gradient.linear(
        Offset(l.row.left, 0),
        Offset(l.row.right, 0),
        const [
          Colors.black,
          Colors.black,
          Colors.transparent,
          Colors.transparent,
        ],
        [0, p, min(p + feather, 1), 1],
      );
      canvas.drawRect(
        bounds,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..shader = shader,
      );
      canvas.restore();
      canvas.saveLayer(bounds, Paint());
      row.paint(canvas, Offset.zero);
      canvas.drawRect(
        bounds,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = shader,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_SweepPainter old) =>
      old.progress != progress || old.text != text || old.byChars != byChars;
}

/// 唱到第几个字，可以是小数：唱完的字全算上，正在唱的按时间算一部分。
double _sungChars(List<LyricWord> words, double ms) {
  var chars = 0.0;
  for (final w in words) {
    if (ms < w.startMs) break;
    if (ms >= w.startMs + w.durationMs) {
      chars += w.text.length;
      continue;
    }
    chars += w.text.length * (ms - w.startMs) / w.durationMs;
    break;
  }
  return chars;
}

/// 间奏的三个点：不管是不是当前句都占一样高，换句时下面的歌词不会被顶开。
/// 当前句时随间奏进度一个一个亮起，快到下一句时收起。
class _InterludeDots extends StatefulWidget {
  const _InterludeDots({
    required this.active,
    required this.startMs,
    required this.nextMs,
    required this.size,
    required this.centered,
  });

  final bool active;
  final int startMs;
  final int? nextMs;
  final double size;
  final bool centered;

  @override
  State<_InterludeDots> createState() => _InterludeDotsState();
}

class _InterludeDotsState extends State<_InterludeDots>
    with SingleTickerProviderStateMixin {
  static const _fadeMs = 400;

  /// 轻微的一起呼吸，间奏很长时点也不是死的。
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _breath.repeat();
  }

  @override
  void didUpdateWidget(_InterludeDots old) {
    super.didUpdateWidget(old);
    if (widget.active == old.active) return;
    widget.active ? _breath.repeat() : _breath.stop();
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  Widget _dots(double ms) {
    final span = max(
      (widget.nextMs ?? widget.startMs + 5000) - widget.startMs,
      1,
    );
    final elapsed = ms - widget.startMs;
    final appear = Curves.easeOut.transform(
      min(elapsed / _fadeMs, (span - elapsed) / _fadeMs).clamp(0.0, 1.0),
    );
    // 收起之前三个点都亮满
    final lit = elapsed / max(span - _fadeMs, 1) * 3;
    final breath = 1 + 0.06 * sin(_breath.value * 2 * pi);
    return Row(
      mainAxisAlignment: widget.centered
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: EdgeInsets.only(left: i > 0 ? widget.size * 0.6 : 0),
            child: Transform.scale(
              scale: appear * breath * (0.85 + 0.15 * (lit - i).clamp(0, 1)),
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(
                    alpha: 0.3 + 0.7 * (lit - i).clamp(0, 1),
                  ),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.size * 2.4,
      child: widget.active
          ? ValueListenableBuilder(
              valueListenable: context.read<PlayerController>().position,
              builder: (_, pos, _) => TweenAnimationBuilder<double>(
                tween: Tween(end: pos.inMilliseconds.toDouble()),
                duration: const Duration(milliseconds: 250),
                builder: (_, ms, _) => AnimatedBuilder(
                  animation: _breath,
                  builder: (_, _) => _dots(ms),
                ),
              ),
            )
          : null,
    );
  }
}
