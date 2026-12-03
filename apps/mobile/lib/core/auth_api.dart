import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;

part 'session_read_cache.dart';

class AuthFailure implements Exception {
  const AuthFailure(this.code, [this.status = 0, this.renewedToken]);
  final String code;
  final int status;

  // Only explicit authentication/account failures end the authenticated session.
  // Business permission errors (403), outages, rate limits and malformed replies do not.
  final String? renewedToken;
  bool get invalidSession => (status == 401 && code == 'unauthorized') ||
      (status == 403 && const {'wrong_role', 'account_unavailable', 'email_not_verified'}.contains(code)) ||
      (status == 409 && code == 'account_conflict');
  String get message => switch (code) {
    'not_configured' => 'Chưa cấu hình máy chủ Tân Đô.',
    'email_not_verified' => 'Vui lòng xác thực email bằng mã OTP.',
    'unauthorized' || 'auth_rejected' => 'Thông tin không hợp lệ hoặc phiên đã hết hạn.',
    'wrong_role' || 'forbidden' => 'Tài khoản không có quyền sử dụng ứng dụng này.',
    'account_unavailable' || 'account_conflict' => 'Tài khoản không khả dụng. Liên hệ quản trị.',
    'email_in_use' => 'Email đã thuộc tài khoản hoặc hồ sơ khác.',
    'activation_expired' => 'Yêu cầu kích hoạt đã hết hạn. Liên hệ quản trị để mở lại.',
    'customer_already_linked' => 'Khách đã có tài khoản. Tải lại hồ sơ.',
    'customer_changed' || 'customer_conflict' => 'Hồ sơ đã thay đổi hoặc yêu cầu bị trùng. Tải lại dữ liệu.',
    'direct_sales_not_ready' => 'Chưa sẵn sàng bán hàng trực tiếp. Vui lòng thử lại.',
    'try_later' => 'Thao tác quá nhiều. Hãy thử lại sau.',
    'invalid_field' || 'invalid_email' || 'invalid_otp' || 'invalid_coordinates' ||
      'invalid_sku' || 'invalid_group' || 'invalid_variants' || 'invalid_image' => 'Kiểm tra lại thông tin nhập.',
    'duplicate_group' => 'Tên danh mục đã tồn tại. Vui lòng chọn tên khác.',
    'duplicate_sku' || 'duplicate_variant' => 'Mã sản phẩm hoặc mã phân loại bị trùng.',
    'invalid_phone' => 'Nhập số điện thoại Việt Nam hợp lệ hoặc để trống.',
    'price_import_invalid' => 'Có mã không tìm thấy hoặc bị trùng. Chưa cập nhật giá.',
    'price_import_changed' => 'Dữ liệu giá đã thay đổi. Chọn lại file để kiểm tra.',
    'sku_immutable' || 'variant_identity_immutable' || 'disable_variant_instead' =>
      'Không đổi mã hoặc tên phân loại đã lưu. Hãy ngừng bán và tạo phân loại mới.',
    'image_unavailable' => 'Không thể tải hoặc kiểm tra ảnh. Hãy thử lại.',
    'cart_changed' => 'Giỏ hàng đã thay đổi. Vui lòng tải lại giỏ.',
    'cart_empty' => 'Giỏ hàng đang trống.',
    'cart_limit' || 'duplicate_cart_item' => 'Giỏ hàng vượt giới hạn số lượng hoặc số mặt hàng.',
    'product_unavailable' => 'Có sản phẩm hoặc phân loại đã ngừng bán. Hãy cập nhật giỏ.',
    'order_price_changed' => 'Giá đã thay đổi. Hãy cập nhật giá và xác nhận lại.',
    'order_conflict' => 'Yêu cầu khác với thao tác đã lưu. Hãy kiểm tra đơn.',
    'order_changed' => 'Đơn đã thay đổi. Tải lại chi tiết trước khi xử lý.',
    'order_locked' || 'invalid_order_status' => 'Đơn không còn ở trạng thái cho phép thao tác này.',
    'invalid_order_item' || 'legacy_order' => 'Không thể sửa mặt hàng không có thông tin phân loại hợp lệ.',
    'device_conflict' => 'Thiết bị đang có đăng ký khác. Kiểm tra lại quyền thông báo.',
    'address_required' => 'Vui lòng chọn địa chỉ giao hàng hợp lệ.',
    'invoice_required' => 'Vui lòng bổ sung tên đơn vị và địa chỉ xuất hóa đơn.',
    'not_found' => 'Không tìm thấy dữ liệu hoặc sản phẩm đã ngừng bán.',
    'storage' => 'Không thể truy cập bộ nhớ bảo mật. Hãy thử lại.',
    'session_check' => 'Chưa xác nhận được phiên. Vui lòng thử lại.',
    'session_changed' => 'Phiên đã thay đổi. Vui lòng thử lại thao tác.',
    'data_changed' => 'Dữ liệu vừa thay đổi. Vui lòng tải lại.',
    'catalog_search_limit' => 'Danh mục quá lớn để tìm nhanh. Vui lòng tải lại hoặc chọn danh mục.',
    _ => 'Không thể kết nối hoặc xử lý yêu cầu. Hãy thử lại.',
  };
}

String authMessage(Object error) =>
    error is AuthFailure ? error.message : const AuthFailure('storage').message;

bool validSessionToken(String token) => token.isNotEmpty && token.length <= 2048 &&
    RegExp(r'^[A-Za-z0-9._~%+=/-]+$').hasMatch(token);

class AuthReply {
  const AuthReply(this.data, {this.token});
  final Map<String, dynamic> data;
  final String? token;
}

class AuthAccount {
  const AuthAccount({required this.id, required this.email, required this.role});
  final String id;
  final String email;
  final String role;

  factory AuthAccount.fromReply(AuthReply reply) {
    final user = reply.data['user'];
    if (user is! Map || user['id'] is! String || user['email'] is! String ||
        !['ADMIN', 'CUSTOMER'].contains(user['role'])) {
      throw const AuthFailure('invalid_response');
    }
    return AuthAccount(id: user['id'] as String, email: user['email'] as String,
        role: user['role'] as String);
  }
}

abstract interface class AuthApi {
  Future<AuthReply> call(String path, {String method = 'GET',
      Map<String, Object?>? body, String? token});
}

/// Android HTTP client. No redirects, no credential logging, no fallback host.
class TandoAuthApi implements AuthApi {
  TandoAuthApi({String origin = const String.fromEnvironment('TANDO_API_ORIGIN'),
    HttpClient Function()? clientFactory})
      : _origin = parseOrigin(origin), _clientFactory = clientFactory ?? HttpClient.new;
  final Uri? _origin;
  final HttpClient Function() _clientFactory;
  HttpClient? _client;
  bool _closed = false;

  void close() {
    _closed = true;
    _client?.close(force: true);
    _client = null;
  }

  static Uri? parseOrigin(String value) {
    final syntax = RegExp(r'^https://[A-Za-z0-9.-]+(?::443)?/?$');
    if (syntax.firstMatch(value)?.group(0) != value) return null;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') || uri.port != 443) {
      return null;
    }
    final labels = uri.host.split('.');
    final label = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$', caseSensitive: false);
    if (uri.host.length > 253 || labels.length < 2 ||
        labels.any((part) => !label.hasMatch(part)) ||
        !RegExp(r'^[a-z]', caseSensitive: false).hasMatch(labels.last) ||
        InternetAddress.tryParse(uri.host) != null) {
      return null;
    }
    return Uri(scheme: 'https', host: uri.host);
  }

  @override
  Future<AuthReply> call(String path, {String method = 'GET',
      Map<String, Object?>? body, String? token}) async {
    final origin = _origin;
    if (origin == null) throw const AuthFailure('not_configured');
    if (!path.startsWith('/api/v1/') || path.contains('?') ||
        path.contains('#') || path.contains('..')) {
      throw const AuthFailure('invalid_response');
    }
    if (token != null && !validSessionToken(token)) {
      throw const AuthFailure('unauthorized', 401);
    }
    if (_closed) throw const AuthFailure('unavailable');
    // Two bounded homepage snapshots can exceed the ordinary 256 KiB cap.
    final homeAdmin = path == '/api/v1/admin/settings/home' ||
        path == '/api/v1/admin/settings/home/publish' || path == '/api/v1/admin/settings/home/unpublish';
    final maxResponseBytes = homeAdmin ? 1100 * 1024 : path == '/api/v1/me/home' ? 768 * 1024 : 256 * 1024;
    // Publish may validate 100 images in sequential batches of eight (8s each).
    final deadline = path == '/api/v1/admin/settings/home/publish' && method == 'POST'
        ? const Duration(seconds: 120) : const Duration(seconds: 20);
    final client = _client ??= (_clientFactory()..connectionTimeout = const Duration(seconds: 10));
    HttpClientRequest? request;
    StreamIterator<List<int>>? reader;
    bool cancelled = false;
    try {
      return await (() async {
        final req = await client.openUrl(method, origin.replace(path: path));
        request = req;
        if (cancelled) {
          req.abort();
          throw const AuthFailure('unavailable');
        }
        req.followRedirects = false;
        req.headers.set('X-Tando-Client', 'android');
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(body));
        }
        final res = await req.close();
        final stream = StreamIterator<List<int>>(res);
        if (cancelled) {
          await stream.cancel();
          throw const AuthFailure('unavailable');
        }
        reader = stream;
        final bytes = <int>[];
        while (await stream.moveNext()) {
          final chunk = stream.current;
          if (bytes.length + chunk.length > maxResponseBytes) {
            throw const AuthFailure('invalid_response');
          }
          bytes.addAll(chunk);
        }
        final dynamic decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! Map<String, dynamic>) throw const AuthFailure('invalid_response');
        final signed = res.headers.value('x-tando-session');
        if (signed != null && !validSessionToken(signed)) {
          throw const AuthFailure('invalid_response');
        }
        if (res.statusCode < 200 || res.statusCode >= 300) {
          final error = decoded['error'];
          throw AuthFailure(error is String ? error : 'auth_rejected', res.statusCode,
            res.statusCode == 401 || res.statusCode == 403 ? null : signed);
        }
        return AuthReply(decoded, token: signed);
      })().timeout(deadline, onTimeout: () {
        cancelled = true;
        request?.abort();
        throw const AuthFailure('unavailable');
      });
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure('unavailable');
    } finally {
      // Cancel only this response. Keep the shared pool for the next request.
      cancelled = true;
      final stream = reader;
      if (stream != null) unawaited(stream.cancel().catchError((Object _) {}));
    }
  }
}

abstract interface class SessionStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> clear();
}

class AndroidSessionStore implements SessionStore {
  static const _channel = MethodChannel('vn.tando/auth_session');

  @override
  Future<String?> read() async {
    final token = await _channel.invokeMethod<String>('read');
    if (token != null && !validSessionToken(token)) throw const AuthFailure('storage');
    return token;
  }

  @override
  Future<void> write(String token) async {
    if (!validSessionToken(token)) throw const AuthFailure('storage');
    await _channel.invokeMethod<void>('write', token);
  }

  Future<void> rotate(String expected, String token) async {
    if (!validSessionToken(expected) || !validSessionToken(token)) throw const AuthFailure('storage');
    await _channel.invokeMethod<void>('rotate', {'expected': expected, 'token': token});
  }

  @override
  Future<void> clear() => _channel.invokeMethod<void>('clear');
}

// Keep the existing Android login generation during renewal, but never permit
// a stale response to replace a different secure-store credential.
Future<void> rotateSession(SessionStore store, String expected, String token) async {
  if (!validSessionToken(token)) throw const AuthFailure('storage');
  if (store is AndroidSessionStore) {
    await store.rotate(expected, token);
  } else {
    if (await store.read() != expected) throw const AuthFailure('storage');
    await store.write(token);
  }
}

/// One scope per confirmed login. Widgets may hold the original handle across
/// navigation, dialogs and renewal; only this scope supplies the live credential.
/// No auth cache, no automatic replay of a business mutation.
class SessionManager implements AuthApi {
  SessionManager(this.transport, this.store, this.handle,
    {required this.onInvalid, required this.onStorageFailure, Duration Function()? cacheClock})
      : _token = handle, _reads = _SessionReadCache(cacheClock);
  final AuthApi transport;
  final SessionStore store;
  final String handle;
  final void Function(AuthFailure) onInvalid;
  final void Function() onStorageFailure;
  final _SessionReadCache _reads;
  // RAM-only badge for this validated login; no optimistic count or polling.
  final _cartQuantity = ValueNotifier<int?>(null);
  int? _cartQuantityRevision;
  ValueListenable<int?> get cartQuantity => _cartQuantity;
  bool get cartQuantityCurrent => _cartQuantity.value != null &&
      _cartQuantityRevision == readRevision(ReadDomain.cart);

  void _observeCart(String path, AuthReply reply) {
    if (_closed || invalidated ||
        (path != '/api/v1/me/cart' &&
          !RegExp(r'^/api/v1/me/orders/[A-Za-z0-9_-]{1,100}/reorder$').hasMatch(path))) {
      return;
    }
    final cart = reply.data['cart'];
    if (cart is! Map) return;
    final lines = cart['lines'];
    if (lines is! List || lines.length > 40) return;
    var quantity = 0;
    for (final line in lines) {
      if (line is! Map) return;
      final n = line['quantity'];
      if (n is! int || n < 1 || n > 999) return;
      quantity += n;
    }
    _cartQuantityRevision = readRevision(ReadDomain.cart);
    _cartQuantity.value = quantity;
  }
  Stream<Set<ReadDomain>> get readChanges => _reads.changes.stream;
  int readRevision(ReadDomain domain) => _reads.revisions[domain] ?? 0;
  Duration get readTime => _reads.clock();
  int readExpiryRevision(ReadDomain domain) => _reads.expiryRevision(domain);
  void invalidateReads(Set<ReadDomain> domains, {bool notify = true}) {
    if (!_closed && !invalidated) {
      _reads.invalidate(domains, notify: notify);
      if (domains.contains(ReadDomain.cart)) _cartQuantity.value = null;
    }
  }
  String _token;
  String get currentToken => _token;
  bool _closed = false;
  bool _blocked = false;
  AuthFailure? _rejection;
  bool get invalidated => _rejection != null;
  Completer<bool>? _ready;
  Future<void> _writes = Future<void>.value();
  final _inFlight = <Completer<void>>{};
  // Only distinct, not-yet-adopted credentials. These are memory-only sign-out
  // candidates, never an alternative credential for a business request.
  final _cleanupRenewals = <String>{};
  bool _signOutRequested = false;

  void _observeRenewal(String used, String? next) {
    if (next != null && next != used && next != _token &&
        validSessionToken(next) && (!_closed || _signOutRequested)) {
      _cleanupRenewals.add(next);
    }
  }

  void pause() {
    if (_closed || invalidated) return;
    _blocked = true;
    _ready ??= Completer<bool>();
  }

  void allow() {
    if (_closed || invalidated) return;
    _blocked = false;
    _ready?.complete(true);
    _ready = null;
  }

  void lock() {
    _blocked = true;
    _ready?.complete(false);
    _ready = null;
  }

  void _reject(AuthFailure error) {
    if (_closed || invalidated) return;
    _rejection = error;
    _reads.clear();
    _cartQuantity.value = null;
    lock();
    onInvalid(error);
  }

  Future<void> close({bool forSignOut = false}) async {
    if (forSignOut) _signOutRequested = true;
    _closed = true;
    _reads.clear();
    _cartQuantity.value = null;
    unawaited(_reads.changes.close());
    lock();
    // A native write already in progress must finish before clearing storage.
    // Network requests do not delay the local clear.
    await _writes;
  }

  /// Call after closing the scope and clearing local storage. All dispatched
  /// transports have their own deadlines (API 20s, homepage publish 120s, image upload 45s).
  /// No request can start after close; no late credential can reach storage.
  Future<List<String>> drainSignOutTokens() async {
    if (!_closed || !_signOutRequested) throw StateError('Scope is not signing out');
    await Future.wait(_inFlight.map((pending) => pending.future).toList());
    final tokens = <String>{..._cleanupRenewals.toList().reversed, _token}.toList();
    _cleanupRenewals.clear();
    return tokens;
  }

  Future<String> credential(String? token) async {
    if (_closed || token != handle) throw const AuthFailure('session_changed');
    final ready = _ready;
    if (ready != null && !await ready.future.timeout(const Duration(seconds: 20), onTimeout: () => false)) {
      throw const AuthFailure('session_check');
    }
    await _writes;
    if (_closed) throw const AuthFailure('session_changed');
    if (_blocked) throw const AuthFailure('session_check');
    return _token;
  }

  Future<void> _renew(String used, String? next) async {
    if (next == null || next == used || _closed || invalidated) return;
    final operation = _writes.then((_) async {
      if (_closed || invalidated || _token != used) return;
      try {
        await rotateSession(store, used, next);
        _token = next;
        _cleanupRenewals.remove(next);
      } catch (_) {
        lock();
        if (!_closed) onStorageFailure();
        throw const AuthFailure('storage');
      }
    });
    _writes = operation.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    await operation;
  }

  Future<AuthReply> request(String? token, Future<AuthReply> Function(String) send) async {
    final used = await credential(token);
    if (_closed) throw const AuthFailure('session_changed');
    if (_blocked) throw const AuthFailure('session_check');
    final pending = Completer<void>();
    _inFlight.add(pending);
    try {
      final reply = await send(used);
      _observeRenewal(used, reply.token);
      if (_closed || invalidated) throw const AuthFailure('session_changed');
      await _renew(used, reply.token);
      if (_closed || invalidated) throw const AuthFailure('session_changed');
      return reply;
    } on AuthFailure catch (error) {
      if (!error.invalidSession && error.status != 401 && error.status != 403) {
        _observeRenewal(used, error.renewedToken);
      }
      if (_closed) throw const AuthFailure('session_changed');
      // A late rejection from a superseded credential cannot wipe its successor.
      if (error.invalidSession) {
        await _writes;
        if (_closed || used != _token) throw const AuthFailure('session_changed');
        _reject(error);
      } else {
        await _renew(used, error.renewedToken);
      }
      rethrow;
    } finally {
      _inFlight.remove(pending);
      pending.complete();
    }
  }

  Future<AuthAccount> validate(String path, AuthAccount expected) async {
    await _writes;
    if (_closed) throw const AuthFailure('session_changed');
    final rejection = _rejection;
    if (rejection != null) throw rejection;
    final used = _token;
    if (await store.read() != used) throw const AuthFailure('storage');
    if (_closed) throw const AuthFailure('session_changed');
    final pending = Completer<void>();
    _inFlight.add(pending);
    try {
      final reply = await transport.call(path, token: used);
      _observeRenewal(used, reply.token);
      if (_closed) throw const AuthFailure('session_changed');
      final account = AuthAccount.fromReply(reply);
      if (account.role != expected.role) throw const AuthFailure('wrong_role', 403);
      if (account.id != expected.id) throw const AuthFailure('unauthorized', 401);
      await _renew(used, reply.token);
      if (_closed) throw const AuthFailure('session_changed');
      final lateRejection = _rejection;
      if (lateRejection != null) throw lateRejection;
      return account;
    } on AuthFailure catch (error) {
      if (!error.invalidSession && error.status != 401 && error.status != 403) {
        _observeRenewal(used, error.renewedToken);
      }
      await _writes;
      if (_closed || used != _token) throw const AuthFailure('session_changed');
      // Generic role error compatibility is limited to the session endpoint.
      final failure = error.status == 403 && error.code == 'forbidden'
          ? const AuthFailure('wrong_role', 403) : error;
      if (failure.invalidSession) _reject(failure);
      throw failure;
    } finally {
      _inFlight.remove(pending);
      pending.complete();
    }
  }

  @override
  Future<AuthReply> call(String path, {String method = 'GET',
      Map<String, Object?>? body, String? token}) async {
    final policy = _readPolicy(path, method, body);
    Future<AuthReply> send() => request(token, (used) =>
        transport.call(path, method: method, body: body, token: used));
    if (policy != null) {
      // A cache hit must not bypass the existing session barrier, including
      // storage rotation and foreground revalidation. Never key on a bearer.
      await credential(token);
      if (invalidated) throw const AuthFailure('session_changed');
      for (var attempt = 0; attempt < 3; attempt++) {
        final revision = readRevision(policy.$1);
        final reply = await _reads.read(policy, path, method, body, send);
        await credential(token);
        if (invalidated) throw const AuthFailure('session_changed');
        if (readRevision(policy.$1) == revision) {
          if (policy.$1 == ReadDomain.cart) _observeCart(path, reply);
          return reply;
        }
      }
      throw const AuthFailure('data_changed');
    }
    final domains = _writeDomains(path, method, body);
    if (domains.isEmpty) return send();
    await credential(token);
    if (invalidated) throw const AuthFailure('session_changed');
    final write = _reads.beginWrite(domains);
    final cartRevision = domains.contains(ReadDomain.cart) ? readRevision(ReadDomain.cart) : null;
    // The previous quantity is no longer confirmed once a cart write starts.
    // Do not notify readChanges at beginWrite or issue a second GET here.
    if (cartRevision != null) _cartQuantity.value = null;
    AuthReply? result;
    try {
      final reply = await send();
      result = reply;
      return reply;
    } finally {
      // Overlapping writes can commit in a different order from their replies.
      // Let the existing invalidation reconcile the count in that case.
      final unchanged = cartRevision != null && readRevision(ReadDomain.cart) == cartRevision;
      _reads.endWrite(domains, write);
      if (unchanged && !_reads.hasWrites(ReadDomain.cart) && result != null) {
        _observeCart(path, result);
      }
      // Hide the previous count when a write has left the cart uncertain.
      // A failed reconciliation must not leave an outdated number visible.
      if (cartRevision != null && !cartQuantityCurrent) {
        _cartQuantity.value = null;
      }
    }
  }
}

bool supportsNativeAuth(AuthApi api) => api is TandoAuthApi ||
    (api is SessionManager && api.transport is TandoAuthApi);
