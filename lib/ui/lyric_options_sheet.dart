import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../settings/lyric_settings.dart';
import 'sheet.dart';

/// 播放页「更多」里的歌词设置，和设置页里的是同一份。
Future<void> showLyricOptions(BuildContext context) => showKanadeSheet<void>(
  context: context,
  builder: (sheet) {
    final l = AppLocalizations.of(sheet);
    final s = sheet.watch<LyricSettings>();
    final scheme = Theme.of(sheet).colorScheme;
    Widget toggle(bool value, ValueChanged<bool> onChanged) => Switch(
      value: value,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onChanged: onChanged,
    );
    Widget slider({
      required IconData icon,
      required String title,
      required String value,
      required Widget slider,
    }) => Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Column(
        children: [
          Row(
            children: [
              Icon(icon, size: 22, color: scheme.onSurfaceVariant),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          Padding(padding: const EdgeInsets.only(left: 36), child: slider),
        ],
      ),
    );
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetHeader(title: l.lyricOptions),
          SheetGroup(
            children: [
              SheetRow(
                leading: const Icon(Icons.lyrics_outlined),
                title: l.lyricWordByWord,
                subtitle: l.lyricWordByWordHint,
                trailing: toggle(s.wordByWord, s.setWordByWord),
                onTap: () => s.setWordByWord(!s.wordByWord),
              ),
              SheetRow(
                leading: const Icon(Icons.abc_rounded),
                title: l.lyricRomaji,
                subtitle: l.lyricRomajiHint,
                trailing: toggle(s.romaji, s.setRomaji),
                onTap: () => s.setRomaji(!s.romaji),
              ),
              SheetRow(
                leading: const Icon(Icons.translate_rounded),
                title: l.lyricTranslation,
                subtitle: l.lyricTranslationHint,
                trailing: toggle(s.translation, s.setTranslation),
                onTap: () => s.setTranslation(!s.translation),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SheetGroup(
            children: [
              slider(
                icon: Icons.format_size_rounded,
                title: l.lyricFontSize,
                value: '${s.fontSize}',
                slider: LyricFontSizeSlider(s),
              ),
              slider(
                icon: Icons.format_bold_rounded,
                title: l.lyricFontWeight,
                value: '${s.fontWeight}',
                slider: LyricFontWeightSlider(s),
              ),
              SheetRow(
                leading: Icon(
                  s.centered
                      ? Icons.format_align_center_rounded
                      : Icons.format_align_left_rounded,
                ),
                title: l.lyricAlign,
                trailing: LyricAlignToggle(s),
              ),
              SheetRow(
                leading: const Icon(Icons.blur_on_rounded),
                title: l.lyricBlur,
                subtitle: l.lyricBlurHint,
                trailing: toggle(s.blur, s.setBlur),
                onTap: () => s.setBlur(!s.blur),
              ),
              SheetRow(
                leading: const Icon(Icons.waves_rounded),
                title: l.lyricStagger,
                subtitle: l.lyricStaggerHint,
                trailing: toggle(s.stagger, s.setStagger),
                onTap: () => s.setStagger(!s.stagger),
              ),
            ],
          ),
        ],
      ),
    );
  },
);

class LyricFontSizeSlider extends StatelessWidget {
  const LyricFontSizeSlider(this.settings, {super.key});

  final LyricSettings settings;

  @override
  Widget build(BuildContext context) => _LyricSlider(
    value: settings.fontSize.toDouble(),
    min: LyricSettings.minFontSize.toDouble(),
    max: LyricSettings.maxFontSize.toDouble(),
    divisions: LyricSettings.maxFontSize - LyricSettings.minFontSize,
    semantics: (v) => '${v.round()}',
    onChanged: (v) => settings.setFontSize(v.round()),
  );
}

class LyricFontWeightSlider extends StatelessWidget {
  const LyricFontWeightSlider(this.settings, {super.key});

  final LyricSettings settings;

  @override
  Widget build(BuildContext context) => _LyricSlider(
    value: settings.fontWeight.toDouble(),
    min: LyricSettings.minFontWeight.toDouble(),
    max: LyricSettings.maxFontWeight.toDouble(),
    divisions:
        (LyricSettings.maxFontWeight - LyricSettings.minFontWeight) ~/ 100,
    semantics: (v) => '${v.round()}',
    onChanged: (v) => settings.setFontWeight((v / 100).round() * 100),
  );
}

class _LyricSlider extends StatelessWidget {
  const _LyricSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.semantics,
    required this.onChanged,
  });

  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double) semantics;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => SliderTheme(
    data: SliderTheme.of(context).copyWith(
      trackHeight: 4,
      overlayShape: SliderComponentShape.noOverlay,
      tickMarkShape: SliderTickMarkShape.noTickMark,
    ),
    child: Slider(
      value: value,
      min: min,
      max: max,
      divisions: divisions,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      semanticFormatterCallback: semantics,
      onChanged: onChanged,
    ),
  );
}

/// 左对齐 / 居中两个图标按钮。
class LyricAlignToggle extends StatelessWidget {
  const LyricAlignToggle(this.settings, {super.key});

  final LyricSettings settings;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    Widget option(bool centered, IconData icon, String tooltip) {
      final selected = settings.centered == centered;
      return Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: selected ? null : () => settings.setCentered(centered),
          child: Tooltip(
            message: tooltip,
            child: SizedBox(
              width: 40,
              height: 32,
              child: Icon(
                icon,
                size: 19,
                color: selected
                    ? scheme.onSecondaryContainer
                    : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          option(false, Icons.format_align_left_rounded, l.alignLeft),
          option(true, Icons.format_align_center_rounded, l.alignCenter),
        ],
      ),
    );
  }
}
