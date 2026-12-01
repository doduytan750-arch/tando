import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'auth_api.dart';

class AccountPanel extends StatefulWidget {
  const AccountPanel({super.key, required this.account, required this.token,
    required this.api, required this.logout, required this.sessionError, this.checkUpdate});
  final AuthAccount account;
  final String token;
  final AuthApi api;
  final VoidCallback logout;
  final VoidCallback? checkUpdate;
  final ValueChanged<AuthFailure> sessionError;

  @override
  State<AccountPanel> createState() => _AccountPanelState();
}

class _AccountPanelState extends State<AccountPanel> {
  final _name = TextEditingController();
  final _store = TextEditingController();
  final _phone = TextEditingController();
  final _legalName = TextEditingController();
  final _taxCode = TextEditingController();
  final _billingAddress = TextEditingController();
  final _invoiceEmail = TextEditingController();
  static const _locationChannel = MethodChannel('vn.tando/delivery_location');
  Map<String, Map<String, dynamic>> _locations = {};
  double? _latitude;
  double? _longitude;
  bool _locating = false;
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
    for (final c in [_name, _store, _phone, _legalName, _taxCode, _billingAddress, _invoiceEmail, _label, _recipient, _addressPhone, _address]) {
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
    final invoice = (await _call('invoice')).data['invoice'];
    final locations = (await _call('address-locations')).data['locations'];
    if (invoice != null && invoice is! Map || locations is! List ||
        locations.any((v) => v is! Map<String, dynamic> || v['addressId'] is! String ||
          v['latitude'] is! num || v['longitude'] is! num)) {
      throw const AuthFailure('invalid_response');
    }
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
    final billing = invoice as Map?;
    _legalName.text = billing?['legalName'] is String ? billing!['legalName'] as String : '';
    _taxCode.text = billing?['taxCode'] is String ? billing!['taxCode'] as String : '';
    _billingAddress.text = billing?['billingAddress'] is String ? billing!['billingAddress'] as String : '';
    _invoiceEmail.text = billing?['invoiceEmail'] is String ? billing!['invoiceEmail'] as String : '';
    _locations = {for (final item in locations.cast<Map<String, dynamic>>()) item['addressId'] as String: item};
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
    if (_busy || _locating) return;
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
      final location = _locations[_editing];
      _latitude = (location?['latitude'] as num?)?.toDouble();
      _longitude = (location?['longitude'] as num?)?.toDouble();
    });
  }

  Future<void> _locate() async {
    if (_locating || _busy) return;
    final editing = _editing;
    setState(() { _locating = true; _message = null; });
    try {
      final value = await _locationChannel.invokeMapMethod<String, dynamic>('current');
      final lat = value?['latitude'];
      final lng = value?['longitude'];
      if (lat is! num || lng is! num || !lat.isFinite || !lng.isFinite ||
          lat < -90 || lat > 90 || lng < -180 || lng > 180) {
        throw const FormatException('location');
      }
      if (mounted && _editing == editing) {
        setState(() { _latitude = lat.toDouble(); _longitude = lng.toDouble(); });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message =
          'Không lấy được định vị. Kiểm tra quyền vị trí, bật GPS hoặc nhập địa chỉ thủ công.');
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Widget _field(TextEditingController controller, String label, int max,
      {TextInputType? keyboard, ValueChanged<String>? onChanged}) =>
      Padding(padding: const EdgeInsets.only(bottom: 8), child: TextField(
        controller: controller, enabled: !_busy && !_locating, maxLength: max, keyboardType: keyboard,
        onChanged: onChanged,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      ));

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(widget.account.email, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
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
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Thông tin xuất hóa đơn'),
          subtitle: const Text('Tên đơn vị, mã số thuế, địa chỉ, email'),
          children: [
            _field(_legalName, 'Tên đơn vị / người mua', 200),
            _field(_taxCode, 'Mã số thuế', 32),
            _field(_billingAddress, 'Địa chỉ xuất hóa đơn', 500),
            _field(_invoiceEmail, 'Email nhận hóa đơn', 254, keyboard: TextInputType.emailAddress),
            FilledButton(onPressed: _busy ? null : () => _mutate(() async {
              await _call('invoice', method: 'PUT', body: {
                'legalName': _legalName.text.trim(), 'taxCode': _taxCode.text.trim(),
                'billingAddress': _billingAddress.text.trim(), 'invoiceEmail': _invoiceEmail.text.trim(),
              });
            }), child: const Text('Lưu thông tin hóa đơn')),
          ],
        ),
        const Divider(height: 32),
        Text('Địa chỉ giao hàng', style: Theme.of(context).textTheme.titleLarge),
        if (_addresses.isEmpty) const Text('Chưa có địa chỉ.'),
        for (final item in _addresses) ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(item['label'] as String),
          subtitle: Text([item['recipient'], item['phone'], item['address'],
            if (_locations.containsKey(item['id'])) 'Đã lưu vị trí'].join(' · ')),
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
                await _call("addresses/${item['id'] as String}", method: 'DELETE');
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
          _field(_address, 'Địa chỉ đầy đủ', 500, onChanged: (_) {
            if (_latitude != null) setState(() { _latitude = null; _longitude = null; });
          }),
          OutlinedButton.icon(
            icon: const Icon(Icons.my_location),
            onPressed: _busy || _locating ? null : _locate,
            label: Text(_locating ? 'Đang lấy vị trí…' : 'Lấy vị trí hiện tại'),
          ),
          const Text('Chỉ lưu vị trí khi anh/chị bấm Lưu địa chỉ. Không theo dõi nền.'),
          if (_latitude != null && _longitude != null) Row(children: [
            Expanded(child: Text('Vị trí: ${_latitude!.toStringAsFixed(5)}, ${_longitude!.toStringAsFixed(5)}')),
            IconButton(tooltip: 'Bỏ vị trí', onPressed: _busy || _locating ? null : () =>
              setState(() { _latitude = null; _longitude = null; }), icon: const Icon(Icons.close)),
          ]),
          FilledButton(onPressed: _busy ? null : () {
            final id = _editing!;
            if (_locating) return;
            if ([_label, _recipient, _addressPhone, _address].any((c) => c.text.trim().isEmpty)) {
              setState(() => _message = 'Vui lòng nhập đủ thông tin địa chỉ.');
              return;
            }
            _mutate(() async {
              await _call(id.isEmpty ? 'addresses' : 'addresses/$id',
                  method: id.isEmpty ? 'POST' : 'PUT', body: {
                    'label': _label.text.trim(), 'recipient': _recipient.text.trim(),
                    'phone': _addressPhone.text.trim(), 'address': _address.text.trim(),
                    'latitude': _latitude, 'longitude': _longitude,
                  });
              if (mounted) _editing = null;
            });
          }, child: const Text('Lưu địa chỉ')),
          TextButton(onPressed: _busy || _locating ? null : () => setState(() => _editing = null),
              child: const Text('Hủy sửa')),
        ],
      ],
      const Divider(height: 32),
      ListTile(leading: const Icon(Icons.system_update_outlined), title: const Text('Kiểm tra cập nhật'),
        onTap: widget.checkUpdate, enabled: widget.checkUpdate != null),
      ListTile(leading: const Icon(Icons.logout), title: const Text('Đăng xuất'), onTap: widget.logout),
    ],
  );
}
