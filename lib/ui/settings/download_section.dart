part of 'settings_page.dart';

class _DownloadSection extends StatefulWidget {
  const _DownloadSection(this.frame);

  final _Frame frame;

  @override
  State<_DownloadSection> createState() => _DownloadSectionState();
}

class _DownloadSectionState extends State<_DownloadSection> {
  var _restoring = false;

  Future<void> _pickDownloadDir() async {
    final downloads = context.read<DownloadController>();
    final dir = await getDirectoryPath(initialDirectory: downloads.dir);
    if (dir == null || !mounted) return;
    downloads.setDir(dir);
  }

  Future<void> _restoreDownloads() async {
    if (_restoring) return;
    final l = AppLocalizations.of(context);
    final downloads = context.read<DownloadController>();
    setState(() => _restoring = true);
    try {
      final n = await downloads.restore();
      if (!mounted) return;
      if (n == null) {
        showToast(context, l.restoreDownloadsDenied);
        return;
      }
      n == 0
          ? showToast(context, l.restoreDownloadsNone)
          : showToast(
              context,
              l.restoreDownloadsDone(n),
              kind: ToastKind.success,
            );
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          l.actionFailed(errorText(l, e)),
          kind: ToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final downloads = context.watch<DownloadController>();
    return _Group(
      widget.frame,
      rows: [
        _Item(
          icon: Icons.folder_outlined,
          title: l.downloadDir,
          hint: Platform.isAndroid ? l.downloadDirAndroid : downloads.dir,
          onTap: Platform.isAndroid ? null : _pickDownloadDir,
        ),
        _SegmentedItem(
          icon: Icons.downloading_rounded,
          title: l.downloadConcurrency,
          segments: [
            for (var n = 1; n <= 5; n++)
              _Segment(
                selected: n == downloads.concurrency,
                onTap: () => downloads.setConcurrency(n),
                child: Text(l.downloadConcurrencyValue(n)),
              ),
          ],
        ),
        _SegmentedItem(
          icon: Icons.lyrics_outlined,
          title: l.downloadLyrics,
          hint: downloads.embedLyrics
              ? l.downloadLyricsEmbedHint
              : l.downloadLyricsLrcHint,
          segments: [
            _Segment(
              selected: !downloads.embedLyrics,
              onTap: () => downloads.setEmbedLyrics(false),
              child: Text(l.downloadLyricsLrc),
            ),
            _Segment(
              selected: downloads.embedLyrics,
              onTap: () => downloads.setEmbedLyrics(true),
              child: Text(l.downloadLyricsEmbed),
            ),
          ],
        ),
        if (Platform.isAndroid)
          _Item(
            icon: Icons.wifi_rounded,
            title: l.downloadWifiOnly,
            hint: l.downloadWifiOnlyHint,
            onTap: () => downloads.setWifiOnly(!downloads.wifiOnly),
            trailing: Switch(
              value: downloads.wifiOnly,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: downloads.setWifiOnly,
            ),
          ),
        _Item(
          icon: Icons.restore_rounded,
          title: l.restoreDownloads,
          hint: l.restoreDownloadsHint,
          onTap: _restoring ? null : _restoreDownloads,
        ),
      ],
    );
  }
}
