import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tando/core/app.dart';
import 'package:tando/core/auth_api.dart';
import 'package:tando/core/platform/native_channel.dart';
import 'package:tando/core/update_gate.dart';

class _FixtureApi implements AuthApi {
  int calls = 0;

  @override
  Future<AuthReply> call(String path, {String method = 'GET',
      Map<String, Object?>? body, String? token}) async {
    calls++;
    throw const AuthFailure('not_configured');
  }
}

class _FixtureStore implements SessionStore {
  int reads = 0;

  @override
  Future<String?> read() async {
    reads++;
    return null;
  }

  @override
  Future<void> write(String token) async {
    throw StateError('Unexpected session write');
  }

  @override
  Future<void> clear() async {}
}

void main() {
  test('platform reports whether custom Android channels are available', () {
    expect(NativeChannel.available, !kIsWeb);
  });

  if (!kIsWeb) return;

  test('browser transport and native channel fail closed', () async {
    final api = TandoAuthApi();
    expect(supportsNativeAuth(api), isFalse);
    await expectLater(api.call('/api/v1/me', token: 'fixture.signed'),
      throwsA(isA<AuthFailure>().having((e) => e.code, 'code', 'not_configured')));
    await expectLater(const NativeChannel('vn.tando/auth_session').invokeMethod<String>('read'),
      throwsA(isA<UnsupportedError>()));
    await expectLater(AndroidSessionStore().read(), throwsA(isA<UnsupportedError>()));
    api.close();
  });

  testWidgets('Customer Web without browser auth does not expose a login form',
      (tester) async {
    await tester.pumpWidget(const TandoApp(channel: AppChannel.customer));
    expect(find.text('Tân Đô Order'), findsOneWidget);
    expect(find.text('Bản Web chưa mở đăng nhập.'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
  });

  testWidgets('Admin is not available on Web even with injected fixtures',
      (tester) async {
    final api = _FixtureApi();
    final store = _FixtureStore();
    await tester.pumpWidget(TandoApp(channel: AppChannel.admin,
      authApi: api, sessionStore: store));
    expect(find.text('Quản trị chỉ hỗ trợ ứng dụng Android.'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(api.calls, 0);
    expect(store.reads, 0);
  });

  testWidgets('Customer Web renders the shared login with isolated fixtures',
      (tester) async {
    final api = _FixtureApi();
    final store = _FixtureStore();
    await tester.pumpWidget(TandoApp(channel: AppChannel.customer,
      authApi: api, sessionStore: store, updatesEnabled: true));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsWidgets);
    expect(find.text('Bản Web chưa mở đăng nhập.'), findsNothing);
    expect(store.reads, 1);
    expect(api.calls, 0);
  });

  testWidgets('Web cannot enable the APK update gate', (tester) async {
    await tester.pumpWidget(MaterialApp(home: UpdateGate(enabled: true,
      builder: (context, check, panel) {
        expect(check, isNull);
        expect(panel, isNull);
        return const Text('Browser shell');
      })));
    expect(find.text('Browser shell'), findsOneWidget);
  });
}
