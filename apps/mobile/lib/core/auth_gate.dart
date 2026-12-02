import 'package:flutter/material.dart';
import 'auth_api.dart';
import 'ui_feedback.dart';
import 'brand_logo.dart';
import 'notification_panel.dart';

typedef AuthenticatedBuilder = Widget Function(
  AuthAccount account, String token, AuthApi api, VoidCallback logout,
  ValueChanged<AuthFailure> sessionError,
);

enum _Mode { login, signup, verify, forgot, reset }

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.admin, required this.api,
    required this.store, required this.builder, this.checkUpdate, this.updatePanel});

  final bool admin;
  final AuthApi api;
  final SessionStore store;
  final AuthenticatedBuilder builder;
  final VoidCallback? checkUpdate;
  final Widget? updatePanel;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _otp = TextEditingController();
  final _form = GlobalKey<FormState>();
  _Mode _mode = _Mode.login;
  AuthAccount? _account;
  String? _token;
  String? _message;
  bool _busy = true;
  bool _locked = false;
  bool _mustClear = false;
  bool _revalidating = false;
  bool _resumeRejected = false;
  OverlayEntry? _resumeOverlay;

  String get _role => widget.admin ? 'ADMIN' : 'CUSTOMER';
  String get _title => widget.admin ? 'Tân Đô Sales' : 'Tân Đô Order';
  String get _sessionPath => widget.admin ? '/api/v1/admin/session' : '/api/v1/me';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _removeResumeOverlay();
    _email.dispose();
    _password.dispose();
    _name.dispose();
    _otp.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy && _account != null) {
      _revalidateResume();
    }
  }

  void _removeResumeOverlay() {
    final overlay = _resumeOverlay;
    _resumeOverlay = null;
    if (overlay != null) { overlay.remove(); overlay.dispose(); }
  }
  void _closeDialogs() => Navigator.maybeOf(context, rootNavigator: true)?.popUntil((route) => route.isFirst);

  // Revalidate exactly as on startup, but keep in-memory form state mounted
  // behind a blank blocking screen (e.g. Android's location permission dialog).
  Future<void> _revalidateResume() async {
    final account = _account;
    final token = _token;
    if (!mounted || _busy || account == null || token == null) return;
    setState(() { _busy = true; _revalidating = true; _resumeRejected = false; });
    // Cover root dialog routes as well as the authenticated shell during revalidation.
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay != null) {
      final entry = OverlayEntry(opaque: true, builder: (_) => const Positioned.fill(
        child: Material(child: Center(child: CircularProgressIndicator())),
      ));
      _resumeOverlay = entry;
      overlay.insert(entry);
    }
    try {
      if (await widget.store.read() != token) throw const AuthFailure('unauthorized', 401);
      final confirmed = await _validate(token);
      if (confirmed.id != account.id || _resumeRejected) {
        throw const AuthFailure('unauthorized', 401);
      }
      if (mounted) _account = confirmed;
    } catch (error) {
      if (!mounted) return;
      _closeDialogs();
      _account = null;
      _locked = true;
      _message = authMessage(error);
      if (error is AuthFailure && error.invalidSession) {
        try { await _wipe(); _locked = false; } catch (_) { _message = const AuthFailure('storage').message; }
      }
    } finally {
      _removeResumeOverlay();
      if (mounted) setState(() { _busy = false; _revalidating = false; });
    }
  }

  Future<AuthAccount> _validate(String token) async {
    final account = AuthAccount.fromReply(await widget.api.call(_sessionPath, token: token));
    if (account.role != _role) throw const AuthFailure('wrong_role', 403);
    return account;
  }

  Future<void> _revoke(String? token) async {
    if (token == null) return;
    try {
      await widget.api.call('/api/v1/auth/logout', method: 'POST', body: {}, token: token);
    } catch (_) {
      // Local access must end even when upstream revocation is unavailable.
    }
  }

  Future<void> _wipe() async {
    final tokenForDeviceRevocation = _token;
    _account = null;
    _token = null;
    _mustClear = true;
    final token = tokenForDeviceRevocation;
    await widget.store.clear();
    if (token != null && widget.api is TandoAuthApi) await PushDevice.revoke(widget.api, token);
    _mustClear = false;
  }

  Future<void> _restore() async {
    if (!mounted) return;
    setState(() {
      _busy = true;
      _account = null;
      _locked = true;
      _message = null;
    });
    try {
      if (_mustClear) await _wipe();
      final token = await widget.store.read();
      if (token != null) {
        _token = token;
        try {
          final account = await _validate(token);
          if (mounted) _account = account;
        } on AuthFailure catch (error) {
          if (!error.invalidSession) rethrow;
          await _wipe();
          _message = error.message;
        }
      }
      _locked = false;
    } catch (error) {
      _message = authMessage(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout({String? message}) async {
    if (_busy || !mounted) return;
    _closeDialogs();
    final token = _token;
    setState(() {
      _busy = true;
      _locked = true;
      _account = null;
      _password.clear();
      _otp.clear();
      _mode = _Mode.login;
      _message = message;
    });
    try {
      await _wipe();
      _locked = false;
    } catch (error) {
      _message = authMessage(error);
    } finally {
      await _revoke(token);
      if (mounted) setState(() => _busy = false);
    }
  }

  void _switch(_Mode mode, {String? message}) {
    if (!mounted) return;
    setState(() {
      _mode = mode;
      _message = null;
      _password.clear();
      _otp.clear();
    });
    if (message != null) {
      tandoToast(context, message);
    }
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final email = _email.text.trim();
    final password = _password.text;
    final otp = _otp.text.trim();
    final name = _name.text.trim();
    final mode = _mode;
    setState(() { _busy = true; _message = null; });
    String? candidate;
    try {
      switch (mode) {
        case _Mode.login:
          final reply = await widget.api.call('/api/v1/auth/login', method: 'POST',
              body: {'email': email, 'password': password});
          candidate = reply.token;
          if (candidate == null || !validSessionToken(candidate)) {
            throw const AuthFailure('invalid_response');
          }
          final account = AuthAccount.fromReply(reply);
          if (account.role != _role) throw const AuthFailure('wrong_role', 403);
          final confirmed = await _validate(candidate);
          if (confirmed.id != account.id) throw const AuthFailure('invalid_response');
          try {
            await widget.store.write(candidate);
          } catch (_) {
            await _wipe();
            throw const AuthFailure('storage');
          }
          if (mounted) {
            _token = candidate;
            _account = confirmed;
            _password.clear();
          }
          candidate = null;
        case _Mode.signup:
          if (widget.admin) throw const AuthFailure('wrong_role', 403);
          await widget.api.call('/api/v1/auth/signup', method: 'POST',
              body: {'email': email, 'password': password, 'name': name});
          _switch(_Mode.verify, message: 'Kiểm tra email để nhận mã OTP.');
        case _Mode.verify:
          await widget.api.call('/api/v1/auth/verify-email', method: 'POST',
              body: {'email': email, 'otp': otp});
          _switch(_Mode.login, message: 'Email đã được xác thực. Mời đăng nhập.');
        case _Mode.forgot:
          await widget.api.call('/api/v1/auth/forgot-password', method: 'POST', body: {'email': email});
          _switch(_Mode.reset, message: 'Nếu tài khoản hợp lệ, mã đặt lại đã được gửi.');
        case _Mode.reset:
          await widget.api.call('/api/v1/auth/reset-password', method: 'POST',
              body: {'email': email, 'otp': otp, 'password': password});
          _switch(_Mode.login, message: 'Đã đặt lại mật khẩu. Mời đăng nhập.');
      }
    } catch (error) {
      await _revoke(candidate);
      if (!mounted) return;
      if (_mustClear) _locked = true;
      if (mode == _Mode.login && error is AuthFailure && error.code == 'email_not_verified') {
        _switch(_Mode.verify, message: error.message);
      } else {
        if (_locked || (error is AuthFailure && error.code == 'wrong_role')) {
          _message = authMessage(error);
        } else {
          tandoToast(context, authMessage(error), error: true);
        }
        _password.clear();
        _otp.clear();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _input(TextEditingController controller, String label, {
    bool secret = false, TextInputType? keyboard, String? Function(String?)? validator,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      enabled: !_busy,
      obscureText: secret,
      autocorrect: !secret,
      enableSuggestions: !secret,
      keyboardType: keyboard,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      validator: validator ?? (v) => v == null || v.trim().isEmpty ? 'Vui lòng nhập thông tin' : null,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final account = _account;
    final token = _token;
    if ((!_busy || _revalidating) && !_locked && account != null && token != null) {
      return Stack(fit: StackFit.expand, children: [
        Offstage(offstage: _revalidating, child: widget.builder(account, token, widget.api, () => _logout(), (error) {
          if (error.invalidSession) {
            if (_revalidating) {
              _resumeRejected = true;
            } else {
              _logout(message: error.message);
            }
          }
        })),
        if (_revalidating) const Scaffold(body: Center(child: CircularProgressIndicator())),
      ]);
    }
    final mode = _mode;
    final title = switch (mode) {
      _Mode.login => 'Đăng nhập',
      _Mode.signup => 'Đăng ký',
      _Mode.verify => 'Xác thực email',
      _Mode.forgot => 'Quên mật khẩu',
      _Mode.reset => 'Đặt lại mật khẩu',
    };
    return Scaffold(
      appBar: AppBar(title: Text(_title), actions: [
        if (widget.checkUpdate != null)
          IconButton(tooltip: 'Kiểm tra cập nhật', onPressed: widget.checkUpdate,
              icon: const Icon(Icons.system_update_outlined)),
      ]),
      body: SafeArea(child: Center(child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ?widget.updatePanel,
            Center(child: TandoBrandLogo(admin: widget.admin, size: 64)),
            const SizedBox(height: 12),
            Text(_locked ? 'Kiểm tra phiên đăng nhập' : title,
                style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (_message != null) ...[
              Text(_message!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
            ],
            if (_busy) const LinearProgressIndicator(),
            if (_locked) ...[
              FilledButton(onPressed: _busy ? null : _restore, child: const Text('Thử lại')),
              TextButton(onPressed: _busy ? null : () => _logout(),
                  child: const Text('Xóa phiên trên thiết bị')),
            ] else Form(key: _form, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (widget.admin) const Padding(padding: EdgeInsets.only(bottom: 12),
                child: Text('Chỉ dành cho tài khoản quản trị đã được cấp quyền.')),
              if (mode == _Mode.signup) _input(_name, 'Họ và tên'),
              _input(_email, 'Email', keyboard: TextInputType.emailAddress, validator: (v) =>
                  v != null && RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v.trim())
                  ? null : 'Email không hợp lệ'),
              if (mode == _Mode.verify || mode == _Mode.reset)
                _input(_otp, 'Mã OTP (6 số)', keyboard: TextInputType.number,
                    validator: (v) => v != null && RegExp(r'^\d{6}$').hasMatch(v.trim()) ? null : 'Nhập mã 6 số'),
              if (mode == _Mode.login || mode == _Mode.signup || mode == _Mode.reset)
                _input(_password, 'Mật khẩu', secret: true, validator: (v) =>
                  v != null && v.length >= (mode == _Mode.login ? 1 : 8) && v.length <= 128
                  ? null : 'Kiểm tra độ dài mật khẩu'),
              FilledButton(onPressed: _busy ? null : _submit, child: Text(title)),
              if (mode == _Mode.verify)
                TextButton(onPressed: _busy ? null : () async {
                  // Resending does not require the OTP to have arrived already.
                  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_email.text.trim())) {
                    tandoToast(context, 'Email không hợp lệ', error: true);
                    return;
                  }
                  setState(() { _busy = true; _message = null; });
                  try {
                    await widget.api.call('/api/v1/auth/resend-verification', method: 'POST',
                        body: {'email': _email.text.trim()});
                    if (context.mounted) {
                      tandoToast(context, 'Nếu tài khoản hợp lệ, mã xác thực đã được gửi.');
                    }
                  } catch (error) {
                    if (context.mounted) {
                      tandoToast(context, authMessage(error), error: true);
                    }
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                }, child: const Text('Gửi lại mã OTP')),
              if (mode == _Mode.login) ...[
                if (!widget.admin)
                  TextButton(onPressed: _busy ? null : () => _switch(_Mode.signup), child: const Text('Tạo tài khoản')),
                TextButton(onPressed: _busy ? null : () => _switch(_Mode.verify), child: const Text('Xác thực email bằng OTP')),
                TextButton(onPressed: _busy ? null : () => _switch(_Mode.forgot), child: const Text('Quên mật khẩu?')),
              ] else TextButton(onPressed: _busy ? null : () => _switch(_Mode.login), child: const Text('Về đăng nhập')),
            ])),
          ]),
        ),
      ))),
    );
  }
}
