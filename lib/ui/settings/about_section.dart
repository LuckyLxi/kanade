part of 'settings_page.dart';

class _AboutSection extends StatefulWidget {
  const _AboutSection(this.frame);

  final _Frame frame;

  @override
  State<_AboutSection> createState() => _AboutSectionState();
}

class _AboutSectionState extends State<_AboutSection> {
  String? _version;
  var _checking = false;
  UpdateCheckResult? _checked;
  var _preview = AppUpdate.preview;
  var _mirror = AppUpdate.mirror;

  @override
  void initState() {
    super.initState();
    AppUpdate.currentVersion().then((v) {
      if (mounted) setState(() => _version = v);
    });
  }

  Future<void> _checkUpdate() async {
    if (_checking) return;
    setState(() => _checking = true);
    final result = await checkForUpdate(context, manual: true);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _checked = result;
    });
    if (result == UpdateCheckResult.failed) {
      showToast(
        context,
        AppLocalizations.of(context).updateCheckFailed,
        kind: ToastKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return _Group(
      widget.frame,
      rows: [
        _Item(
          icon: Icons.system_update_alt_rounded,
          title: l.checkUpdate,
          hint: _version == null ? null : l.currentVersion("v$_version"),
          value: _Value(
            _checking
                ? l.updateChecking
                : _checked == UpdateCheckResult.upToDate
                ? l.upToDate
                : "",
          ),
          onTap: _checkUpdate,
        ),
        _Item(
          icon: Icons.science_outlined,
          title: l.updatePreview,
          hint: l.updatePreviewHint,
          onTap: () => setState(() => AppUpdate.preview = _preview = !_preview),
          trailing: Switch(
            value: _preview,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: (v) => setState(() => AppUpdate.preview = _preview = v),
          ),
        ),
        _Item(
          icon: Icons.public,
          title: l.updateMirror,
          hint: l.updateMirrorHint,
          onTap: () => setState(() => AppUpdate.mirror = _mirror = !_mirror),
          trailing: Switch(
            value: _mirror,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: (v) => setState(() => AppUpdate.mirror = _mirror = v),
          ),
        ),
      ],
    );
  }
}
