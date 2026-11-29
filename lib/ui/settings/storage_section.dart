part of 'settings_page.dart';

/// 歌曲缓存上限的预设档位（MB），0 表示关闭。
const _limits = [0, 512, 1024, 2048, 4096, 8192];

String _limitText(AppLocalizations l, int mb) => switch (mb) {
  0 => l.audioCacheOff,
  _ when mb % 1024 == 0 => '${mb ~/ 1024} GB',
  _ => '$mb MB',
};

class _StorageSection extends StatefulWidget {
  const _StorageSection(this.frame);

  final _Frame frame;

  @override
  State<_StorageSection> createState() => _StorageSectionState();
}

class _StorageSectionState extends State<_StorageSection> {
  int _limitMb = api.getAudioCacheLimitMb();
  int? _audioSize;
  int? _apiSize;
  final _limitMenu = GlobalKey<GlassDropdownState<int>>();

  @override
  void initState() {
    super.initState();
    _loadSizes();
  }

  Future<void> _loadSizes() async {
    final audio = await context.read<PlayerController>().audioCacheInfo();
    final other = await api.getApiCacheSize();
    if (!mounted) return;
    setState(() {
      _audioSize = audio.bytes;
      _limitMb = audio.limitMb;
      _apiSize = other;
    });
  }

  /// -1 表示自定义。
  Future<void> _selectLimit(int v) async {
    final player = context.read<PlayerController>();
    int? mb = v;
    if (v < 0) {
      // 等菜单缩回去再弹输入框
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (!mounted) return;
      mb = await _customLimit();
    }
    if (mb == null) return;
    await player.setAudioCacheLimit(mb);
    if (!mounted) return;
    await _loadSizes();
  }

  Future<int?> _customLimit() {
    final l = AppLocalizations.of(context);
    final controller = TextEditingController(
      text: _limitMb > 0 ? '$_limitMb' : '',
    );
    return showKanadeDialog<int>(
      context,
      builder: (context) {
        void submit() =>
            Navigator.of(context).pop(int.tryParse(controller.text));
        return KanadeDialog(
          icon: Icons.sd_storage_outlined,
          title: l.audioCacheCustomTitle,
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: kanadeFieldDecoration(
              context,
              suffix: l.audioCacheCustomUnit,
            ),
            onSubmitted: (_) => submit(),
          ),
          actions: [
            KanadeDialogAction(label: l.ok, primary: true, onPressed: submit),
            KanadeDialogAction(
              label: l.cancel,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        );
      },
    ).whenComplete(controller.dispose);
  }

  Future<void> _clearAudio() async {
    final l = AppLocalizations.of(context);
    final player = context.read<PlayerController>();
    if (!await _confirm(
      context,
      l.clearAudioCacheConfirm,
      l.clear,
      icon: Icons.music_off_outlined,
    )) {
      return;
    }
    await player.clearAudioCache();
    if (!mounted) return;
    await _loadSizes();
    if (mounted) showToast(context, l.cacheCleared, kind: ToastKind.success);
  }

  Future<void> _clearApi() async {
    final l = AppLocalizations.of(context);
    if (!await _confirm(
      context,
      l.clearApiCacheConfirm,
      l.clear,
      icon: Icons.cleaning_services_outlined,
    )) {
      return;
    }
    await api.clearCache();
    await _loadSizes();
    if (mounted) showToast(context, l.cacheCleared, kind: ToastKind.success);
  }

  Widget _storage(AppLocalizations l, ColorScheme scheme) {
    final size = _audioSize;
    final muted = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                size == null ? '…' : formatBytes(size),
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _limitMb == 0
                    ? l.audioCacheDisabled
                    : l.audioCacheOfLimit(_limitText(l, _limitMb)),
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: size == null || _limitMb == 0
                ? 0
                : (size / (_limitMb * 1024 * 1024)).clamp(0, 1),
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
            backgroundColor: scheme.surfaceContainerHighest,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${l.audioCacheSize} · ${l.audioCacheLimitHint}',
                  style: muted,
                ),
              ),
              const SizedBox(width: 12),
              _ClearButton(
                onPressed: size == null || size == 0 ? null : _clearAudio,
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return _Group(
      widget.frame,
      rows: [
        _storage(l, scheme),
        _Item(
          icon: Icons.tune,
          title: l.audioCacheLimit,
          value: GlassDropdown<int>(
            key: _limitMenu,
            title: l.audioCacheLimit,
            values: const [..._limits, -1],
            selected: _limits.contains(_limitMb) ? _limitMb : -1,
            label: (mb) => mb < 0
                ? '${l.audioCacheCustom}${_limits.contains(_limitMb) ? '' : ' (${_limitText(l, _limitMb)})'}'
                : _limitText(l, mb),
            onSelected: _selectLimit,
            child: _Value(_limitText(l, _limitMb)),
          ),
          onTap: () => _limitMenu.currentState?.open(),
        ),
        _Item(
          icon: Icons.dataset_outlined,
          title: l.apiCacheSize,
          hint:
              '${l.apiCacheSizeHint} · ${_apiSize == null ? '…' : formatBytes(_apiSize!)}',
          trailing: _ClearButton(
            onPressed: _apiSize == null || _apiSize == 0 ? null : _clearApi,
          ),
        ),
      ],
    );
  }
}
