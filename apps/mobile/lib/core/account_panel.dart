import 'package:flutter/material.dart';
import 'auth_api.dart';

class AccountPanel extends StatefulWidget {
  const AccountPanel({super.key, required this.account, required this.token,
    required this.api, required this.logout, required this.sessionError});
  final AuthAccount account;
  final String token;
  final AuthApi api;
  final VoidCallback logout;
  final ValueChanged<AuthFailure> sessionError;

  @override
  State<AccountPanel> createState() => _AccountPanelState();
}

class _AccountPanelState extends State<AccountPanel> {
  final _name = TextEditingController();
  final _store = TextEditingController();
  final _phone = TextEditingController();
  final _label = TextEditingController();
  final _recipient = TextEditingController();
  final _addressPhone = TextEditingController();
  final _address = TextEditingController();
  List<Map<String, dynamic>> _addresses = [];
  String? _editing;
  String? _message;
  bool _busy = true;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _store, _phone, _label, _recipient, _addressPhone, _address]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<AuthReply> _call(String path, {String method = 'GET', Map<String, Object?>? body}) =>
      widget.api.call('/api/v1/me/$path', method: method, body: body, token: widget.token);

  void _handle(Object error) {
    if (!mounted) return;
    _message = authMessage(error);
    if (error is AuthFailure && error.invalidSession) widget.sessionError(error);
  }

  Future<void> _read() async {
    final profile = (await _call('profile')).data['profile'];
    final addresses = (await _call('addresses')).data['addresses'];
    if (profile is! Map || profile['name'] is! String || addresses is! List ||
        addresses.any((a) => a is! Map<String, dynamic> ||
          a['id'] is! String || !RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(a['id'] as String) ||
          ['label', 'recipient', 'phone', 'address'].any((key) => a[key] is! String))) {
      throw const AuthFailure('invalid_response');
    }
    if (!mounted) return;
    _name.text = profile['name'] as String;
    _store.text = profile['storeName'] is String ? profile['storeName'] as String : '';
    _phone.text = profile['phone'] is String ? profile['phone'] as String : '';
    _addresses = addresses.cast<Map<String, dynamic>>();
    _loaded = true;
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() { _busy = true; _message = null; });
    try {
      await _read();
    } catch (error) {
      _handle(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _mutate(Future<void> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      await action();
      await _read();
      if (mounted) _message = 'Đã lưu thay đổi.';
    } catch (error) {
      _handle(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _edit(Map<String, dynamic>? item) {
    setState(() {
      _editing = item?['id'] as String? ?? '';
      _label.text = item?['label'] as String? ?? '';
      _recipient.text = item?['recipient'] as String? ?? '';
      _addressPhone.text = item?['phone'] as String? ?? '';
      _address.text = item?['address'] as String? ?? '';
    });
  }

  Widget _field(TextEditingController controller, String label, int max, {TextInputType? keyboard}) =>
      Padding(padding: const EdgeInsets.only(bottom: 8), child: TextField(
        controller: controller, enabled: !_busy, maxLength: max, keyboardType: keyboard,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      ));

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(widget.account.email, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      OutlinedButton(onPressed: widget.logout, child: const Text('Đăng xuất')),
      if (_busy) const LinearProgressIndicator(),
      if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_message!)),
      if (!_loaded) TextButton(onPressed: _busy ? null : _load, child: const Text('Tải lại hồ sơ')),
      if (_loaded) ...[
        const SizedBox(height: 12),
        Text('Hồ sơ khách hàng', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        _field(_name, 'Tên khách hàng', 120),
        _field(_store, 'Tên cửa hàng', 120),
        _field(_phone, 'Số điện thoại', 32, keyboard: TextInputType.phone),
        FilledButton(onPressed: _busy ? null : () {
          if (_name.text.trim().isEmpty) {
            setState(() => _message = 'Vui lòng nhập tên khách hàng.');
            return;
          }
          _mutate(() async {
            await _call('profile', method: 'PATCH', body: {
              'name': _name.text.trim(), 'storeName': _store.text.trim(), 'phone': _phone.text.trim(),
            });
          });
        }, child: const Text('Lưu hồ sơ')),
        const Divider(height: 32),
        Text('Địa chỉ giao hàng', style: Theme.of(context).textTheme.titleLarge),
        if (_addresses.isEmpty) const Text('Chưa có địa chỉ.'),
        for (final item in _addresses) ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(item['label'] as String),
          subtitle: Text([item['recipient'], item['phone'], item['address']].join(' · ')),
          trailing: Wrap(children: [
            IconButton(tooltip: 'Sửa địa chỉ', onPressed: _busy ? null : () => _edit(item),
                icon: const Icon(Icons.edit_outlined)),
            IconButton(tooltip: 'Xóa địa chỉ', onPressed: _busy ? null : () async {
              final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
                title: const Text('Xóa địa chỉ này?'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xóa')),
                ],
              ));
              if (!mounted || confirmed != true) return;
              await _mutate(() async {
                await _call('addresses/' + (item['id'] as String), method: 'DELETE');
                if (mounted && _editing == item['id']) _editing = null;
              });
            }, icon: const Icon(Icons.delete_outline)),
          ]),
        ),
        if (_editing == null)
          OutlinedButton(onPressed: _busy ? null : () => _edit(null), child: const Text('Thêm địa chỉ'))
        else ...[
          const SizedBox(height: 8),
          _field(_label, 'Tên địa chỉ', 80),
          _field(_recipient, 'Người nhận', 120),
          _field(_addressPhone, 'Điện thoại người nhận', 32, keyboard: TextInputType.phone),
          _field(_address, 'Địa chỉ đầy đủ', 500),
          FilledButton(onPressed: _busy ? null : () {
            final id = _editing!;
            if ([_label, _recipient, _addressPhone, _address].any((c) => c.text.trim().isEmpty)) {
              setState(() => _message = 'Vui lòng nhập đủ thông tin địa chỉ.');
              return;
            }
            _mutate(() async {
              await _call(id.isEmpty ? 'addresses' : 'addresses/$id',
                  method: id.isEmpty ? 'POST' : 'PUT', body: {
                    'label': _label.text.trim(), 'recipient': _recipient.text.trim(),
                    'phone': _addressPhone.text.trim(), 'address': _address.text.trim(),
                  });
              if (mounted) _editing = null;
            });
          }, child: const Text('Lưu địa chỉ')),
          TextButton(onPressed: _busy ? null : () => setState(() => _editing = null),
              child: const Text('Hủy sửa')),
        ],
      ],
    ],
  );
}
