part of 'settings_page.dart';

const _languageNames = {'zh': '简体中文', 'en': 'English'};

const _themeIcons = {
  ThemeMode.system: Icons.brightness_auto_outlined,
  ThemeMode.light: Icons.light_mode_outlined,
  ThemeMode.dark: Icons.dark_mode_outlined,
};

String _themeText(AppLocalizations l, ThemeMode m) => switch (m) {
  ThemeMode.system => l.themeSystem,
  ThemeMode.light => l.themeLight,
  ThemeMode.dark => l.themeDark,
};

class _AppearanceSection extends StatefulWidget {
  const _AppearanceSection(this.frame);

  final _Frame frame;

  @override
  State<_AppearanceSection> createState() => _AppearanceSectionState();
}

class _AppearanceSectionState extends State<_AppearanceSection> {
  final _themeIconKeys = {for (final m in ThemeMode.values) m: GlobalKey()};
  final _languageMenu = GlobalKey<GlassDropdownState<String>>();

  /// Windows runner 存的“禁用硬件加速”。
  var _softwareRendering = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) {
      context.read<DesktopSettings>().softwareRendering().then((v) {
        if (mounted) setState(() => _softwareRendering = v);
      });
    }
  }

  void _setSoftwareRendering(bool on) {
    context.read<DesktopSettings>().setSoftwareRendering(on);
    setState(() => _softwareRendering = on);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final locale = context.watch<LocaleController>().locale;
    final themeMode = context.watch<ThemeController>().mode;
    final lyric = context.watch<LyricSettings>();
    // 空字符串表示跟随系统
    final languageCodes = [
      '',
      for (final locale in AppLocalizations.supportedLocales)
        locale.languageCode,
    ];
    String languageText(String c) =>
        c.isEmpty ? l.languageSystem : _languageNames[c] ?? c;
    return _Group(
      widget.frame,
      rows: [
        _SegmentedItem(
          icon: Icons.contrast,
          title: l.theme,
          segments: [
            for (final m in ThemeMode.values)
              _Segment(
                selected: m == themeMode,
                onTap: () => ThemeModeIcon.select(
                  _themeIconKeys[m]!.currentContext!,
                  m,
                  _themeIcons[m]!,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ThemeModeIcon(
                      _themeIcons[m]!,
                      key: _themeIconKeys[m],
                      size: 17,
                      color: m == themeMode
                          ? scheme.onSecondaryContainer
                          : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        _themeText(l, m),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        _Item(
          icon: Icons.translate,
          title: l.language,
          value: GlassDropdown<String>(
            key: _languageMenu,
            title: l.language,
            values: languageCodes,
            selected: locale?.languageCode ?? '',
            label: languageText,
            onSelected: (c) => context.read<LocaleController>().setLocale(
              c.isEmpty ? null : Locale(c),
            ),
            child: _Value(languageText(locale?.languageCode ?? '')),
          ),
          onTap: () => _languageMenu.currentState?.open(),
        ),
        _Item(
          icon: Icons.lyrics_outlined,
          title: l.lyricWordByWord,
          hint: l.lyricWordByWordHint,
          onTap: () => lyric.setWordByWord(!lyric.wordByWord),
          trailing: Switch(
            value: lyric.wordByWord,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: lyric.setWordByWord,
          ),
        ),
        _Item(
          icon: Icons.abc_rounded,
          title: l.lyricRomaji,
          hint: l.lyricRomajiHint,
          onTap: () => lyric.setRomaji(!lyric.romaji),
          trailing: Switch(
            value: lyric.romaji,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: lyric.setRomaji,
          ),
        ),
        _Item(
          icon: Icons.translate_rounded,
          title: l.lyricTranslation,
          hint: l.lyricTranslationHint,
          onTap: () => lyric.setTranslation(!lyric.translation),
          trailing: Switch(
            value: lyric.translation,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: lyric.setTranslation,
          ),
        ),
        _SliderItem(
          icon: Icons.format_size_rounded,
          title: l.lyricFontSize,
          value: '${lyric.fontSize}',
          slider: LyricFontSizeSlider(lyric),
        ),
        _SliderItem(
          icon: Icons.format_bold_rounded,
          title: l.lyricFontWeight,
          value: '${lyric.fontWeight}',
          slider: LyricFontWeightSlider(lyric),
        ),
        _SegmentedItem(
          icon: lyric.centered
              ? Icons.format_align_center_rounded
              : Icons.format_align_left_rounded,
          title: l.lyricAlign,
          segments: [
            for (final (centered, text) in [
              (false, l.alignLeft),
              (true, l.alignCenter),
            ])
              _Segment(
                selected: lyric.centered == centered,
                onTap: () => lyric.setCentered(centered),
                child: Text(text),
              ),
          ],
        ),
        _Item(
          icon: Icons.blur_on_rounded,
          title: l.lyricBlur,
          hint: l.lyricBlurHint,
          onTap: () => lyric.setBlur(!lyric.blur),
          trailing: Switch(
            value: lyric.blur,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: lyric.setBlur,
          ),
        ),
        _Item(
          icon: Icons.waves_rounded,
          title: l.lyricStagger,
          hint: l.lyricStaggerHint,
          onTap: () => lyric.setStagger(!lyric.stagger),
          trailing: Switch(
            value: lyric.stagger,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: lyric.setStagger,
          ),
        ),
        if (Platform.isAndroid)
          _Item(
            icon: Icons.light_mode_outlined,
            title: l.lyricKeepScreenOn,
            hint: l.lyricKeepScreenOnHint,
            onTap: () => lyric.setKeepScreenOn(!lyric.keepScreenOn),
            trailing: Switch(
              value: lyric.keepScreenOn,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: lyric.setKeepScreenOn,
            ),
          ),
        if (Platform.isWindows)
          _Item(
            icon: Icons.memory_rounded,
            title: l.softwareRendering,
            hint: l.softwareRenderingHint,
            onTap: () => _setSoftwareRendering(!_softwareRendering),
            trailing: Switch(
              value: _softwareRendering,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: _setSoftwareRendering,
            ),
          ),
      ],
    );
  }
}
