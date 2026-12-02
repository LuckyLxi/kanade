import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../auth/auth_controller.dart';
import '../auth/qr_login_controller.dart';
import '../l10n/l10n_ext.dart';
import '../src/rust/api/error.dart';
import '../src/rust/api/types.dart';
import 'kanade_dialog.dart';
import 'toast.dart';

class QrLoginDialog extends StatefulWidget {
  const QrLoginDialog({super.key, required this.kind});

  final LoginKind kind;

  @override
  State<QrLoginDialog> createState() => _QrLoginDialogState();
}

const _appLogin = MethodChannel('kanade/app_login');

class _QrLoginDialogState extends State<QrLoginDialog> {
  late final _login = QrLoginController(
    widget.kind,
    onSuccess: (user) {
      context.read<AuthController>().onLoggedIn(user);
      Navigator.of(context).pop();
    },
  );

  QrCode? get _qr => _login.qr;
  bool get _expired => _login.expired;
  Object? get _error => _login.error;

  @override
  void initState() {
    super.initState();
    _login.addListener(_onLoginChanged);
    _login.refresh();
  }

  void _onLoginChanged() => setState(() {});

  @override
  void dispose() {
    _login.removeListener(_onLoginChanged);
    _login.dispose();
    super.dispose();
  }

  String _status(AppLocalizations l) {
    return switch (_login.state) {
      QrLoginState.loading => l.qrLoading,
      QrLoginState.loadFailed => l.qrFailed(errorText(l, _error!)),
      QrLoginState.waiting => switch (widget.kind) {
        LoginKind.qq => l.qrScanHintQq,
        LoginKind.wechat => l.qrScanHintWechat,
        LoginKind.qqMusic => l.qrScanHintQqMusic,
      },
      QrLoginState.scanned => l.qrScanned,
      QrLoginState.expired => l.qrExpired,
      QrLoginState.refused => l.qrRefused,
      // LoginFailed 的文案本身就带“登录失败”
      QrLoginState.failed =>
        _error is ApiError_LoginFailed
            ? errorText(l, _error!)
            : l.errorLoginFailed(errorText(l, _error!)),
    };
  }

  /// 申请一张跳转专用票据交给手机 QQ（等同于用 QQ 扫了码），确认后 QQ 通过 schemacallback 切回本 App，
  /// 登录结果仍由现有的 ptqrlogin 轮询拿到。
  Future<void> _openQq() async {
    final old = _qr;
    if (old == null) return;
    final QrCode ticket;
    try {
      final prepared = await _login.prepareQqAppLogin();
      if (prepared == null) return;
      ticket = prepared;
    } catch (e) {
      if (mounted) {
        final l = AppLocalizations.of(context);
        showToast(context, l.qrFailed(errorText(l, e)), kind: ToastKind.error);
      }
      return;
    }
    if (!mounted) return;
    final target = Uri.parse(
      'wtloginmqq://ptlogin/qlogin?qrcode=${Uri.encodeComponent(ticket.url)}'
      '&schemacallback=${Uri.encodeComponent('kanade-auth://authorize/qq')}',
    );
    if (!await _launch(target, 'com.tencent.mobileqq') && mounted) {
      showToast(context, AppLocalizations.of(context).qrQqNotInstalled);
    }
  }

  /// 在 QQ 音乐内打开二维码对应的授权页（等同于用 QQ 音乐扫了码），点“登录”后轮询即可拿到 App 当前账号。
  Future<void> _openQqMusic() async {
    final url = _qr?.url ?? '';
    if (url.isEmpty) return;
    final target = Uri.parse(
      'qqmusic://qq.com/ui/openUrl?p=${Uri.encodeComponent(jsonEncode({'url': url}))}',
    );
    if (!await _launch(target, 'com.tencent.qqmusic') && mounted) {
      showToast(context, AppLocalizations.of(context).qrQqMusicNotInstalled);
    }
  }

  /// 安卓上必须指定包名打开，见 MainActivity。
  Future<bool> _launch(Uri target, String package) async {
    try {
      return defaultTargetPlatform == TargetPlatform.android
          ? await _appLogin.invokeMethod<bool>('open', {
                  'url': target.toString(),
                  'package': package,
                }) ??
                false
          : await launchUrl(target, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  Future<void> _saveImage() async {
    final qr = _qr;
    if (qr == null) return;
    final l = AppLocalizations.of(context);
    try {
      await Gal.putImageBytes(
        qr.image,
        name: 'kanade_login_${DateTime.now().millisecondsSinceEpoch}',
      );
      if (mounted) showToast(context, l.qrSavedQq, kind: ToastKind.success);
    } catch (e) {
      if (mounted) {
        showToast(context, l.qrSaveFailed('$e'), kind: ToastKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final mobile =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final ready = _qr != null && !_expired;
    final muted = TextStyle(
      fontSize: 13.5,
      height: 1.5,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return KanadeDialog(
      title: switch (widget.kind) {
        LoginKind.qq => l.loginQq,
        LoginKind.wechat => l.loginWechat,
        LoginKind.qqMusic => l.loginQqMusic,
      },
      content: Column(
        children: [
          // 白底圆角卡片，深色模式下二维码也好扫
          Container(
            width: 220,
            height: 220,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            child: _qr == null
                ? const Center(
                    child: CircularProgressIndicator(color: Colors.black54),
                  )
                : Opacity(
                    opacity: _expired ? 0.15 : 1,
                    child: Image.memory(
                      _qr!.image,
                      filterQuality: FilterQuality.none,
                      fit: BoxFit.contain,
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          Text(_status(l), textAlign: TextAlign.center, style: muted),
          // 微信拒绝识别相册里的登录码，本机没有办法完成
          if (mobile && ready && widget.kind == LoginKind.wechat) ...[
            const SizedBox(height: 8),
            Text(
              l.qrWechatSameDeviceTip,
              textAlign: TextAlign.center,
              style: muted.copyWith(fontSize: 12.5),
            ),
          ],
        ],
      ),
      actions: [
        if (_expired)
          KanadeDialogAction(
            label: l.qrRefresh,
            primary: true,
            icon: Icons.refresh_rounded,
            onPressed: _login.refresh,
          ),
        if (mobile && ready && widget.kind == LoginKind.qq) ...[
          KanadeDialogAction(
            label: l.qrOpenQq,
            primary: true,
            icon: Icons.open_in_new_rounded,
            onPressed: _openQq,
          ),
          KanadeDialogAction(
            label: l.qrSaveImage,
            icon: Icons.save_alt_rounded,
            onPressed: _saveImage,
          ),
        ],
        if (mobile && ready && widget.kind == LoginKind.qqMusic)
          KanadeDialogAction(
            label: l.qrOpenQqMusic,
            primary: true,
            icon: Icons.open_in_new_rounded,
            onPressed: _openQqMusic,
          ),
        KanadeDialogAction(
          label: l.cancel,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

class CookieLoginDialog extends StatefulWidget {
  const CookieLoginDialog({super.key});

  @override
  State<CookieLoginDialog> createState() => _CookieLoginDialogState();
}

class _CookieLoginDialogState extends State<CookieLoginDialog> {
  final _controller = TextEditingController();
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AuthController>().loginWithCookie(_controller.text);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return KanadeDialog(
      icon: Icons.cookie_outlined,
      title: l.cookieLoginTitle,
      message: l.cookieLoginHint,
      content: TextField(
        controller: _controller,
        maxLines: 4,
        style: const TextStyle(fontSize: 13),
        decoration: kanadeFieldDecoration(
          context,
          error: _error == null ? null : errorText(l, _error!),
        ),
      ),
      actions: [
        KanadeDialogAction(
          label: l.login,
          primary: true,
          onPressed: _busy ? null : _submit,
        ),
        KanadeDialogAction(
          label: l.cancel,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
