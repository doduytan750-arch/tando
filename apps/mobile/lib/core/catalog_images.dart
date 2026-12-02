import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'auth_api.dart';

class CatalogImages {
  static const origin = 'https://tando-catalog-images.tando-release-vn.workers.dev';
  static final _key = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.jpg$');
  static const _channel = MethodChannel('vn.tando/catalog_image');
  static bool valid(Object? key) => key is String && _key.firstMatch(key)?.group(0) == key;

  static Future<String?> pickAndUpload(AuthApi api, String token) async {
    if (!validSessionToken(token)) throw const AuthFailure('unauthorized', 401);
    final bytes = await _channel.invokeMethod<Object>('pick');
    if (bytes == null) return null;
    if (bytes is! List<int> || bytes.length < 4 || bytes.length > 2 * 1024 * 1024) {
      throw const AuthFailure('invalid_image');
    }
    // Resolve the current credential AFTER the native picker returns (and after
    // any pending foreground validation), not the token captured by the dialog.
    final reply = api is SessionManager
      ? await api.request(token, (actual) => _upload(actual, bytes))
      : await _upload(token, bytes);
    final key = reply.data['imageKey'];
    if (!valid(key)) throw const AuthFailure('invalid_image');
    return key as String;
  }

  static Future<AuthReply> _upload(String token, List<int> bytes) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      return await (() async {
        final request = await client.postUrl(Uri.parse('$origin/v1/images'));
        request.followRedirects = false;
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        request.headers.contentType = ContentType('image', 'jpeg');
        request.contentLength = bytes.length;
        request.add(bytes);
        final response = await request.close();
        final data = <int>[];
        await for (final chunk in response) {
          if (data.length + chunk.length > 16384) throw const AuthFailure('invalid_response');
          data.addAll(chunk);
        }
        final decoded = jsonDecode(utf8.decode(data));
        final renewed = response.headers.value('x-tando-session');
        if (renewed != null && !validSessionToken(renewed)) throw const AuthFailure('invalid_response');
        if (response.statusCode != 201) {
          final code = decoded is Map ? decoded['error'] : null;
          throw AuthFailure(code is String ? code : 'image_unavailable', response.statusCode,
            response.statusCode == 401 || response.statusCode == 403 ? null : renewed);
        }
        if (decoded is! Map<String,dynamic> || !valid(decoded['imageKey'])) throw const AuthFailure('invalid_image');
        return AuthReply(decoded, token: renewed);
      })().timeout(const Duration(seconds: 45));
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure('image_unavailable');
    } finally { client.close(force: true); }
  }
}

class CatalogImage extends StatelessWidget {
  const CatalogImage({super.key, required this.imageKey, required this.size});
  final Object? imageKey;
  final double size;
  @override
  Widget build(BuildContext context) {
    Widget placeholder() => Container(width: size, height: size,
      alignment: Alignment.center, color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Icon(Icons.inventory_2_outlined, size: size / 2));
    if (!CatalogImages.valid(imageKey)) return placeholder();
    return ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network(
      '${CatalogImages.origin}/v1/images/$imageKey',
      width: size, height: size, fit: BoxFit.contain,
      errorBuilder: (_, _, _) => placeholder(),
    ));
  }
}
