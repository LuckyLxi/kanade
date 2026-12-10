part of 'settings_page.dart';

class _AccountSection extends StatelessWidget {
  const _AccountSection(this.frame);

  final _Frame frame;

  /// 退出后这一类会被移掉，先记下页面的路由，页面还在才退回去。
  Future<void> _logout(BuildContext context) async {
    final l = AppLocalizations.of(context);
    final auth = context.read<AuthController>();
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    if (!await showConfirmDialog(
      context,
      l.logoutConfirm,
      l.logout,
      icon: Icons.logout_rounded,
      danger: true,
    )) {
      return;
    }
    if (!context.mounted) return;
    await auth.logout();
    if (route == null || !route.isActive) return;
    // 上面可能又开了别的页面，只移掉设置页本身
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return _Group(
      frame,
      rows: [
        _Item(
          icon: Icons.dashboard_customize_outlined,
          title: l.foryouSettings,
          hint: l.foryouSettingsHint,
          onTap: () => Navigator.of(context).push(ForyouSettingsPage.route()),
        ),
        _Item(
          icon: Icons.heart_broken_outlined,
          title: l.dislikeList,
          hint: l.dislikeListHint,
          onTap: () => Navigator.of(context).push(DislikePage.route()),
        ),
      ],
      after: _Card(
        children: [
          InkWell(
            onTap: () => _logout(context),
            child: SizedBox(
              height: 52,
              child: Center(
                child: Text(
                  l.logout,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: scheme.error,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
