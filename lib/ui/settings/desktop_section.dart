part of 'settings_page.dart';

class _DesktopSection extends StatefulWidget {
  const _DesktopSection(this.frame);

  final _Frame frame;

  @override
  State<_DesktopSection> createState() => _DesktopSectionState();
}

class _DesktopSectionState extends State<_DesktopSection> {
  final _closeMenu = GlobalKey<GlassDropdownState<CloseAction>>();
  final _lyricsMenus = _LyricsMenus();
  var _autostart = false;

  @override
  void initState() {
    super.initState();
    context.read<DesktopSettings>().autostart().then((v) {
      if (mounted) setState(() => _autostart = v);
    });
  }

  void _setAutostart(bool on) {
    context.read<DesktopSettings>().setAutostart(on);
    setState(() => _autostart = on);
  }

  Future<void> _recordHotkey(
    DesktopSettings desktop,
    HotkeyAction action,
    String title,
  ) async {
    final fallback = DesktopSettings.defaultHotkey(action);
    final canRestore = fallback != null && desktop.hotkeys[action] != fallback;
    desktop.recording = true;
    // 返回 (null) 是清除，直接关掉弹窗是 null
    final picked = await showKanadeDialog<(Hotkey?,)>(
      context,
      builder: (context) {
        final l = AppLocalizations.of(context);
        return Focus(
          autofocus: true,
          onKeyEvent: (_, event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.escape) {
              Navigator.of(context).pop();
              return KeyEventResult.handled;
            }
            Hotkey.fromEvent(event).then((key) {
              // 换算期间可能已经按 Esc 关掉了，别把设置页也弹掉
              if (key != null &&
                  context.mounted &&
                  ModalRoute.of(context)!.isCurrent) {
                Navigator.of(context).pop((key,));
              }
            });
            return KeyEventResult.handled;
          },
          child: KanadeDialog(
            icon: Icons.keyboard_outlined,
            title: l.hotkeyRecordTitle,
            message: '$title\n${l.hotkeyRecordHint}',
            actions: [
              if (canRestore)
                KanadeDialogAction(
                  label: l.hotkeyRestoreDefault,
                  onPressed: () => Navigator.of(context).pop((fallback,)),
                ),
              KanadeDialogAction(
                label: l.hotkeyClear,
                onPressed: () => Navigator.of(context).pop((null,)),
              ),
              KanadeDialogAction(
                label: l.cancel,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        );
      },
    );
    desktop.recording = false;
    if (picked != null) desktop.setHotkey(action, picked.$1);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final desktop = context.watch<DesktopSettings>();
    final lyrics = context.watch<LyricsWindowSettings>();
    String closeText(CloseAction a) => switch (a) {
      CloseAction.ask => l.closeActionAsk,
      CloseAction.tray => l.closeToTray,
      CloseAction.exit => l.closeExit,
    };
    final error = Theme.of(context).colorScheme.error;
    return _Group(
      widget.frame,
      rows: [
        _Item(
          icon: Icons.close_rounded,
          title: l.closeAction,
          value: GlassDropdown<CloseAction>(
            key: _closeMenu,
            title: l.closeAction,
            values: CloseAction.values,
            selected: desktop.closeAction,
            label: closeText,
            onSelected: desktop.setCloseAction,
            child: _Value(closeText(desktop.closeAction)),
          ),
          onTap: () => _closeMenu.currentState?.open(),
        ),
        _Item(
          icon: Icons.power_settings_new_rounded,
          title: l.autostart,
          hint: l.autostartHint,
          onTap: () => _setAutostart(!_autostart),
          trailing: Switch(
            value: _autostart,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: _setAutostart,
          ),
        ),
        ..._lyricsRows(context, l, _lyricsMenus, lyrics),
        _Item(
          icon: Icons.keyboard_outlined,
          title: l.hotkeys,
          hint: l.hotkeysHint,
          onTap: () => desktop.setHotkeysEnabled(!desktop.hotkeysEnabled),
          trailing: Switch(
            value: desktop.hotkeysEnabled,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: desktop.setHotkeysEnabled,
          ),
        ),
        if (desktop.hotkeysEnabled)
          for (final (action, icon, title) in [
            (HotkeyAction.toggle, Icons.play_arrow_rounded, l.hotkeyToggle),
            (
              HotkeyAction.previous,
              Icons.skip_previous_rounded,
              l.previousSong,
            ),
            (HotkeyAction.next, Icons.skip_next_rounded, l.nextSong),
            (HotkeyAction.volumeUp, Icons.volume_up_rounded, l.hotkeyVolumeUp),
            (
              HotkeyAction.volumeDown,
              Icons.volume_down_rounded,
              l.hotkeyVolumeDown,
            ),
            (HotkeyAction.like, Icons.favorite_border_rounded, l.hotkeyLike),
            (HotkeyAction.window, Icons.web_asset_rounded, l.hotkeyWindow),
            (HotkeyAction.lyrics, Icons.lyrics_outlined, l.hotkeyLyrics),
          ])
            _Item(
              icon: icon,
              title: title,
              hint: desktop.taken.contains(action) ? l.hotkeyTaken : null,
              value: _Value(desktop.hotkeys[action]?.label ?? l.hotkeyNone),
              onTap: () => _recordHotkey(desktop, action, title),
              trailing: desktop.taken.contains(action)
                  ? Icon(Icons.error_outline_rounded, size: 20, color: error)
                  : null,
            ),
      ],
    );
  }
}
