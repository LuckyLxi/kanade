import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_controller.dart';
import '../../desktop/desktop_settings.dart';
import '../../download/download_controller.dart';
import '../../l10n/l10n_ext.dart';
import '../../player/player_controller.dart';
import '../../settings/audio_settings.dart';
import '../../settings/locale_controller.dart';
import '../../settings/lyric_settings.dart';
import '../../settings/lyrics_window_settings.dart';
import '../../settings/theme_controller.dart';
import '../../src/rust/api/music.dart' as api;
import '../../src/rust/api/types.dart';
import '../../update/app_update.dart';
import '../dislike_page.dart';
import '../equalizer_page.dart';
import '../foryou_settings_page.dart';
import '../color_picker_dialog.dart';
import '../download_actions.dart';
import '../glass.dart';
import '../kanade_dialog.dart';
import '../lyric_options_sheet.dart';
import '../smooth_scroll.dart';
import '../theme_reveal.dart';
import '../toast.dart';
import '../update_dialog.dart';
import '../widgets.dart';

part 'settings_tiles.dart';
part 'playback_section.dart';
part 'appearance_section.dart';
part 'lyrics_section.dart';
part 'desktop_section.dart';
part 'storage_section.dart';
part 'download_section.dart';
part 'account_section.dart';
part 'about_section.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const SettingsPage());

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

/// 内容区宽过这个就左边分类、右边内容。
const _wideWidth = 720.0;

/// 分区在页面里的位置：标题、是不是宽屏、是不是第一类。
typedef _Frame = ({String title, bool wide, bool first});

/// 一个分类：标题、左侧分类栏的图标，以及建出这一类的组件。
typedef _Section = ({
  String title,
  IconData icon,
  Widget Function(_Frame) build,
});

class _SettingsPageState extends State<SettingsPage> {
  final _scroll = SmoothScrollController();

  /// 按构造函数认分区：账号那类出现或消失时，
  /// 后面的分区不会因为序号错位丢掉状态。
  final _sectionKeys = <Object, GlobalKey>{};
  var _order = <GlobalKey>[];
  var _current = 0;
  var _wide = false;
  var _builtWide = false;

  /// 点左边分类后正在滚过去。
  var _jumping = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_spy);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// 宽屏时左边高亮滚到的那一类：顶到上沿附近的最后一类，滚到底就是最后一类。
  void _spy() {
    if (!_wide || !_scroll.hasClients || _jumping) return;
    final pos = _scroll.position;
    var current = 0;
    if (pos.pixels >= pos.maxScrollExtent - 2) {
      current = _order.length - 1;
    } else {
      for (var i = 0; i < _order.length; i++) {
        final box = _order[i].currentContext?.findRenderObject();
        if (box == null) continue;
        final top = RenderAbstractViewport.of(box)
            .getOffsetToReveal(box, 0)
            .offset;
        if (top - 40 <= pos.pixels) current = i;
      }
    }
    if (current != _current) setState(() => _current = current);
  }

  /// 点左边分类滚过去：距离越远滚得越久，途中高亮停在点的那一类，不在经过的分类上乱跳。
  void _jump(int i) {
    final box = _order[i].currentContext?.findRenderObject();
    if (box == null || !_scroll.hasClients) return;
    final pos = _scroll.position;
    final target = RenderAbstractViewport.of(box)
        .getOffsetToReveal(box, 0)
        .offset
        .clamp(pos.minScrollExtent, pos.maxScrollExtent);
    final distance = (target - pos.pixels).abs();
    setState(() => _current = i);
    if (distance < 1) return;
    _jumping = true;
    _scroll
        .animateTo(
          target,
          duration: Duration(
            milliseconds: (280 + distance / 5).clamp(280, 560).round(),
          ),
          curve: Curves.easeInOutCubic,
        )
        .whenComplete(() {
          _jumping = false;
          // 中途被滚轮或拖动打断时，按停下的位置重新高亮
          if (mounted && (_scroll.position.pixels - target).abs() > 1) _spy();
        });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final loggedIn = context.select<AuthController, bool>((a) => a.loggedIn);

    final List<_Section> sections = [
      (
        title: l.settingsPlayback,
        icon: Icons.play_circle_outline,
        build: _PlaybackSection.new,
      ),
      (
        title: l.settingsAppearance,
        icon: Icons.palette_outlined,
        build: _AppearanceSection.new,
      ),
      if (Platform.isWindows)
        (
          title: l.settingsDesktop,
          icon: Icons.desktop_windows_outlined,
          build: _DesktopSection.new,
        ),
      if (Platform.isAndroid)
        (
          title: l.floatingLyrics,
          icon: Icons.lyrics_outlined,
          build: _FloatingLyricsSection.new,
        ),
      (
        title: l.settingsStorage,
        icon: Icons.storage_outlined,
        build: _StorageSection.new,
      ),
      (
        title: l.settingsDownloads,
        icon: Icons.download_outlined,
        build: _DownloadSection.new,
      ),
      if (loggedIn)
        (
          title: l.settingsAccount,
          icon: Icons.person_outline,
          build: _AccountSection.new,
        ),
      (
        title: l.settingsAbout,
        icon: Icons.info_outline,
        build: _AboutSection.new,
      ),
    ];
    _order = [
      for (final s in sections)
        _sectionKeys.putIfAbsent(s.build, GlobalKey.new),
    ];
    if (_current >= _order.length) _current = _order.length - 1;

    Widget group(int i, {required bool wide}) {
      final s = sections[i];
      return KeyedSubtree(
        key: _order[i],
        child: s.build((title: s.title, wide: wide, first: i == 0)),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(l.settings)),
      // 下拉菜单在 OverlayPortal 里继承这里：采样共享纹理直接画进窗口的玻璃，
      // Windows 上第一次打开要现编几个 GL 程序，卡 400ms 以上
      body: KanadeGlass.liveBackdrop(
        child: LayoutBuilder(
          builder: (context, constraints) {
            _wide = constraints.maxWidth >= _wideWidth;
            if (_wide) _builtWide = true;
            // 窄屏不用跟着高亮分类，用懒加载列表：进页面那一帧只排看得见的几类，
            // 一次排完整页要几十毫秒，转场开头会顿一下。排过的留着，滚回来不用重新读数据。
            if (!_wide) {
              return ListView(
                controller: _scroll,
                // 宽屏缩成窄屏时各类都已经建好，全接过来，不然看不见的那些会被丢掉重建
                scrollCacheExtent: _builtWide
                    ? const ScrollCacheExtent.pixels(100000)
                    : null,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                children: [
                  for (var i = 0; i < sections.length; i++)
                    _KeepAlive(child: group(i, wide: false)),
                  const BottomSpacer(),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 200,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 12, 16),
                    // 选中的底色是单独的一块，换分类时上下滑过去
                    child: Stack(
                      children: [
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                          top: _current * _CategoryTab.extent,
                          left: 0,
                          right: 0,
                          height: _CategoryTab.height,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        Column(
                          children: [
                            for (var i = 0; i < sections.length; i++)
                              _CategoryTab(
                                icon: sections[i].icon,
                                title: sections[i].title,
                                selected: i == _current,
                                onTap: () => _jump(i),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 4, 32, 0),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 620),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < sections.length; i++)
                              group(i, wide: true),
                            const BottomSpacer(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
