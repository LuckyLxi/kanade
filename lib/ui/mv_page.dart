import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import '../data/data_ext.dart';
import '../l10n/l10n_ext.dart';
import '../player/player_controller.dart';
import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';
import 'keyed_route.dart';
import 'mv_controls.dart';
import 'singer_page.dart';
import 'user_page.dart';
import 'widgets.dart';

/// MV 播放页：窄窗口上面是 16:9 播放器（自己的控制层，返回键也在里面），下面是资料；
/// Windows 宽窗口左右分栏，可切到剧场模式只留画面。
/// 打开时暂停正在放的歌，离开时不自动恢复。
class MvPage extends StatelessWidget {
  const MvPage({super.key, required this.vid, required this.title});

  final String vid;
  final String title;

  static Route<void> route(String vid, String title) => MaterialPageRoute(
    builder: (_) => MvPage(vid: vid, title: title),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            // 加载中和加载失败时用这个返回；加载好以后被播放器盖住，由控制层里的返回接手
            const Positioned(top: 8, left: 8, child: _BackButton()),
            AsyncView<MvDetail>(
              load: () => api.getMvDetail(vid: vid),
              builder: (context, d) => _Body(d),
            ),
          ],
        ),
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  const _BackButton();

  @override
  Widget build(BuildContext context) => IconButton(
    style: IconButton.styleFrom(
      backgroundColor: Colors.black54,
      foregroundColor: Colors.white,
    ),
    icon: const Icon(Icons.chevron_left_rounded),
    onPressed: () => Navigator.of(context).maybePop(),
  );
}

class _Body extends StatefulWidget {
  const _Body(this.d);

  final MvDetail d;

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  /// 默认 720P：比 1080P 省流量，手机和窗口里都够清楚。
  static const _defaultHeight = 720;

  final _player = Player(
    configuration: const PlayerConfiguration(title: 'Kanade MV'),
  );
  late final _controller = VideoController(_player);

  /// 全屏页里的控制层也要跟着变，所以用通知而不是 setState。
  final _stream = ValueNotifier<MvStream?>(null);

  /// Windows 上比这宽就左右分栏。手机横屏也比这宽，但还是用触屏的竖排。
  static const _wideWidth = 760.0;

  /// 宽窄切换时画面换了父节点，靠它挪过去而不是重建：
  /// 全屏页用的是这个 Video 的状态，重建会把它销毁。
  final _videoKey = GlobalKey();

  /// 资料栏宽度，含和画面之间的 16 间距。
  static const _sideWidth = 316.0;

  /// 剧场模式只在宽窗口出现；全屏页里的控制层也要读，所以用通知。
  final _theater = ValueNotifier(false);

  /// 清晰度菜单从高到低。
  late final _streams = [...widget.d.streams]
    ..sort((a, b) => b.height.compareTo(a.height));

  @override
  void initState() {
    super.initState();
    final streams = widget.d.streams;
    if (streams.isEmpty) return;
    final music = context.read<PlayerController>();
    // pause 会马上通知整个 App 重建，initState 在构建中途不能这样做（第一次点开会失败），
    // 等这一帧建完再暂停
    WidgetsBinding.instance.addPostFrameCallback((_) => music.pause());
    // 起始音量跟音乐一致，MV 里调的不保存
    unawaited(_player.setVolume(music.audio.volume));
    _play(
      streams.lastWhere(
        (s) => s.height <= _defaultHeight,
        orElse: () => streams.first,
      ),
      Duration.zero,
    );
  }

  @override
  void dispose() {
    _player.dispose();
    _stream.dispose();
    _theater.dispose();
    super.dispose();
  }

  void _play(MvStream stream, Duration start) {
    _stream.value = stream;
    _player.open(Media(stream.url, start: start));
  }

  /// 换清晰度时从当前位置接着放。
  void _switch(MvStream stream) {
    if (stream == _stream.value) return;
    _play(stream, _player.state.position);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    Widget video({required bool wide}) => AspectRatio(
      key: _videoKey,
      aspectRatio: 16 / 9,
      child: d.streams.isEmpty
          ? Stack(
              fit: StackFit.expand,
              children: [
                Cover(d.coverUrl, radius: 0),
                ColoredBox(
                  color: Colors.black54,
                  child: Center(
                    child: Text(
                      AppLocalizations.of(context).mvUnavailable,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ),
                const Positioned(top: 8, left: 8, child: _BackButton()),
              ],
            )
          : Video(
              controller: _controller,
              controls: (_) => MvControls(
                player: _player,
                title: d.name,
                streams: _streams,
                stream: _stream,
                onStream: _switch,
                theater: wide ? _theater : null,
              ),
            ),
    );
    return LayoutBuilder(
      builder: (context, c) {
        if (!Platform.isWindows || c.maxWidth < _wideWidth) {
          return ListView(
            children: [
              video(wide: false),
              ..._info(context, 16),
              const BottomSpacer(),
            ],
          );
        }
        // 宽窗口：左边画面，右边资料；剧场模式资料栏往右收起，画面跟着变大
        final bottom = MediaQuery.paddingOf(context).bottom;
        final player = video(wide: true);
        final side = ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: _info(context, 0),
        );
        return ColoredBox(
          // 盖住页面底下加载时用的返回键，不然会从画面左边露出一点
          color: Theme.of(context).scaffoldBackgroundColor,
          child: ValueListenableBuilder(
            valueListenable: _theater,
            builder: (context, theater, _) => TweenAnimationBuilder<double>(
              tween: Tween(end: theater ? 1 : 0),
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeInOutCubic,
              builder: (context, t, _) => Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, bottom + 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      // 窗口矮时按高度缩小画面，保持 16:9
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: player,
                        ),
                      ),
                    ),
                    if (t < 1)
                      ClipRect(
                        child: SizedBox(
                          width: _sideWidth * (1 - t),
                          child: OverflowBox(
                            alignment: Alignment.centerLeft,
                            minWidth: _sideWidth,
                            maxWidth: _sideWidth,
                            child: Opacity(
                              opacity: 1 - t,
                              child: Padding(
                                padding: const EdgeInsets.only(left: 16),
                                child: side,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// 标题、播放量、歌手和简介；[h] 是左右留白。
  List<Widget> _info(BuildContext context, double h) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final d = widget.d;
    return [
      Padding(
        padding: EdgeInsets.fromLTRB(h, 16, h, 0),
        child: Text(
          d.name,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(h, 6, h, 0),
        child: Text(
          [
            if (d.uploader.isNotEmpty) d.uploader,
            if (d.playCount > BigInt.zero)
              '▶ ${formatCount(l, d.playCount.toInt())}',
            if (d.publishDate.isNotEmpty) d.publishDate,
          ].join(' · '),
          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
        ),
      ),
      for (final s in d.singers)
        Padding(
          padding: EdgeInsets.fromLTRB(h, 12, h, 0),
          child: Material(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: s.mid.isEmpty
                  ? null
                  : () => openPage(context, SingerPage.route(s.mid, s.name)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Row(
                  children: [
                    ClipOval(
                      child: Cover(singerAvatar(s.mid), size: 40, radius: 0),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        s.name,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ),
        ),
      if (d.description.isNotEmpty)
        Padding(
          padding: EdgeInsets.fromLTRB(h, 14, h, 0),
          child: IntroText(d.description),
        ),
    ];
  }
}
