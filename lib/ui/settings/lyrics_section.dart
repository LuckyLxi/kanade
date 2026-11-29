part of 'settings_page.dart';

const _overlay = MethodChannel('kanade/recognize');

/// 歌词那几行的下拉菜单。
class _LyricsMenus {
  final sung = GlobalKey<GlassDropdownState<int>>();
  final unsung = GlobalKey<GlassDropdownState<int>>();
  final lines = GlobalKey<GlassDropdownState<bool>>();
  final align = GlobalKey<GlassDropdownState<LyricsAlign>>();
}

/// 第一次打开时还没有悬浮窗权限，直接去系统设置里开。
Future<void> _setFloatingLyrics(
  LyricsWindowSettings lyrics,
  bool on,
  bool? canOverlay,
) async {
  lyrics.setLyricsVisible(on);
  if (on && canOverlay == false) {
    await _overlay.invokeMethod('openOverlaySettings');
  }
}

/// Windows 的桌面歌词和 Android 的悬浮歌词，设置是同一份。
List<Widget> _lyricsRows(
  BuildContext context,
  AppLocalizations l,
  _LyricsMenus menus,
  LyricsWindowSettings lyrics, {
  bool? canOverlay,
}) {
  final android = Platform.isAndroid;
  String linesText(bool single) =>
      single ? l.desktopLyricsSingle : l.desktopLyricsDouble;
  String alignText(LyricsAlign a) => switch (a) {
    LyricsAlign.left => l.alignLeft,
    LyricsAlign.center => l.alignCenter,
    LyricsAlign.right => l.alignRight,
    LyricsAlign.stagger => l.alignStagger,
  };
  final align =
      lyrics.lyricsSingleLine && lyrics.lyricsAlign == LyricsAlign.stagger
      ? LyricsAlign.center
      : lyrics.lyricsAlign;
  void setVisible(bool v) => android
      ? _setFloatingLyrics(lyrics, v, canOverlay)
      : lyrics.setLyricsVisible(v);
  return [
    _Item(
      icon: Icons.lyrics_outlined,
      title: android ? l.floatingLyrics : l.desktopLyrics,
      hint: !android
          ? l.desktopLyricsHint
          : lyrics.lyricsVisible && canOverlay == false
          ? l.floatingLyricsNoPermission
          : l.floatingLyricsHint,
      onTap: () => android && lyrics.lyricsVisible && canOverlay == false
          ? _overlay.invokeMethod('openOverlaySettings')
          : setVisible(!lyrics.lyricsVisible),
      trailing: Switch(
        value: lyrics.lyricsVisible,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        onChanged: setVisible,
      ),
    ),
    if (lyrics.lyricsVisible)
      _Item(
        icon: Icons.lock_outline_rounded,
        title: android ? l.floatingLyricsLock : l.desktopLyricsLock,
        hint: android ? l.floatingLyricsLockHint : l.desktopLyricsLockHint,
        onTap: () => lyrics.setLyricsLocked(!lyrics.lyricsLocked),
        trailing: Switch(
          value: lyrics.lyricsLocked,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onChanged: lyrics.setLyricsLocked,
        ),
      ),
    if (lyrics.lyricsVisible)
      for (final (menu, icon, title, color, onSelected) in [
        (
          menus.sung,
          Icons.format_color_fill_rounded,
          l.desktopLyricsSung,
          lyrics.lyricsSung,
          lyrics.setLyricsSung,
        ),
        (
          menus.unsung,
          Icons.format_color_text_rounded,
          l.desktopLyricsUnsung,
          lyrics.lyricsUnsung,
          lyrics.setLyricsUnsung,
        ),
      ])
        _Item(
          icon: icon,
          title: title,
          value: GlassDropdown<int>(
            key: menu,
            title: title,
            // 自定义颜色不在列表里，不打勾，再点“自定义”也能重新选
            values: const [...lyricsColors, -1],
            selected: color,
            label: (c) => c < 0 ? l.colorCustom : _colorName(l, c),
            onSelected: (c) =>
                _selectColor(context, c, title, color, onSelected),
            child: _ColorValue(color, _colorName(l, color)),
          ),
          onTap: () => menu.currentState?.open(),
        ),
    if (lyrics.lyricsVisible) ...[
      _Item(
        icon: Icons.view_agenda_outlined,
        title: l.desktopLyricsLines,
        value: GlassDropdown<bool>(
          key: menus.lines,
          title: l.desktopLyricsLines,
          values: const [false, true],
          selected: lyrics.lyricsSingleLine,
          label: linesText,
          onSelected: lyrics.setLyricsSingleLine,
          child: _Value(linesText(lyrics.lyricsSingleLine)),
        ),
        onTap: () => menus.lines.currentState?.open(),
      ),
      _Item(
        icon: Icons.format_align_center_rounded,
        title: l.desktopLyricsAlign,
        value: GlassDropdown<LyricsAlign>(
          key: menus.align,
          title: l.desktopLyricsAlign,
          // 单行没有错开，显示成居中
          values: lyrics.lyricsSingleLine
              ? const [LyricsAlign.left, LyricsAlign.center, LyricsAlign.right]
              : LyricsAlign.values,
          selected: align,
          label: alignText,
          onSelected: lyrics.setLyricsAlign,
          child: _Value(alignText(align)),
        ),
        onTap: () => menus.align.currentState?.open(),
      ),
      _Item(
        icon: Icons.border_color_outlined,
        title: l.desktopLyricsOutline,
        onTap: () => lyrics.setLyricsOutline(!lyrics.lyricsOutline),
        trailing: Switch(
          value: lyrics.lyricsOutline,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onChanged: lyrics.setLyricsOutline,
        ),
      ),
    ],
  ];
}

/// -1 表示自定义。
Future<void> _selectColor(
  BuildContext context,
  int v,
  String title,
  int current,
  void Function(int) set,
) async {
  if (v < 0) {
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!context.mounted) return;
    final picked = await showColorPicker(
      context,
      title: title,
      initial: current,
    );
    if (picked != null) set(picked);
  } else {
    set(v);
  }
}

class _FloatingLyricsSection extends StatefulWidget {
  const _FloatingLyricsSection(this.frame);

  final _Frame frame;

  @override
  State<_FloatingLyricsSection> createState() => _FloatingLyricsSectionState();
}

class _FloatingLyricsSectionState extends State<_FloatingLyricsSection> {
  final _menus = _LyricsMenus();

  /// 悬浮歌词要的“显示在其他应用上层”权限，从系统设置回来时重新查。
  bool? _canOverlay;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _checkOverlay();
    _lifecycle = AppLifecycleListener(onResume: _checkOverlay);
  }

  Future<void> _checkOverlay() async {
    final can = await _overlay.invokeMethod<bool>('canOverlay') ?? false;
    if (mounted) setState(() => _canOverlay = can);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final lyrics = context.watch<LyricsWindowSettings>();
    return _Group(
      widget.frame,
      rows: _lyricsRows(context, l, _menus, lyrics, canOverlay: _canOverlay),
    );
  }
}
