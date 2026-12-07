import 'package:flutter/foundation.dart';

import 'widgets.dart';

/// 返回这一页的条目和“后面还有没有”；`page` 是已经取过几次，`offset` 是已有条数。
typedef PageFetch<T> = Future<(List<T>, bool)> Function(int page, int offset);

/// 一个分类的翻页数据，放在页面 State 里，切走再切回来不用重新加载。
class Pager<T> extends ChangeNotifier {
  Pager(
    this._fetch, {
    List<T> initial = const [],
    this.hasMore = true,
    EntranceStagger? stagger,
  }) : items = [...initial],
       _page = initial.isEmpty ? 0 : 1,
       stagger = stagger ?? EntranceStagger.list(revealed: initial.length);

  final PageFetch<T> _fetch;
  final List<T> items;

  /// 放这里而不是列表里，切走再切回来不会重播入场动画。
  final EntranceStagger stagger;
  int _page;

  /// 只由 [more] 和 [reload] 更新。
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

  /// 从第一页重新取，整个换掉并重新入场。取的时候不显示加载状态；失败时保留原来的内容，异常抛给调用方。
  Future<void> reload() async {
    if (_disposed || _loading) return;
    _loading = true;
    try {
      final (first, more) = await _fetch(0, 0);
      if (_disposed) return;
      items
        ..clear()
        ..addAll(first);
      _page = 1;
      hasMore = more && first.isNotEmpty;
      _error = null;
      stagger.reset();
    } finally {
      _loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
