import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/data_ext.dart';
import '../l10n/l10n_ext.dart';

String formatDuration(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

String formatBytes(int bytes) {
  const mb = 1024 * 1024;
  if (bytes < mb) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  return '${(bytes / mb / 1024).toStringAsFixed(2)} GB';
}

/// 轻度模糊的图片铺满，当头部背景用，还看得出轮廓。
class BlurredCover extends StatelessWidget {
  const BlurredCover(
    this.url, {
    super.key,
    this.cacheWidth = 600,
    this.tileMode,
  });

  final String url;

  /// 跟同一张图的清晰版用同一个解码尺寸，免得解码两份。
  final int cacheWidth;

  /// 叠在清晰版上面时传 [TileMode.clamp]，边缘不会变透明，不会露出底下的清晰图。
  final TileMode? tileMode;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: ClipRect(
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(
          sigmaX: 10,
          sigmaY: 10,
          tileMode: tileMode,
        ),
        child: Cover(url, radius: 0, cacheWidth: cacheWidth),
      ),
    ),
  );
}

class Cover extends StatefulWidget {
  const Cover(
    this.url, {
    super.key,
    this.size,
    this.radius = 8,
    this.cacheWidth,
    this.placeholderUrl,
    this.keepPrevious = false,
  });

  final String url;
  final double? size;
  final double radius;
  final int? cacheWidth;
  final String? placeholderUrl;

  /// 新封面淡入前保留已经显示的封面，适用于播放条切歌。
  final bool keepPrevious;

  @override
  State<Cover> createState() => _CoverState();
}

class _CoverState extends State<Cover> with SingleTickerProviderStateMixin {
  String? _displayedUrl;
  String? _previousUrl;

  // 淡入用图片自己的透明度画，不开离屏图层：列表里十几张封面同时到时，每张一层很费
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );
  late final _opacity = CurvedAnimation(parent: _fade, curve: Curves.easeOut);

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(Cover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.keepPrevious && widget.url != oldWidget.url) {
      _previousUrl = widget.url.isEmpty ? null : _displayedUrl;
      if (widget.url.isEmpty) _displayedUrl = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final Cover(:url, :size, :radius, :cacheWidth, :keepPrevious) = widget;
    final imageUrl = httpsUrl(url);
    final previous = _previousUrl;
    final showPrevious =
        keepPrevious && previous != null && previous != imageUrl;
    final smallUrl = widget.placeholderUrl;
    final preview =
        smallUrl != null &&
            smallUrl.isNotEmpty &&
            httpsUrl(smallUrl) != imageUrl
        ? Cover(smallUrl, size: size, radius: 0)
        : null;
    final placeholder = Container(
      width: size,
      height: size,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Icon(Icons.music_note),
    );

    void releasePrevious() {
      if (mounted && widget.url == url && _previousUrl == previous) {
        setState(() => _previousUrl = null);
      }
    }

    Widget image(String source, {bool retained = false}) => Image(
      image: ResizeImage.resizeIfNeeded(cacheWidth, null, coverImage(source)),
      key: keepPrevious ? ValueKey(source) : null,
      width: size,
      height: size,
      fit: BoxFit.cover,
      opacity: retained ? null : _opacity,
      // 网络加载完才淡入；内存缓存里同步拿到的直接显示，滚回来不会再闪一次
      frameBuilder: (_, child, frame, sync) {
        if (retained) return child;
        if (keepPrevious && frame != null) _displayedUrl = source;
        if (sync && showPrevious) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => releasePrevious(),
          );
        }
        if (sync) {
          _fade.value = 1;
          return child;
        }
        if (frame == null) {
          _fade.value = 0;
        } else if (_fade.value == 0 && !_fade.isAnimating) {
          final fading = _fade.forward();
          if (showPrevious) fading.then((_) => releasePrevious());
        }
        if (showPrevious) return child;
        if (preview != null) {
          return Stack(fit: StackFit.passthrough, children: [preview, child]);
        }
        return ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: child,
        );
      },
      errorBuilder: (_, _, _) {
        if (!retained && keepPrevious) {
          _displayedUrl = null;
          if (showPrevious) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => releasePrevious(),
            );
          }
        }
        return preview ?? placeholder;
      },
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: url.isEmpty
          ? placeholder
          : keepPrevious
          ? Stack(
              fit: StackFit.passthrough,
              children: [
                // 用 URL key 保留旧 Image 的解码帧，缓存回收后也不用重新加载它。
                if (showPrevious) image(previous, retained: true),
                image(imageUrl),
              ],
            )
          : image(imageUrl),
    );
  }
}

/// 带加载 / 出错重试的 FutureBuilder。
class AsyncView<T> extends StatefulWidget {
  const AsyncView({
    super.key,
    required this.load,
    required this.builder,
    this.reloadKey,
  });

  final Future<T> Function() load;
  final Widget Function(BuildContext, T) builder;

  /// 变了就重新加载，加载完之前继续显示旧内容。
  final Object? reloadKey;

  @override
  State<AsyncView<T>> createState() => _AsyncViewState<T>();
}

class _AsyncViewState<T> extends State<AsyncView<T>> {
  late Future<T> _future = widget.load();

  /// 加载动画出现过（等了超过 [PageLoading.delay]）才让内容淡入，很快加载完的直接显示。
  final _since = Stopwatch()..start();

  @override
  void didUpdateWidget(AsyncView<T> old) {
    super.didUpdateWidget(old);
    // FutureBuilder 换了 future 会留着上一次的数据
    if (old.reloadKey != widget.reloadKey) _future = widget.load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          final l = AppLocalizations.of(context);
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l.loadFailed(errorText(l, snap.error!)),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: () => setState(() {
                    _future = widget.load();
                    _since.reset();
                  }),
                  child: Text(l.retry),
                ),
              ],
            ),
          );
        }
        if (!snap.hasData) return const PageLoading();
        return _FadeIn(
          enabled: _since.elapsed > PageLoading.delay,
          child: widget.builder(context, snap.data as T),
        );
      },
    );
  }
}

/// 页面加载中：五根抗色律动条 + “加载中”，和列表里正在播放的小律动条同一个样子。
/// 先等 [delay] 再淡入，加载很快时不闪一下；没出现之前不跑动画。
class PageLoading extends StatefulWidget {
  const PageLoading({super.key});

  static const delay = Duration(milliseconds: 300);

  @override
  State<PageLoading> createState() => _PageLoadingState();
}

class _PageLoadingState extends State<PageLoading>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final Timer _timer;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(PageLoading.delay, () {
      _c.repeat();
      setState(() => _shown = true);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: AnimatedOpacity(
        opacity: _shown ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 30,
              child: AnimatedBuilder(
                animation: _c,
                builder: (_, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < 5; i++) ...[
                      if (i > 0) const SizedBox(width: 5),
                      Container(
                        width: 5,
                        // 五根依次错开五分之一个周期，像一道波
                        height:
                            6 +
                            24 *
                                (0.5 -
                                    0.5 *
                                        math.cos(
                                          (_c.value - i / 5) * 2 * math.pi,
                                        )),
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              AppLocalizations.of(context).loading,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// 加载完的内容淡入一次。[enabled] 只在第一次建出来时看，之后重建不会再淡入。
class _FadeIn extends StatefulWidget {
  const _FadeIn({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<_FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<_FadeIn> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: widget.enabled ? 0 : 1,
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _c, child: widget.child);
}

/// 竖排的一列行：新增的行展开淡入，少了的行淡出收起，其他行原地更新。第一次显示不做动画。
/// 默认是整列一起构建的 Column，只适合行数不多、外面已经有滚动列表的地方；
/// 行多时用 [AnimatedRows.sliver]，只构建看得见的行。key 重复的行只留第一行。
class AnimatedRows<T> extends StatefulWidget {
  const AnimatedRows({
    super.key,
    required this.items,
    required this.keyOf,
    required this.itemBuilder,
  }) : sliver = false;

  const AnimatedRows.sliver({
    super.key,
    required this.items,
    required this.keyOf,
    required this.itemBuilder,
  }) : sliver = true;

  static const duration = Duration(milliseconds: 280);
  static const curve = Curves.easeInOutCubic;

  final bool sliver;
  final List<T> items;
  final Object Function(T item) keyOf;
  final Widget Function(BuildContext context, T item) itemBuilder;

  @override
  State<AnimatedRows<T>> createState() => _AnimatedRowsState<T>();
}

class _AnimatedRow<T> {
  _AnimatedRow(this.key, this.item);

  final Object key;
  T item;

  /// 正在移出时冻结的旧行。
  Widget? leaving;
  AnimationController? controller;
  CurvedAnimation? animation;

  void stop() {
    animation?.dispose();
    controller?.dispose();
    animation = null;
    controller = null;
  }
}

class _AnimatedRowsState<T> extends State<AnimatedRows<T>>
    with TickerProviderStateMixin {
  late var _rows = () {
    final seen = <Object>{};
    return [
      for (final t in widget.items)
        if (seen.add(widget.keyOf(t))) _AnimatedRow(widget.keyOf(t), t),
    ];
  }();

  @override
  void didUpdateWidget(AnimatedRows<T> old) {
    super.didUpdateWidget(old);
    final items = widget.items;
    final keys = [for (final t in items) widget.keyOf(t)];
    final keySet = keys.toSet();
    final byKey = {for (final r in _rows) r.key: r};
    final next = <_AnimatedRow<T>>[];
    final placed = <Object>{};
    var j = 0;
    void place(int i) {
      final r = byKey[keys[i]];
      if (r == null) {
        final added = _AnimatedRow(keys[i], items[i]);
        _show(added);
        next.add(added);
      } else {
        r.item = items[i];
        // 移出途中又加回来了，从当前位置展开回去
        if (r.leaving != null) {
          r.leaving = null;
          _show(r);
        }
        next.add(r);
      }
      placed.add(keys[i]);
    }

    // 按新列表的顺序排，正在移出的行留在原来的位置
    for (final r in _rows) {
      if (!keySet.contains(r.key)) {
        if (r.leaving == null) _leave(r, old);
        next.add(r);
        continue;
      }
      if (placed.contains(r.key)) continue;
      while (keys[j] != r.key) {
        if (!placed.contains(keys[j])) place(j);
        j++;
      }
      place(j++);
    }
    for (; j < keys.length; j++) {
      if (!placed.contains(keys[j])) place(j);
    }
    _rows = next;
  }

  AnimationController _controller(_AnimatedRow<T> r, double from) {
    final c =
        r.controller ??
        AnimationController(
          vsync: this,
          duration: AnimatedRows.duration,
          value: from,
        );
    r.controller = c;
    r.animation ??= CurvedAnimation(parent: c, curve: AnimatedRows.curve);
    return c;
  }

  void _show(_AnimatedRow<T> r) {
    final c = _controller(r, 0);
    c.forward().whenComplete(() {
      if (mounted && r.controller == c) setState(r.stop);
    });
  }

  void _leave(_AnimatedRow<T> r, AnimatedRows<T> old) {
    r.leaving = old.itemBuilder(context, r.item);
    _controller(r, 1).reverse().whenComplete(() {
      if (!mounted || !_rows.contains(r)) return;
      setState(() => _rows.remove(r));
      r.stop();
    });
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.stop();
    }
    super.dispose();
  }

  // 动画前后包的层不变，行不会因为结构变了被重建
  Widget _row(BuildContext context, _AnimatedRow<T> r) => KeyedSubtree(
    key: ValueKey(r.key),
    child: IgnorePointer(
      ignoring: r.leaving != null,
      child: SizeTransition(
        sizeFactor: r.animation ?? kAlwaysCompleteAnimation,
        alignment: Alignment.topCenter,
        child: FadeTransition(
          opacity: r.animation ?? kAlwaysCompleteAnimation,
          child: r.leaving ?? widget.itemBuilder(context, r.item),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!widget.sliver) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final r in _rows) _row(context, r)],
      );
    }
    final rows = _rows;
    final index = {for (final (i, r) in rows.indexed) r.key: i};
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, i) => _row(context, rows[i]),
        childCount: rows.length,
        // 增删、换顺序后按 key 找回原来的行
        findChildIndexCallback: (key) => index[(key as ValueKey<Object>).value],
      ),
    );
  }
}

/// 页面里的区块标题，右侧可选一个“全部”。
class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.text, {
    super.key,
    this.onMore,
    this.onRefresh,
    this.padding = const EdgeInsets.fromLTRB(16, 24, 8, 8),
  });

  final String text;
  final VoidCallback? onMore;

  /// 有值时在最右边放一个刷新图标，刷新期间转圈。
  final Future<void> Function()? onRefresh;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
          ),
          if (onMore != null)
            TextButton(
              onPressed: onMore,
              style: TextButton.styleFrom(
                foregroundColor: scheme.onSurfaceVariant,
              ),
              child: Text(AppLocalizations.of(context).seeAll),
            ),
          if (onRefresh != null) RefreshIconButton(onRefresh!),
        ],
      ),
    );
  }
}

/// 刷新图标按钮：按下后转圈，[onRefresh] 结束前再按不起作用。
class RefreshIconButton extends StatefulWidget {
  const RefreshIconButton(this.onRefresh, {super.key, this.shortcut});

  final Future<void> Function() onRefresh;

  /// 页面显示着、处在最上层时，按这个键等于点一下按钮，不看焦点在哪。
  final SingleActivator? shortcut;

  @override
  State<RefreshIconButton> createState() => _RefreshIconButtonState();
}

class _RefreshIconButtonState extends State<RefreshIconButton>
    with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );
  var _busy = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _spin.dispose();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    final shortcut = widget.shortcut;
    if (shortcut == null ||
        event is! KeyDownEvent ||
        !shortcut.accepts(event, HardwareKeyboard.instance) ||
        // 切到别的标签页或被二级页盖住时不响应
        !TickerMode.valuesOf(context).enabled ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return false;
    }
    unawaited(_press());
    return true;
  }

  Future<void> _press() async {
    if (_busy) return;
    _busy = true;
    _spin.repeat();
    try {
      await widget.onRefresh();
    } finally {
      _busy = false;
      // 转完这一圈再停，不在半路卡住
      if (mounted) _spin.forward(from: _spin.value);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: AppLocalizations.of(context).refresh,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
    onPressed: _press,
    icon: RotationTransition(turns: _spin, child: const Icon(Icons.refresh)),
  );
}

/// 列表末尾的留白：玻璃导航栏和播放条浮在内容上，盖住的高度在 MediaQuery 的底部 padding 里。
class BottomSpacer extends StatelessWidget {
  const BottomSpacer({super.key});

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: MediaQuery.paddingOf(context).bottom + 16);
}

/// 切换用的小胶囊：选中是白底黑字，没选中是描边。
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.large = false,
    this.small = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// 页面顶上那种大一号的。
  final bool large;

  /// 分类栏下面的二级筛选：小一号、没有描边，选中是深灰底。
  final bool small;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Color fill;
    final Color text;
    if (small) {
      fill = selected ? scheme.surfaceContainerHighest : Colors.transparent;
      text = selected ? scheme.onSurface : scheme.onSurfaceVariant;
    } else {
      fill = selected ? scheme.secondaryContainer : Colors.transparent;
      text = selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    }
    return Material(
      color: fill,
      shape: StadiumBorder(
        side: selected || small
            ? BorderSide.none
            : BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: large
              ? const EdgeInsets.symmetric(horizontal: 18, vertical: 8)
              : small
              ? const EdgeInsets.symmetric(horizontal: 11, vertical: 5)
              : const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              fontSize: large
                  ? 15
                  : small
                  ? 12
                  : 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: text,
            ),
          ),
        ),
      ),
    );
  }
}

/// 页面里的一排一级分类：纯文字，选中的变白，下面的柠檬绿短线滑到选中项下面。
class UnderlineTabs extends StatefulWidget {
  const UnderlineTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.spacing = 12,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;
  final EdgeInsetsGeometry padding;
  final double spacing;

  @override
  State<UnderlineTabs> createState() => _UnderlineTabsState();
}

class _UnderlineTabsState extends State<UnderlineTabs> {
  static const _hPad = 4.0;
  static const _indicatorWidth = 16.0;
  static const _indicatorHeight = 3.0;
  static const _duration = Duration(milliseconds: 280);

  final _scroll = ScrollController();
  List<double> _widths = const [];

  @override
  void didUpdateWidget(UnderlineTabs old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  double _left(int i) {
    var x = 0.0;
    for (var j = 0; j < i; j++) {
      x += _widths[j] + widget.spacing;
    }
    return x;
  }

  void _reveal() {
    if (!mounted || !_scroll.hasClients) return;
    final i = widget.selected;
    if (i < 0 || i >= _widths.length) return;
    final p = _scroll.position;
    if (p.maxScrollExtent <= 0) return;
    final target = _left(i) + _widths[i] / 2 - p.viewportDimension / 2;
    _scroll.animateTo(
      target.clamp(p.minScrollExtent, p.maxScrollExtent),
      duration: _duration,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    final base = DefaultTextStyle.of(context).style
        .copyWith(fontSize: 15, fontWeight: FontWeight.w700);
    double widthOf(String label) {
      final p = TextPainter(
        text: TextSpan(text: label, style: base),
        textDirection: dir,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = p.width.ceilToDouble() + _hPad * 2;
      p.dispose();
      return w;
    }

    _widths = [for (final label in widget.labels) widthOf(label)];
    final i = widget.selected.clamp(0, widget.labels.length - 1);
    final indicatorLeft = _left(i) + (_widths[i] - _indicatorWidth) / 2;
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: widget.padding,
      child: Stack(
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var j = 0; j < widget.labels.length; j++) ...[
                if (j > 0) SizedBox(width: widget.spacing),
                SizedBox(
                  width: _widths[j],
                  child: InkWell(
                    onTap: () => widget.onSelect(j),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(_hPad, 6, _hPad, 9),
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: base.copyWith(
                            fontWeight: j == i
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: j == i
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                          ),
                          child: Text(widget.labels[j], maxLines: 1),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          AnimatedPositioned(
            duration: _duration,
            curve: Curves.easeOutCubic,
            left: indicatorLeft,
            bottom: 0,
            width: _indicatorWidth,
            height: _indicatorHeight,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 方形封面 + 标题的歌单卡片，播放量放在左上角的小胶囊里。
class PlaylistCard extends StatelessWidget {
  const PlaylistCard({
    super.key,
    required this.title,
    required this.coverUrl,
    this.badge,
    required this.onTap,
  });

  final String title;
  final String coverUrl;
  final String? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Cover(coverUrl, radius: 14),
                if (badge != null)
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black45,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        badge!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

/// 音质 / 会员标签。VIP 用抗色实底，音质用灰色描边。
class QualityBadge extends StatelessWidget {
  const QualityBadge(this.text, {super.key, this.filled = false});

  final String text;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(right: 5),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: filled ? scheme.primary : null,
        border: filled
            ? null
            : Border.all(color: scheme.onSurfaceVariant.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w800,
          height: 1.4,
          color: filled ? scheme.onPrimary : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 正在播放的三根跳动音柱。暂停时停在中间高度。
class PlayingBars extends StatefulWidget {
  const PlayingBars({super.key, required this.animate, this.color});

  final bool animate;
  final Color? color;

  @override
  State<PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<PlayingBars>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void didUpdateWidget(PlayingBars old) {
    super.didUpdateWidget(old);
    if (widget.animate && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.animate && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: 16,
      height: 15,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 3,
                // 三根错开三分之一个周期
                height:
                    4 +
                    11 *
                        (0.5 +
                            0.5 * math.sin((_c.value + i / 3) * 2 * math.pi)),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 手机上才有的交互：左右滑切歌、滚动时收成圆球。
/// 跟着 defaultTargetPlatform 走，测试里可以在桌面上模拟手机。
bool get touchPlatform => const {
  TargetPlatform.android,
  TargetPlatform.iOS,
}.contains(defaultTargetPlatform);

/// 列表滑到底、加载下一页时底下三个点轮流跳起来。
class BouncingDots extends StatefulWidget {
  const BouncingDots({super.key});

  @override
  State<BouncingDots> createState() => _BouncingDotsState();
}

class _BouncingDotsState extends State<BouncingDots>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return SizedBox(
      height: 36,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var j = 0; j < 3; j++) ...[
              if (j > 0) const SizedBox(width: 6),
              _dot(color, (_controller.value - j / 6) % 1),
            ],
          ],
        ),
      ),
    );
  }

  /// 一个周期的前 40% 跳起、40%~80% 落下，剩下时间停在原处。
  Widget _dot(Color color, double t) {
    final up = t < 0.4 ? t / 0.4 : (t < 0.8 ? (0.8 - t) / 0.4 : 0.0);
    final f = Curves.easeInOut.transform(up);
    return Transform.translate(
      offset: Offset(0, -8 * f),
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.4 + 0.6 * f),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// 入场：从下面 28 像素处淡入上浮。[delay] 为 null 时直接显示。
/// 只在第一次挂上时决定播不播，之后父级重建不会打断。
class Entrance extends StatefulWidget {
  const Entrance({super.key, required this.delay, required this.child});

  final Duration? delay;
  final Widget child;

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );
  late final _t = CurvedAnimation(
    parent: _controller,
    curve: const Cubic(0.2, 0.8, 0.2, 1),
  );
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final delay = widget.delay;
    if (delay == null) {
      _controller.value = 1;
    } else if (delay == Duration.zero) {
      _controller.forward();
    } else {
      _timer = Timer(delay, _controller.forward);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _t.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _t,
    child: AnimatedBuilder(
      animation: _t,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, 28 * (1 - _t.value)),
        child: child,
      ),
      child: widget.child,
    ),
  );
}

/// 给列表里的 [Entrance] 排入场时间：同一帧出现的几项依次错开，已经入场过的不再播。
class EntranceStagger {
  /// [revealed] 之前的项不播入场动画，比如跟着页面一起出来的第一页。
  EntranceStagger({this._revealed = 0, this.step = 70, this.limit});

  /// 一行一条的列表一屏条数多，错开得短一些，也只错开前几条，免得最后一条等太久。
  EntranceStagger.list({int revealed = 0})
    : this(revealed: revealed, step: 30, limit: 8);

  /// 相邻两项错开的毫秒数。
  final int step;

  /// 同一帧里最多错开几项，之后的跟着最后一项一起入场；null 不限。
  final int? limit;

  /// 序号小于它的项已经播过入场动画，划走再划回来不再播。
  int _revealed;

  /// 这一帧里开始入场的项数。
  int _staggered = 0;

  /// 列表整个换掉后调用，新内容重新入场。
  void reset() => _revealed = 0;

  /// 第 [i] 项第一次出现时等多久再入场；已经出现过的返回 null。
  Duration? delay(int i) {
    if (i < _revealed) return null;
    _revealed = i + 1;
    if (_staggered == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _staggered = 0);
    }
    final n = _staggered++;
    final limit = this.limit;
    return Duration(
      milliseconds: step * (limit == null ? n : math.min(n, limit - 1)),
    );
  }
}

/// 文字超宽时来回滚动，两端渐隐。
class Marquee extends StatefulWidget {
  const Marquee(this.text, {super.key});

  final String text;

  @override
  State<Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<Marquee> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);
  static const _gap = 48.0;

  @override
  void didUpdateWidget(Marquee oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _c.reset();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    return LayoutBuilder(
      builder: (context, c) {
        final tp = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final w = tp.width, h = tp.height;
        tp.dispose();
        if (w <= c.maxWidth) {
          if (_c.isAnimating) _c.stop();
          return Text(widget.text, maxLines: 1, softWrap: false);
        }
        // 前 3 秒停住，然后匀速滚过一整段
        final travel = w + _gap;
        final scroll = Duration(milliseconds: (travel / 40 * 1000).round());
        final total = scroll + const Duration(seconds: 3);
        if (_c.duration != total || !_c.isAnimating) {
          _c.duration = total;
          _c.repeat();
        }
        final hold = 3000 / total.inMilliseconds;
        // 每帧都在动，隔开免得连带重画外面的卡片
        return RepaintBoundary(
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (r) => const LinearGradient(
              colors: [Colors.black, Colors.black, Colors.transparent],
              stops: [0, 0.88, 1],
            ).createShader(r),
            child: ClipRect(
              child: SizedBox(
                height: h,
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (_, child) {
                    final t = _c.value < hold
                        ? 0.0
                        : (_c.value - hold) / (1 - hold);
                    return Transform.translate(
                      offset: Offset(-t * travel, 0),
                      child: child,
                    );
                  },
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    maxWidth: double.infinity,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(widget.text, maxLines: 1),
                        const SizedBox(width: _gap),
                        // 循环用的第二份，读屏只读一遍
                        ExcludeSemantics(child: Text(widget.text, maxLines: 1)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
