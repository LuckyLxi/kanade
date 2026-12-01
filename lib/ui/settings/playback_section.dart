part of 'settings_page.dart';

/// 切歌淡入淡出的档位（秒），0 表示关闭。
const _fades = [0, 1, 2, 3, 5];

String _fadeText(AppLocalizations l, int seconds) =>
    seconds == 0 ? l.songFadeOff : l.songFadeSeconds('$seconds');

class _PlaybackSection extends StatefulWidget {
  const _PlaybackSection(this.frame);

  final _Frame frame;

  @override
  State<_PlaybackSection> createState() => _PlaybackSectionState();
}

class _PlaybackSectionState extends State<_PlaybackSection> {
  final _qualityMenu = GlobalKey<GlassDropdownState<Quality>>();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final defaultQuality = context.select<PlayerController, Quality>(
      (p) => p.defaultQuality,
    );
    final fade = context.select<PlayerController, int>((p) => p.fade.inSeconds);
    final floatOutput = context.select<PlayerController, bool>(
      (p) => p.floatOutput,
    );
    final normalizeVolume = context.select<PlayerController, bool>(
      (p) => p.normalizeVolume,
    );
    final smartShuffle = context.select<PlayerController, bool>(
      (p) => p.smartShuffle,
    );
    final recommendInLiked = context.select<PlayerController, bool>(
      (p) => p.recommendInLiked,
    );
    final eqEnabled = context.select<PlayerController, bool>(
      (p) => p.eqEnabled,
    );
    return _Group(
      widget.frame,
      rows: [
        _Item(
          icon: Icons.high_quality_outlined,
          title: l.defaultQuality,
          hint: l.defaultQualityHint,
          value: GlassDropdown<Quality>(
            key: _qualityMenu,
            title: l.defaultQuality,
            values: selectableQualities,
            selected: defaultQuality,
            label: (q) => qualityLabel(l, q),
            onSelected: context.read<PlayerController>().setDefaultQuality,
            child: _Value(qualityLabel(l, defaultQuality)),
          ),
          onTap: () => _qualityMenu.currentState?.open(),
        ),
        _SegmentedItem(
          icon: Icons.graphic_eq,
          title: l.songFade,
          hint: l.songFadeHint,
          segments: [
            for (final s in _fades)
              _Segment(
                selected: s == fade,
                onTap: () => context.read<PlayerController>().setFade(
                  Duration(seconds: s),
                ),
                child: Text(_fadeText(l, s)),
              ),
          ],
        ),
        _Item(
          icon: Icons.shuffle_rounded,
          title: l.smartShuffle,
          hint: l.smartShuffleHint,
          onTap: () =>
              context.read<PlayerController>().setSmartShuffle(!smartShuffle),
          trailing: Switch(
            value: smartShuffle,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: context.read<PlayerController>().setSmartShuffle,
          ),
        ),
        _Item(
          icon: Icons.auto_awesome_outlined,
          title: l.recommendInLiked,
          hint: l.recommendInLikedHint,
          onTap: () => context.read<PlayerController>().setRecommendInLiked(
            !recommendInLiked,
          ),
          trailing: Switch(
            value: recommendInLiked,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: context.read<PlayerController>().setRecommendInLiked,
          ),
        ),
        _Item(
          icon: Icons.volume_up_outlined,
          title: l.normalizeVolume,
          hint: l.normalizeVolumeHint,
          onTap: () => context.read<PlayerController>().setNormalizeVolume(
            !normalizeVolume,
          ),
          trailing: Switch(
            value: normalizeVolume,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: context.read<PlayerController>().setNormalizeVolume,
          ),
        ),
        _Item(
          icon: Icons.tune_rounded,
          title: l.equalizer,
          hint: l.equalizerHint,
          value: _Value(eqEnabled ? l.equalizerOn : l.equalizerOff),
          onTap: () => Navigator.of(context).push(EqualizerPage.route()),
        ),
        if (Platform.isAndroid)
          _Item(
            icon: Icons.equalizer_rounded,
            title: l.floatOutput,
            hint: l.floatOutputHint,
            onTap: () =>
                context.read<PlayerController>().setFloatOutput(!floatOutput),
            trailing: Switch(
              value: floatOutput,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: context.read<PlayerController>().setFloatOutput,
            ),
          ),
      ],
    );
  }
}
