import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import '../l10n/l10n_ext.dart';
import 'widgets.dart';

/// 返回这一页的条目和“后面还有没有”；`page` 是已经取过几次，`offset` 是已有条数。
typedef PageFetch<T> = Future<(List<T>, bool)> Function(int page, int offset);

/// 一个分类的翻页数据，放在页面 State 里，切走再切回来不用重新加载。
class Pager<T> extends ChangeNotifier {
  Pager(this._fetch, {List<T> initial = const [], this.hasMore = true})
    : items = [...initial],
      _page = initial.isEmpty ? 0 : 1,
      stagger = EntranceStagger.list(revealed: initial.length);

  final PageFetch<T> _fetch;
  final List<T> items;

  /// 放这里而不是列表里，切走再切回来不会重播入场动画。
  final EntranceStagger stagger;
  int _page;

  /// 只由 [more] 更新。
  bool hasMore;
  bool _loading = false;
  bool _disposed = false;
  Object? _error;

  bool get loading => _loading;
  Object? get error => _error;

  Future<void> more() async {
    if (_disposed || _loading || !hasMore || _error != null) return;
    _loading = true;
    notifyListeners();
    try {
      final (next, more) = await _fetch(_page, items.length);
      if (_disposed) return;
      items.addAll(next);
      _page++;
      hasMore = more && next.isNotEmpty;
    } catch (e) {
      if (_disposed) return;
      _error = e;
    }
    _loading = false;
    notifyListeners();
  }

  void retry() {
    _error = null;
    more();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// [Pager] 的列表；滚到末尾那一格被建出来时自动取下一页。
class PagedSliver<T> extends StatelessWidget {
  const PagedSliver({
    super.key,
    required this.pager,
    required this.itemBuilder,
    this.emptyText,
    this.emptyTopPadding = 32,
  });

  final Pager<T> pager;
  final Widget Function(BuildContext, List<T>, int) itemBuilder;
  final String? emptyText;
  final double emptyTopPadding;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: pager,
      builder: (context, _) => SliverMainAxisGroup(
        slivers: [
          SliverList.builder(
            itemCount: pager.items.length,
            itemBuilder: (context, i) => Entrance(
              key: ObjectKey(pager.items[i]),
              delay: pager.stagger.delay(i),
              child: itemBuilder(context, pager.items, i),
            ),
          ),
          // 放在列表外面，新的一页插进来时它还是同一个，才能淡出
          SliverToBoxAdapter(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                children: [...previous, ?current],
              ),
              child: _footer(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _footer(BuildContext context) {
    final l = AppLocalizations.of(context);
    final error = pager.error;
    if (error != null) {
      return ListTile(
        key: const ValueKey('error'),
        title: Text(
          l.loadFailed(errorText(l, error)),
          textAlign: TextAlign.center,
        ),
        onTap: pager.retry,
      );
    }
    if (pager.hasMore && !pager.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) => pager.more());
    }
    if (pager.hasMore && pager.items.isEmpty) {
      return Padding(
        key: const ValueKey('first'),
        padding: EdgeInsets.fromLTRB(32, emptyTopPadding, 32, 32),
        child: const PageLoading(),
      );
    }
    if (pager.hasMore) {
      return const Padding(
        key: ValueKey('more'),
        padding: EdgeInsets.all(16),
        child: Center(child: BouncingDots()),
      );
    }
    if (pager.items.isEmpty) {
      return Padding(
        key: const ValueKey('empty'),
        padding: EdgeInsets.fromLTRB(32, emptyTopPadding, 32, 32),
        child: Center(child: Text(emptyText ?? l.noItems)),
      );
    }
    return const BottomSpacer(key: ValueKey('end'));
  }
}

/// 固定高度、滚到顶就钉住的一条（分类胶囊、顶栏）。
class PinnedBox extends SliverPersistentHeaderDelegate {
  PinnedBox({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => ColoredBox(
    color: Theme.of(context).colorScheme.surface,
    child: SizedBox.expand(child: child),
  );

  @override
  bool shouldRebuild(PinnedBox old) => true;
}

/// 一排横向滑动的切换胶囊。
class PillRow extends StatelessWidget {
  const PillRow({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: 20),
    this.spacing = 6,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final double spacing;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: padding,
    child: Row(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(width: spacing),
          children[i],
        ],
      ],
    ),
  );
}

/// 切换分类时，如果分类栏已经钉在顶上，就让它继续钉着、新内容从头开始显示；
/// [marker] 是紧挨在分类栏前面的空 sliver，[pinnedAbove] 是钉在它上面的高度。
void keepPinned(ScrollController scroll, GlobalKey marker, double pinnedAbove) {
  final sliver = marker.currentContext?.findRenderObject() as RenderSliver?;
  if (sliver == null || !scroll.hasClients) return;
  final pinAt = sliver.constraints.precedingScrollExtent - pinnedAbove;
  if (scroll.offset > pinAt) scroll.jumpTo(pinAt);
}

/// 放在最后：内容不够一屏时补空白，让分类栏仍能滚到顶上钉住，
/// 不然切到还在加载的分类会被弹回页面顶部。参数同 [keepPinned]。
class PinFiller extends LeafRenderObjectWidget {
  const PinFiller({super.key, required this.marker, required this.pinnedAbove});

  final GlobalKey marker;
  final double pinnedAbove;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderPinFiller(marker, pinnedAbove);

  @override
  void updateRenderObject(BuildContext context, RenderPinFiller renderObject) {
    renderObject
      ..marker = marker
      ..pinnedAbove = pinnedAbove
      ..markNeedsLayout();
  }
}

class RenderPinFiller extends RenderSliver {
  RenderPinFiller(this.marker, this.pinnedAbove);

  GlobalKey marker;
  double pinnedAbove;

  @override
  void performLayout() {
    // 标记在前面，这一轮已经排好了
    final start = (marker.currentContext?.findRenderObject() as RenderSliver?)
        ?.constraints
        .precedingScrollExtent;
    final content =
        constraints.precedingScrollExtent -
        (start ?? constraints.precedingScrollExtent);
    final extent = math.max(
      0.0,
      constraints.viewportMainAxisExtent - pinnedAbove - content,
    );
    geometry = SliverGeometry(
      scrollExtent: extent,
      paintExtent: calculatePaintOffset(constraints, from: 0, to: extent),
      maxPaintExtent: extent,
    );
  }
}

/// 把竖向列表里的一段整体横向挪 [dx]，点击跟着挪。
class SliverShift extends SingleChildRenderObjectWidget {
  const SliverShift({super.key, required this.dx, required Widget sliver})
    : super(child: sliver);

  final double dx;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderSliverShift(dx);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSliverShift renderObject,
  ) => renderObject.dx = dx;
}

class RenderSliverShift extends RenderProxySliver {
  RenderSliverShift(this._dx);

  double _dx;
  set dx(double value) {
    if (value == _dx) return;
    _dx = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      super.paint(context, offset.translate(_dx, 0));

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) => super.hitTestChildren(
    result,
    mainAxisPosition: mainAxisPosition,
    crossAxisPosition: crossAxisPosition - _dx,
  );

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    super.applyPaintTransform(child, transform);
    transform.translateByDouble(_dx, 0, 0, 1);
  }
}
