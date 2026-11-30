import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';

class AuthFailure implements Exception {
  const AuthFailure(this.code, [this.status = 0]);
  final String code;
  final int status;

  bool get invalidSession => status == 401 || status == 403 || status == 409;
  String get message => switch (code) {
    'not_configured' => 'Chưa cấu hình máy chủ Tân Đô.',
    'email_not_verified' => 'Vui lòng xác thực email bằng mã OTP.',
    'unauthorized' || 'auth_rejected' => 'Thông tin không hợp lệ hoặc phiên đã hết hạn.',
    'wrong_role' || 'forbidden' => 'Tài khoản không có quyền sử dụng ứng dụng này.',
    'account_unavailable' || 'account_conflict' => 'Tài khoản không khả dụng. Liên hệ quản trị.',
    'try_later' => 'Thao tác quá nhiều. Hãy thử lại sau.',
    'invalid_field' || 'invalid_email' || 'invalid_otp' => 'Kiểm tra lại thông tin nhập.',
    'storage' => 'Không thể truy cập bộ nhớ bảo mật. Hãy thử lại.',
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
  TandoAuthApi({String origin = const String.fromEnvironment('TANDO_API_ORIGIN')})
      : _origin = parseOrigin(origin);
  final Uri? _origin;

  static Uri? parseOrigin(String value) {
    final syntax = RegExp(r'^https://[A-Za-z0-9.-]+(?::443)?/?
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') || uri.port != 443) {
      return null;
    }
    final labels = uri.host.split('.');
    final label = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?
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
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      return await (() async {
        final req = await client.openUrl(method, origin.replace(path: path));
        req.followRedirects = false;
        req.headers.set('X-Tando-Client', 'android');
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(body));
        }
        final res = await req.close();
        final bytes = <int>[];
        await for (final chunk in res) {
          if (bytes.length + chunk.length > 256 * 1024) {
            throw const AuthFailure('invalid_response');
          }
          bytes.addAll(chunk);
        }
        final dynamic decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! Map<String, dynamic>) throw const AuthFailure('invalid_response');
        if (res.statusCode < 200 || res.statusCode >= 300) {
          final error = decoded['error'];
          throw AuthFailure(error is String ? error : 'auth_rejected', res.statusCode);
        }
        final signed = res.headers.value('x-tando-session');
        if (signed != null && !validSessionToken(signed)) {
          throw const AuthFailure('invalid_response');
        }
        return AuthReply(decoded, token: signed);
      })().timeout(const Duration(seconds: 20));
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure('unavailable');
    } finally {
      client.close(force: true);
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

  @override
  Future<void> clear() => _channel.invokeMethod<void>('clear');
}
);
    if (syntax.firstMatch(value)?.group(0) != value) return null;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') || uri.port != 443) {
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
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      return await (() async {
        final req = await client.openUrl(method, origin.replace(path: path));
        req.followRedirects = false;
        req.headers.set('X-Tando-Client', 'android');
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(body));
        }
        final res = await req.close();
        final bytes = <int>[];
        await for (final chunk in res) {
          if (bytes.length + chunk.length > 256 * 1024) {
            throw const AuthFailure('invalid_response');
          }
          bytes.addAll(chunk);
        }
        final dynamic decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! Map<String, dynamic>) throw const AuthFailure('invalid_response');
        if (res.statusCode < 200 || res.statusCode >= 300) {
          final error = decoded['error'];
          throw AuthFailure(error is String ? error : 'auth_rejected', res.statusCode);
        }
        final signed = res.headers.value('x-tando-session');
        if (signed != null && !validSessionToken(signed)) {
          throw const AuthFailure('invalid_response');
        }
        return AuthReply(decoded, token: signed);
      })().timeout(const Duration(seconds: 20));
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure('unavailable');
    } finally {
      client.close(force: true);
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

  @override
  Future<void> clear() => _channel.invokeMethod<void>('clear');
}
, caseSensitive: false);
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
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      return await (() async {
        final req = await client.openUrl(method, origin.replace(path: path));
        req.followRedirects = false;
        req.headers.set('X-Tando-Client', 'android');
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(body));
        }
        final res = await req.close();
        final bytes = <int>[];
        await for (final chunk in res) {
          if (bytes.length + chunk.length > 256 * 1024) {
            throw const AuthFailure('invalid_response');
          }
          bytes.addAll(chunk);
        }
        final dynamic decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! Map<String, dynamic>) throw const AuthFailure('invalid_response');
        if (res.statusCode < 200 || res.statusCode >= 300) {
          final error = decoded['error'];
          throw AuthFailure(error is String ? error : 'auth_rejected', res.statusCode);
        }
        final signed = res.headers.value('x-tando-session');
        if (signed != null && !validSessionToken(signed)) {
          throw const AuthFailure('invalid_response');
        }
        return AuthReply(decoded, token: signed);
      })().timeout(const Duration(seconds: 20));
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure('unavailable');
    } finally {
      client.close(force: true);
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

  @override
  Future<void> clear() => _channel.invokeMethod<void>('clear');
}
);
    if (syntax.firstMatch(value)?.group(0) != value) return null;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') || uri.port != 443) {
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
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      return await (() async {
        final req = await client.openUrl(method, origin.replace(path: path));
        req.followRedirects = false;
        req.headers.set('X-Tando-Client', 'android');
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(body));
        }
        final res = await req.close();
        final bytes = <int>[];
        await for (final chunk in res) {
          if (bytes.length + chunk.length > 256 * 1024) {
            throw const AuthFailure('invalid_response');
          }
          bytes.addAll(chunk);
        }
        final dynamic decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! Map<String, dynamic>) throw const AuthFailure('invalid_response');
        if (res.statusCode < 200 || res.statusCode >= 300) {
          final error = decoded['error'];
          throw AuthFailure(error is String ? error : 'auth_rejected', res.statusCode);
        }
        final signed = res.headers.value('x-tando-session');
        if (signed != null && !validSessionToken(signed)) {
          throw const AuthFailure('invalid_response');
        }
        return AuthReply(decoded, token: signed);
      })().timeout(const Duration(seconds: 20));
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure('unavailable');
    } finally {
      client.close(force: true);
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

  @override
  Future<void> clear() => _channel.invokeMethod<void>('clear');
}
