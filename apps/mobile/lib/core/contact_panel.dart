import 'package:flutter/material.dart';
import 'auth_api.dart';
import 'retained_tabs.dart';
import 'ui_feedback.dart';

bool validContactPhone(String phone) => RegExp(r'^0[0-9]{9,10}$').hasMatch(phone);

class ContactSettings extends StatefulWidget {
  const ContactSettings({super.key, required this.api, required this.token, required this.sessionError});
  final AuthApi api;
  final String token;
  final ValueChanged<AuthFailure> sessionError;
  @override
  State<ContactSettings> createState() => _ContactSettingsState();
}
class _ContactSettingsState extends State<ContactSettings> with RetainedReads<ContactSettings> {
  @override
  AuthApi get retainedApi => widget.api;
  @override
  Set<ReadDomain> get retainedDomains => {ReadDomain.contact};
  @override
  Duration get retainedTtl => const Duration(minutes: 30);
  @override
  bool get retainedBusy => busy || (loaded && controller.text != savedValue);
  @override
  Future<void> reloadRetained() => load();

  final controller = TextEditingController();
  String savedValue='';
  bool busy = false, loaded = false;
  @override
  void initState() { super.initState(); load(); }
  @override
  void dispose() { controller.dispose(); super.dispose(); }
  Future<void> load({bool save = false}) async {
    if (busy) {
      return;
    }
    if(!save)retainedReadStarted();
    setState(() => busy = true);
    try {
      final reply = await widget.api.call('/api/v1/admin/settings/contact', token: widget.token,
        method: save ? 'PUT' : 'GET', body: save ? {'phone': controller.text.trim()} : null);
      final value = reply.data['phone'];
      if (value is! String || (value.isNotEmpty && !validContactPhone(value))) {
        throw const AuthFailure('invalid_response');
      }
      if(!save)retainedReadCheck();
      if (mounted) {
        controller.text = value;
        savedValue=value;
        if(!save)retainedReadSucceeded();
        setState(() => loaded = true);
        if (save) {
          tandoToast(context, 'Đã lưu số liên hệ.');
        }
      }
    } catch (e) {
      if (mounted) {
        tandoToast(context, authMessage(e), error: true);
        if (e is AuthFailure && e.invalidSession) {
          widget.sessionError(e);
        }
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
        retainedFinished();
      }
    }
  }
  @override
  Widget build(BuildContext context) => Card(child: Padding(
    padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Số điện thoại hỗ trợ khách hàng', style: Theme.of(context).textTheme.titleMedium),
      const Text('Dùng chung cho Gọi điện và Zalo trên app khách. Để trống nếu chưa muốn công khai số.'),
      const SizedBox(height: 8),
      TextField(controller: controller, enabled: loaded && !busy, keyboardType: TextInputType.phone,
        maxLength: 20, decoration: const InputDecoration(labelText: 'Số liên hệ', hintText: '09xxxxxxxx')),
      if (busy) const LinearProgressIndicator(),
      if (!loaded) TextButton(onPressed: busy ? null : () {refreshReads(retainedApi,retainedDomains);load();}, child: const Text('Tải lại')),
      FilledButton(onPressed: busy || !loaded ? null : () => load(save: true), child: const Text('Lưu số liên hệ')),
    ]),
  ));
}

class ContactButton extends StatefulWidget {
  const ContactButton({super.key, required this.api, required this.token, required this.sessionError});
  final AuthApi api;
  final String token;
  final ValueChanged<AuthFailure> sessionError;
  @override
  State<ContactButton> createState() => _ContactButtonState();
}
class _ContactButtonState extends State<ContactButton> {
  bool busy = false;
  Future<void> open() async {
    if (busy) {
      return;
    }
    setState(() => busy = true);
    try {
      final reply = await widget.api.call('/api/v1/me/contact', token: widget.token);
      final phone = reply.data['phone'];
      if (!mounted) {
        return;
      }
      if (phone == '') {
        tandoToast(context, 'Cửa hàng chưa thiết lập số liên hệ.');
        return;
      }
      if (phone is! String || !validContactPhone(phone)) {
        throw const AuthFailure('invalid_response');
      }
      final kind = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        titlePadding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        contentPadding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        actionsPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        title: const Text('Liên hệ Tân Đô'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(phone),
          ListTile(leading: const Icon(Icons.phone_outlined), title: const Text('Gọi điện'),
            onTap: () => Navigator.pop(ctx, 'call')),
          ListTile(leading: const Icon(Icons.chat_outlined), title: const Text('Nhắn Zalo'),
            onTap: () => Navigator.pop(ctx, 'zalo')),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đóng'))],
      ));
      if (kind != null && mounted) {
        try {
          await utilityChannel.invokeMethod<void>('contact', {'phone': phone, 'kind': kind});
        } catch (_) {
          if (mounted) {
            tandoToast(context, 'Không mở được ứng dụng liên hệ.', error: true);
          }
        }
      }
    } catch (e) {
      if (mounted) {
        tandoToast(context, authMessage(e), error: true);
        if (e is AuthFailure && e.invalidSession) {
          widget.sessionError(e);
        }
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }
  @override
  Widget build(BuildContext context) => IconButton(tooltip: 'Liên hệ', onPressed: busy ? null : open,
    icon: const Icon(Icons.phone_outlined));
}
