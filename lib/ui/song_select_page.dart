import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/data_ext.dart';
import '../l10n/l10n_ext.dart';
import '../player/player_controller.dart';
import '../src/rust/api/types.dart';
import 'bar_footer.dart';
import 'download_actions.dart';
import 'glass.dart';
import 'kanade_dialog.dart';
import 'smooth_scroll.dart';
import 'song_actions.dart';
import 'toast.dart';
import 'widgets.dart';

/// 多选：勾几首歌，一起下一首播放、加入歌单、加红心（在“我喜欢”里是取消红心）或下载。
/// 这几个按钮放在播放条底下（[BarFooter]）。
class SongSelectPage extends StatefulWidget {
  const SongSelectPage(this.songs, {this.unlike = false, super.key});

  final List<Song> songs;

  /// 从“我喜欢”进来时红心按钮改成取消喜欢，直接放也算放“我喜欢”。
  final bool unlike;

  static Route<void> route(List<Song> songs, {bool unlike = false}) =>
      MaterialPageRoute(builder: (_) => SongSelectPage(songs, unlike: unlike));

  @override
  State<SongSelectPage> createState() => _SongSelectPageState();
}

class _SongSelectPageState extends State<SongSelectPage> {
  final _picked = <int>{};

  /// 勾选的数量，播放条底下那排按钮跟着它变成可点 / 不可点。
  final _count = ValueNotifier(0);
  final _scroll = SmoothScrollController();
  BarFooter? _footer;

  List<Song> get _songs => [
    for (var i = 0; i < widget.songs.length; i++)
      if (_picked.contains(i)) widget.songs[i],
  ];

  void _update(VoidCallback change) {
    setState(change);
    _count.value = _picked.length;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_footer != null) return;
    final footer = _footer = BarFooter(ModalRoute.of(context)!, _actions);
    // 播放条那一层收到通知会重建，不能在构建期间改
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) BarFooter.current.value = footer;
    });
  }

  @override
  void dispose() {
    if (BarFooter.current.value == _footer) BarFooter.current.value = null;
    // _count 不释放：播放条收回那一排的途中还在听它（见 BarFooterMotion.build）
    _scroll.dispose();
    super.dispose();
  }

  /// 操作完成后退出多选。
  /// 选了不止一首时先弹窗确认，确认了才做 [action]。
  Future<bool> Function(List<Song>) _confirmed(
    IconData icon,
    String label,
    String Function(int count) message,
    Future<bool> Function(List<Song>) action,
  ) => (songs) async {
    if (songs.length > 1) {
      final l = AppLocalizations.of(context);
      final ok = await showKanadeDialog<bool>(
        context,
        builder: (context) => KanadeDialog(
          icon: icon,
          message: message(songs.length),
          actions: [
            KanadeDialogAction(
              label: label,
              primary: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            KanadeDialogAction(
              label: l.cancel,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return false;
    }
    return action(songs);
  };

  Future<void> _run(Future<bool> Function(List<Song>) action) async {
    if (await action(_songs) && mounted) Navigator.of(context).pop();
  }

  Future<bool> _playNext(List<Song> songs) async {
    final l = AppLocalizations.of(context);
    final player = context.read<PlayerController>();
    if (player.current == null) {
      await player.playList(songs, 0, liked: widget.unlike);
      return true;
    }
    // 倒着插到当前这首后面，播放顺序和勾选的顺序一样
    for (final s in songs.reversed) {
      player.playNext(s);
    }
    showToast(context, l.queuedNext, kind: ToastKind.success);
    return true;
  }

  /// 播放条底下那一排，在播放条那一层里建，按钮的动作还是在这一页上做。
  Widget _actions(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ValueListenableBuilder(
      valueListenable: _count,
      builder: (context, count, _) {
        final enabled = count > 0;
        return Center(
          // 桌面播放栏很宽，按钮不铺满整条
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Row(
              children: [
                _Action(
                  icon: Icons.queue_play_next_rounded,
                  label: l.playNext,
                  onTap: enabled
                      ? () => _run(
                          _confirmed(
                            Icons.queue_play_next_rounded,
                            l.playNext,
                            l.playNextSongsConfirm,
                            _playNext,
                          ),
                        )
                      : null,
                ),
                _Action(
                  icon: Icons.playlist_add_rounded,
                  label: l.addToPlaylist,
                  onTap: enabled
                      ? () => _run((s) => addSongsToPlaylist(this.context, s))
                      : null,
                ),
                if (widget.unlike)
                  _Action(
                    icon: Icons.heart_broken_rounded,
                    label: l.unlike,
                    onTap: enabled
                        ? () => _run(
                            _confirmed(
                              Icons.heart_broken_rounded,
                              l.unlike,
                              l.unlikeSongsConfirm,
                              (s) => unlikeSongs(this.context, s),
                            ),
                          )
                        : null,
                  )
                else
                  _Action(
                    icon: Icons.favorite_border_rounded,
                    label: l.likeShort,
                    onTap: enabled
                        ? () => _run(
                            _confirmed(
                              Icons.favorite_border_rounded,
                              l.likeShort,
                              l.likeSongsConfirm,
                              (s) => likeSongs(this.context, s),
                            ),
                          )
                        : null,
                  ),
                _Action(
                  icon: Icons.download_rounded,
                  label: l.download,
                  onTap: enabled
                      ? () => _run((s) => downloadSongs(this.context, s))
                      : null,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final top = MediaQuery.paddingOf(context).top;
    final total = widget.songs.length;
    final all = total > 0 && _picked.length == total;
    return GlassBackScaffold(
      trailing: _SelectAllIcon(
        all,
        color: all ? scheme.primary : scheme.onSurface,
      ),
      trailingLabel: all ? l.selectNone : l.selectAll,
      onTrailing: () => _update(() {
        all
            ? _picked.clear()
            : _picked.addAll([for (var i = 0; i < total; i++) i]);
      }),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 左右让出浮着的玻璃返回钮和全选钮
          Padding(
            padding: EdgeInsets.fromLTRB(76, top + 8, 76, 4),
            child: SizedBox(
              height: 44,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _SelectedCount(_picked.length),
              ),
            ),
          ),
          Expanded(
            // 顶上的安全区已经由上面那行让过了
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: ListView.builder(
                controller: _scroll,
                itemCount: total,
                itemBuilder: (context, i) {
                  final s = widget.songs[i];
                  final picked = _picked.contains(i);
                  void toggle() => _update(
                    () => picked ? _picked.remove(i) : _picked.add(i),
                  );
                  return ListTile(
                    onTap: toggle,
                    leading: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(value: picked, onChanged: (_) => toggle()),
                        const SizedBox(width: 4),
                        Cover(s.coverUrl, size: 44, radius: 8),
                      ],
                    ),
                    title: Text(
                      s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      singerNames(s),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// “已选 N 首”：数字变化时一位一位滚动，变多往上滚，变少往下滚。
class _SelectedCount extends StatefulWidget {
  const _SelectedCount(this.count);

  final int count;

  @override
  State<_SelectedCount> createState() => _SelectedCountState();
}

class _SelectedCountState extends State<_SelectedCount> {
  /// 1 变多（新数字从下面上来），-1 变少。
  var _dir = 1;

  @override
  void didUpdateWidget(_SelectedCount old) {
    super.didUpdateWidget(old);
    if (widget.count != old.count) _dir = widget.count > old.count ? 1 : -1;
  }

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w700,
      // 等宽数字，滚动时左右不晃
      fontFeatures: [FontFeature.tabularFigures()],
    );
    final digits = '${widget.count}';
    final text = AppLocalizations.of(context).selectedCount(widget.count);
    final at = text.indexOf(digits);
    final dir = _dir.toDouble();
    Widget digit(int place, String d) => AnimatedSwitcher(
      // 同一位换数字才滚；位数变了，多出来的那位单独淡入淡出
      key: ValueKey(place),
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final entering = child.key == ValueKey(d);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(
              begin: Offset(0, entering ? 0.7 * dir : -0.7 * dir),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: Text(d, key: ValueKey(d), style: style),
    );
    return DefaultTextStyle.merge(
      style: style,
      maxLines: 1,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (at > 0) Text(text.substring(0, at)),
          ClipRect(
            child: AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 按从右往左的位数做 key，进位时个位还是原来那个
                  for (var i = 0; i < digits.length; i++)
                    digit(digits.length - i, digits[i]),
                ],
              ),
            ),
          ),
          if (at >= 0 && at + digits.length < text.length)
            Text(text.substring(at + digits.length)),
        ],
      ),
    );
  }
}

/// 全选钮里的双勾：全选后变主题色，换状态时轻轻往里缩一下再弹回，只弹一次。
class _SelectAllIcon extends StatefulWidget {
  const _SelectAllIcon(this.all, {required this.color});

  final bool all;
  final Color color;

  @override
  State<_SelectAllIcon> createState() => _SelectAllIconState();
}

class _SelectAllIconState extends State<_SelectAllIcon>
    with SingleTickerProviderStateMixin {
  late final _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );

  @override
  void didUpdateWidget(_SelectAllIcon old) {
    super.didUpdateWidget(old);
    if (old.all != widget.all) _bounce.forward(from: 0);
  }

  @override
  void dispose() {
    _bounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _bounce,
      builder: (_, child) => Transform.scale(
        // 0 → 1 走一个半圈：缩到 0.8 再回到 1，不冲过头
        scale: 1 - 0.2 * math.sin(math.pi * _bounce.value),
        child: child,
      ),
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: widget.color),
        duration: const Duration(milliseconds: 200),
        builder: (_, color, _) => Icon(Icons.done_all_rounded, color: color),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = onTap == null
        ? scheme.onSurface.withValues(alpha: 0.38)
        : scheme.onSurface;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
