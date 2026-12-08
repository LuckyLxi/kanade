import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../data/data_ext.dart';
import '../l10n/l10n_ext.dart';
import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';
import 'pager.dart';
import 'sheet.dart';
import 'smooth_scroll.dart';
import 'theme.dart';
import 'widgets.dart';

/// 取一页评论；`cursor` 第一页是空字符串，之后是上一页返回的游标。
typedef CommentLoader = Future<CommentFeed> Function(String cursor);

/// 评论页：推荐 / 最热 / 最新三个分类，左右滑动或点顶上的滑块切换，各自滚到底继续加载。
class CommentsPage extends StatefulWidget {
  const CommentsPage({
    super.key,
    required this.title,
    required this.load,
    this.subtitle = '',
    this.coverUrl,
  });

  final String title;

  /// 标题下面的小字（歌手），后面会接上评论总数。
  final String subtitle;
  final String? coverUrl;
  final Future<CommentFeed> Function(CommentSort sort, String cursor) load;

  static Route<void> song(Song s) => MaterialPageRoute(
    builder: (_) => CommentsPage(
      title: s.name,
      subtitle: singerNames(s),
      coverUrl: s.coverUrl,
      load: (sort, cursor) => api.getCommentFeed(
        target: CommentTarget.song,
        id: s.id,
        sort: sort,
        cursor: cursor,
      ),
    ),
  );

  static Route<void> album(AlbumDetail a) => MaterialPageRoute(
    builder: (_) => CommentsPage(
      title: a.name,
      subtitle: a.singers.map((e) => e.name).join(' / '),
      coverUrl: a.coverUrl,
      load: (sort, cursor) => api.getCommentFeed(
        target: CommentTarget.album,
        id: a.id,
        sort: sort,
        cursor: cursor,
      ),
    ),
  );

  static Route<void> playlist(
    int id,
    String title,
    String creator,
    String coverUrl,
  ) => MaterialPageRoute(
    builder: (_) => CommentsPage(
      title: title,
      subtitle: creator,
      coverUrl: coverUrl,
      load: (sort, cursor) => api.getCommentFeed(
        target: CommentTarget.playlist,
        id: id,
        sort: sort,
        cursor: cursor,
      ),
    ),
  );

  @override
  State<CommentsPage> createState() => _CommentsPageState();
}

class _CommentsPageState extends State<CommentsPage> {
  // 未登录时推荐只有第一页，所以默认看最热
  late final _pages = PageController(
    initialPage:
        (context.read<AuthController>().loggedIn
                ? CommentSort.recommend
                : CommentSort.hot)
            .index,
  );
  int _total = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final subtitle = [
      if (widget.subtitle.isNotEmpty) widget.subtitle,
      _total > 0 ? l.commentCount(formatCount(l, _total)) : l.comments,
    ].join(' · ');
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            if (widget.coverUrl != null) ...[
              Cover(widget.coverUrl!, size: 40, radius: 10, cacheWidth: 120),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
          ],
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: _SortSlider(
              controller: _pages,
              labels: [l.commentsRecommended, l.hottest, l.newest],
            ),
          ),
          Expanded(
            // 滑到哪一页才建哪一页的列表；建过的留着，切回去内容和滚动位置都在
            child: PageView.builder(
              controller: _pages,
              itemCount: CommentSort.values.length,
              itemBuilder: (_, i) => _CommentList(
                load: (cursor) => widget.load(CommentSort.values[i], cursor),
                onTotal: (total) {
                  if (total != _total) setState(() => _total = total);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 分类滑块：深灰轨道上一块白色滑块，跟着页面的滑动进度走，点一项就滑到那一页。
class _SortSlider extends StatelessWidget {
  const _SortSlider({required this.controller, required this.labels});

  final PageController controller;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final last = labels.length - 1;
    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(
        color: scheme.surfaceContainerHigh,
        shape: const StadiumBorder(),
      ),
      // 每一格一样宽，按最长的那个标签定
      child: IntrinsicWidth(
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            final page =
                controller.hasClients &&
                    controller.position.hasContentDimensions
                ? controller.page!
                : controller.initialPage.toDouble();
            return Stack(
              children: [
                Positioned.fill(
                  child: Align(
                    alignment: Alignment(page / last * 2 - 1, 0),
                    child: FractionallySizedBox(
                      widthFactor: 1 / labels.length,
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: scheme.secondaryContainer,
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, label) in labels.indexed)
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => controller.animateToPage(
                            i,
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOutCubic,
                          ),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 22,
                              ),
                              child: Text(
                                label,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: Color.lerp(
                                    scheme.onSurfaceVariant,
                                    scheme.onSecondaryContainer,
                                    (1 - (page - i).abs()).clamp(0, 1),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CommentList extends StatefulWidget {
  const _CommentList({
    required this.load,
    this.onTotal,
    this.controller,
    this.reply = false,
  });

  final CommentLoader load;
  final ValueChanged<int>? onTotal;
  final ScrollController? controller;

  /// 回复面板里的列表：头像小一号、缩进，评论之间不画分隔线。
  final bool reply;

  @override
  State<_CommentList> createState() => _CommentListState();
}

class _CommentListState extends State<_CommentList>
    with AutomaticKeepAliveClientMixin {
  String _cursor = '';

  late final Pager<Comment> _pager = Pager((_, _) async {
    final p = await widget.load(_cursor);
    // 防止翻页游标不准时出现重复
    final seen = {for (final c in _pager.items) c.id};
    final fresh = [
      for (final c in p.comments)
        if (seen.add(c.id)) c,
    ];
    _cursor = p.cursor;
    if (mounted) widget.onTotal?.call(p.total);
    return (fresh, p.hasMore);
  });

  /// 回复面板会传进它自己的 controller（拖动面板用），否则用自己的。
  final _scroll = SmoothScrollController();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _pager.more();
  }

  @override
  void dispose() {
    _pager.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(listenable: _pager, builder: _build);
  }

  Widget _build(BuildContext context, Widget? _) {
    final l = AppLocalizations.of(context);
    final items = _pager.items;
    final error = _pager.error;
    Widget footer;
    if (error != null) {
      footer = Center(
        key: const ValueKey('error'),
        child: TextButton(
          onPressed: _pager.retry,
          child: Text(
            l.loadFailed(errorText(l, error)),
            textAlign: TextAlign.center,
          ),
        ),
      );
    } else if (_pager.loading && items.isEmpty) {
      footer = const Padding(
        key: ValueKey('first'),
        padding: EdgeInsets.all(32),
        child: PageLoading(),
      );
    } else if (_pager.loading) {
      footer = const Padding(
        key: ValueKey('more'),
        padding: EdgeInsets.all(16),
        child: Center(child: BouncingDots()),
      );
    } else if (items.isEmpty) {
      footer = const _EmptyComments(key: ValueKey('empty'));
    } else {
      footer = const SizedBox(key: ValueKey('end'), height: 24);
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 400) _pager.more();
        return false;
      },
      child: CustomScrollView(
        controller: widget.controller ?? _scroll,
        slivers: [
          SliverList.builder(
            itemCount: items.length,
            itemBuilder: (_, i) {
              final tile = CommentTile(items[i], reply: widget.reply);
              return Entrance(
                key: ObjectKey(items[i]),
                delay: _pager.stagger.delay(i),
                child: widget.reply || i == 0
                    ? tile
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [const Divider(height: 1, indent: 64), tile],
                      ),
              );
            },
          ),
          // 放在列表外面，新的一页插进来时它还是同一个，才能淡出
          SliverToBoxAdapter(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              // 默认居中叠放，旧的高一些时新内容会先偏下，旧的移走后再跳上去
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                children: [...previous, ?current],
              ),
              child: footer,
            ),
          ),
        ],
      ),
    );
  }
}

/// 没有评论时的缺省图：两个对话气泡依次弹出，大气泡里的三个点挨个冒出来，播一次停住。
class _EmptyComments extends StatefulWidget {
  const _EmptyComments({super.key});

  @override
  State<_EmptyComments> createState() => _EmptyCommentsState();
}

class _EmptyCommentsState extends State<_EmptyComments>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              size: const Size(180, 120),
              painter: _EmptyCommentsPainter(
                _controller,
                bubble: scheme.surfaceContainerHighest,
                ink: scheme.onSurface,
                muted: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(l.noComments, style: TextStyle(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _EmptyCommentsPainter extends CustomPainter {
  _EmptyCommentsPainter(
    this.progress, {
    required this.bubble,
    required this.ink,
    required this.muted,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color bubble;
  final Color ink;
  final Color muted;

  /// `t` 在 [begin, end] 区间里走一遍回弹曲线，区间外夹到 0 或 1。
  static double _pop(double t, double begin, double end) => Curves.easeOutBack
      .transform(((t - begin) / (end - begin)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final big = Rect.fromCenter(
      center: Offset(size.width / 2 - 14, size.height / 2 + 10),
      width: 100,
      height: 64,
    );
    // 尾巴尖是弹出的支点，气泡像从那儿长出来
    final bigTip = Offset(big.left + 14, big.bottom + 12);
    _scaled(canvas, bigTip, _pop(t, 0, 0.4), () {
      final path = _bubble(big, bigTip, big.left + 20, big.left + 40);
      canvas.drawPath(path, Paint()..color = bubble);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = ink.withValues(alpha: 0.06),
      );
      for (var i = 0; i < 3; i++) {
        final s = _pop(t, 0.45 + i * 0.12, 0.7 + i * 0.12);
        if (s <= 0) continue;
        canvas.drawCircle(
          big.center + Offset((i - 1) * 22.0, 0),
          6 * s,
          Paint()..color = muted.withValues(alpha: 0.6),
        );
      }
    });

    final small = Rect.fromCenter(
      center: Offset(big.right + 6, big.top - 8),
      width: 48,
      height: 34,
    );
    final smallTip = Offset(small.right - 8, small.bottom + 9);
    _scaled(canvas, smallTip, _pop(t, 0.25, 0.6), () {
      canvas.drawPath(
        _bubble(small, smallTip, small.right - 26, small.right - 14),
        Paint()..color = KanadeColors.lime,
      );
      final line = Paint()
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF141414).withValues(alpha: 0.7);
      final y = small.center.dy;
      canvas.drawLine(
        Offset(small.left + 12, y - 5),
        Offset(small.right - 12, y - 5),
        line,
      );
      canvas.drawLine(
        Offset(small.left + 12, y + 5),
        Offset(small.right - 20, y + 5),
        line,
      );
    });
  }

  /// 圆角矩形加一个指向 `tip` 的尾巴，尾巴根在底边 `from` 到 `to` 之间。
  Path _bubble(Rect rect, Offset tip, double from, double to) {
    return Path()
      ..addRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2.6)),
      )
      ..moveTo(from, rect.bottom - 1)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(to, rect.bottom - 1)
      ..close();
  }

  void _scaled(Canvas canvas, Offset pivot, double scale, VoidCallback draw) {
    if (scale <= 0) return;
    canvas
      ..save()
      ..translate(pivot.dx, pivot.dy)
      ..scale(scale)
      ..translate(-pivot.dx, -pivot.dy);
    draw();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EmptyCommentsPainter old) =>
      old.progress != progress ||
      old.bubble != bubble ||
      old.ink != ink ||
      old.muted != muted;
}

/// 一周内显示“3 天前”这样的相对时间，更早的只显示日期。
String _commentTime(AppLocalizations l, int secs) {
  final time = DateTime.fromMillisecondsSinceEpoch(secs * 1000);
  final ago = DateTime.now().difference(time);
  if (ago.inMinutes < 1) return l.timeJustNow;
  if (ago.inHours < 1) return l.timeMinutesAgo(ago.inMinutes);
  if (ago.inDays < 1) return l.timeHoursAgo(ago.inHours);
  if (ago.inDays < 7) return l.timeDaysAgo(ago.inDays);
  return DateFormat.yMd(l.localeName).format(time);
}

class CommentTile extends StatelessWidget {
  const CommentTile(
    this.c, {
    super.key,
    this.reply = false,
    this.showReplies = true,
  });

  final Comment c;

  /// 回复面板里的回复：头像小一号并缩进。
  final bool reply;

  /// 回复面板顶部的原评论不再显示“N 条回复”。
  final bool showReplies;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final faint = scheme.onSurfaceVariant;
    final radius = reply ? 14.0 : 18.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(reply ? 24 : 16, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: radius,
            backgroundColor: scheme.surfaceContainerHighest,
            backgroundImage: c.avatarUrl.isEmpty
                ? null
                : NetworkImage(httpsUrl(c.avatarUrl)),
            child: c.avatarUrl.isEmpty
                ? Icon(Icons.person, size: radius, color: faint)
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.nick,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: faint, fontSize: 13),
                      ),
                    ),
                    if (c.praiseCount > 0) ...[
                      Icon(Icons.thumb_up_alt_outlined, size: 14, color: faint),
                      const SizedBox(width: 4),
                      Text(
                        formatCount(l, c.praiseCount),
                        style: TextStyle(fontSize: 12, color: faint),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                _CommentText(
                  // 回复面板顶上的原评论只留 3 行，给回复腾地方
                  lines: showReplies ? 6 : 3,
                  TextSpan(
                    style: TextStyle(
                      fontSize: 15,
                      height: 23 / 15,
                      color: scheme.onSurface,
                    ),
                    children: [
                      if (c.replyTo.isNotEmpty)
                        TextSpan(
                          text: l.replyTo(c.replyTo),
                          style: TextStyle(color: faint),
                        ),
                      TextSpan(text: c.content),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                if (c.picUrl.isNotEmpty) ...[
                  // 回复面板顶上的原评论图片先收起来，不占地方
                  showReplies ? _CommentPicture(c) : _FoldedPicture(c),
                  const SizedBox(height: 6),
                ],
                Row(
                  children: [
                    Text(
                      _commentTime(l, c.timeSecs.toInt()),
                      style: TextStyle(fontSize: 12, color: faint),
                    ),
                    if (showReplies && c.replyCount > 0) ...[
                      const SizedBox(width: 10),
                      _RepliesButton(c),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 评论正文：超过 [lines] 行先收起，右下角给一个“展开 / 收起”。
class _CommentText extends StatefulWidget {
  const _CommentText(this.span, {required this.lines});

  final TextSpan span;
  final int lines;

  @override
  State<_CommentText> createState() => _CommentTextState();
}

class _CommentTextState extends State<_CommentText> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final base = DefaultTextStyle.of(context).style;
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(style: base, children: [widget.span]),
          maxLines: widget.lines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final long = painter.didExceedMaxLines;
        painter.dispose();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 展开、收起时高度慢慢变，不一下跳过去
            AnimatedSize(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Text.rich(
                widget.span,
                maxLines: _expanded ? null : widget.lines,
                overflow: _expanded ? null : TextOverflow.ellipsis,
              ),
            ),
            if (long)
              Align(
                alignment: Alignment.centerRight,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 2, left: 16),
                    child: Text(
                      _expanded ? l.showLess : l.showMore,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// “N 条回复”胶囊。手机上点开是底部面板；Windows 上胶囊自己长成右边的一个弹窗，关掉时缩回来。
class _RepliesButton extends StatefulWidget {
  const _RepliesButton(this.c);

  final Comment c;

  @override
  State<_RepliesButton> createState() => _RepliesButtonState();
}

class _RepliesButtonState extends State<_RepliesButton> {
  bool _open = false;

  void _tap() {
    if (!Platform.isWindows) {
      unawaited(
        showExpandableSheet<void>(
          context: context,
          heightFactor: 0.75,
          builder: (context, controller) =>
              _Replies(widget.c, controller: controller),
        ),
      );
      return;
    }
    final box = context.findRenderObject()! as RenderBox;
    final route = _RepliesRoute(
      anchor: box.localToGlobal(Offset.zero) & box.size,
      root: widget.c,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    );
    // 弹窗开着时胶囊藏起来，看起来就是它自己变成了弹窗
    setState(() => _open = true);
    unawaited(Navigator.of(context, rootNavigator: true).push(route));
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
  Widget build(BuildContext context) => Opacity(
    opacity: _open ? 0 : 1,
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: _tap, child: _RepliesLabel(widget.c)),
    ),
  );
}

class _RepliesLabel extends StatelessWidget {
  const _RepliesLabel(this.c);

  final Comment c;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final color = Theme.of(context).colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l.replyCount(c.replyCount),
            style: TextStyle(fontSize: 12, color: color),
          ),
          Icon(Icons.chevron_right, size: 14, color: color),
        ],
      ),
    );
  }
}

/// 回复面板里面：标题、原评论、回复列表。底部面板和 Windows 弹窗共用。
class _Replies extends StatelessWidget {
  const _Replies(this.root, {this.controller, this.top = 0});

  final Comment root;
  final ScrollController? controller;
  final double top;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final (_, band) = sheetColors(scheme);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, top, 16, 2),
          child: Text(
            l.replyCount(root.replyCount),
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
        ),
        CommentTile(root, showReplies: false),
        Divider(height: 8, thickness: 8, color: band),
        Expanded(
          child: _CommentList(
            controller: controller,
            reply: true,
            load: (cursor) => api.getReplyFeed(rootId: root.id, cursor: cursor),
          ),
        ),
      ],
    );
  }
}

class _RepliesRoute extends PopupRoute<void> {
  _RepliesRoute({
    required this.anchor,
    required this.root,
    required this.barrierLabel,
  });

  /// 胶囊在屏幕上的位置，弹窗从这里长出来、缩回这里。
  final Rect anchor;
  final Comment root;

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
  ) => _RepliesPopup(
    anchor: anchor,
    root: root,
    animation: _curved,
    route: animation,
  );
}

class _RepliesPopup extends StatelessWidget {
  const _RepliesPopup({
    required this.anchor,
    required this.root,
    required this.animation,
    required this.route,
  });

  final Rect anchor;
  final Comment root;

  /// 加了曲线的进度：0 是胶囊，1 是展开的弹窗。
  final Animation<double> animation;

  /// 路由本身的动画，只用来判断是在展开还是在收起。
  final Animation<double> route;

  static const _width = 400.0, _maxHeight = 600.0, _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, _) = sheetColors(scheme);
    final screen = MediaQuery.sizeOf(context);
    final inset = MediaQuery.paddingOf(context);
    final height = min(_maxHeight, screen.height - inset.top - 2 * _gap);
    // 放在胶囊右边、顶边对齐；窗口放不下时往里收
    final left = (anchor.right + _gap).clamp(
      _gap,
      max(_gap, screen.width - _width - _gap).toDouble(),
    );
    final top = anchor.top.clamp(
      inset.top + _gap,
      max(inset.top + _gap, screen.height - height - _gap).toDouble(),
    );
    final panel = Rect.fromLTWH(left, top, _width, height);
    final pill = scheme.surfaceContainerHigh;
    return Material(
      type: MaterialType.transparency,
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, child) {
          final t = animation.value;
          final rect = Rect.lerp(anchor, panel, t)!;
          final radius = lerpDouble(anchor.height / 2, 20, t)!;
          final shape = RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: t),
              width: 0.5,
            ),
          );
          return Stack(
            children: [
              Positioned.fromRect(
                rect: rect,
                child: IgnorePointer(
                  ignoring: route.status == AnimationStatus.reverse,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: Color.lerp(pill, bg, t),
                      shape: shape,
                      shadows: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25 * t),
                          blurRadius: 24,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: ClipPath(
                      clipper: ShapeBorderClipper(shape: shape),
                      child: Stack(
                        children: [
                          // 内容按展开后的大小排好，跟着外框一起露出来
                          OverflowBox(
                            alignment: Alignment.topLeft,
                            minWidth: panel.width,
                            maxWidth: panel.width,
                            minHeight: panel.height,
                            maxHeight: panel.height,
                            child: Opacity(
                              opacity: ((t - 0.35) / 0.65).clamp(0.0, 1.0),
                              child: child,
                            ),
                          ),
                          Opacity(
                            opacity: (1 - t / 0.3).clamp(0.0, 1.0),
                            child: OverflowBox(
                              alignment: Alignment.topLeft,
                              maxWidth: double.infinity,
                              maxHeight: double.infinity,
                              child: _RepliesLabel(root),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
        child: _Replies(root, top: 16),
      ),
    );
  }
}

/// 默认收起的图片：一个“显示图片 / 隐藏图片”的小胶囊，点了图片展开或收回。
class _FoldedPicture extends StatefulWidget {
  const _FoldedPicture(this.c);

  final Comment c;

  @override
  State<_FoldedPicture> createState() => _FoldedPictureState();
}

class _FoldedPictureState extends State<_FoldedPicture> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    const duration = Duration(milliseconds: 300);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: scheme.surfaceContainerHigh,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => _shown = !_shown),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _shown ? Icons.hide_image_outlined : Icons.image_outlined,
                    size: 14,
                    color: scheme.onSurface,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _shown ? l.hidePicture : l.showPicture,
                    style: TextStyle(fontSize: 12, color: scheme.onSurface),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: duration,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: AnimatedSwitcher(
            duration: duration,
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topLeft,
              children: [...previous, ?current],
            ),
            child: _shown
                ? Padding(
                    key: const ValueKey(true),
                    padding: const EdgeInsets.only(top: 8),
                    child: _CommentPicture(widget.c),
                  )
                : const SizedBox(key: ValueKey(false), width: double.infinity),
          ),
        ),
      ],
    );
  }
}

/// 评论里的图片：按原图比例显示缩略图，点开后缩略图放大飞到全屏。
class _CommentPicture extends StatefulWidget {
  const _CommentPicture(this.c);

  final Comment c;

  @override
  State<_CommentPicture> createState() => _CommentPictureState();
}

class _CommentPictureState extends State<_CommentPicture> {
  /// 同一条评论会同时出现在几个分类里，Hero 的标记不能重复，所以每个缩略图各用各的。
  final _tag = Object();

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final url = httpsUrl(c.picUrl);
    final real = c.picWidth > 0 && c.picHeight > 0
        ? c.picWidth / c.picHeight
        : null;
    // 没给尺寸时按方图处理；过长过宽的图只裁出中间一块
    final ratio = (real ?? 1.0).clamp(0.5, 2.0);
    const side = 160.0;
    final thumb = ResizeImage(NetworkImage(url), width: 480);
    return GestureDetector(
      // 走根导航器，盖住底栏；路由不是不透明的，后面的评论页还在
      onTap: () => Navigator.of(context, rootNavigator: true).push(
        PageRouteBuilder<void>(
          opaque: false,
          barrierColor: Colors.black.withValues(alpha: 0.9),
          pageBuilder: (_, _, _) => _PictureViewer(
            url: url,
            thumb: thumb,
            tag: _tag,
            aspectRatio: real,
          ),
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      ),
      child: Hero(
        tag: _tag,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: ratio < 1 ? side * ratio : side,
            height: ratio > 1 ? side / ratio : side,
            child: Image(
              image: thumb,
              fit: BoxFit.cover,
              errorBuilder: (context, _, _) => ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: const Icon(Icons.broken_image_outlined),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 全屏看图，可以缩放，点一下关闭。
class _PictureViewer extends StatelessWidget {
  const _PictureViewer({
    required this.url,
    required this.thumb,
    required this.tag,
    required this.aspectRatio,
  });

  final String url;

  /// 列表里已经加载好的缩略图，原图下载完之前先顶着，飞过来时不会是空的。
  final ImageProvider thumb;
  final Object tag;

  /// 原图宽高比，接口没给时是 null。
  final double? aspectRatio;

  @override
  Widget build(BuildContext context) {
    final image = Image.network(
      url,
      fit: BoxFit.contain,
      frameBuilder: (_, child, frame, _) =>
          frame == null ? Image(image: thumb, fit: BoxFit.contain) : child,
    );
    return GestureDetector(
      onTap: () => Navigator.of(context).pop(),
      child: InteractiveViewer(
        maxScale: 4,
        child: Center(
          child: Hero(
            tag: tag,
            child: aspectRatio == null
                ? image
                : AspectRatio(aspectRatio: aspectRatio!, child: image),
          ),
        ),
      ),
    );
  }
}
