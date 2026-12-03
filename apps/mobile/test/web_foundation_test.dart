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

class _LogoutApi implements AuthApi {
  bool failLogout = true;
  final paths = <String>[];

  @override
  Future<AuthReply> call(String path, {String method = 'GET',
      Map<String, Object?>? body, String? token}) async {
    paths.add(path);
    expect(path, '/api/v1/auth/logout');
    expect(token, 'web.customer1');
    if (failLogout) throw const AuthFailure('unavailable');
    return const AuthReply({'ok':true});
  }
}

void main() {
  test('platform reports whether custom Android channels are available', () {
    expect(NativeChannel.available, !kIsWeb);
  });

  if (!kIsWeb) return;

  test('browser transport rejects native bearer and native channel fails closed', () async {
    final api = TandoAuthApi();
    expect(supportsNativeAuth(api), isFalse);
    await expectLater(api.call('/api/v1/me', token: 'fixture.signed'),
      throwsA(isA<AuthFailure>().having((e) => e.code, 'code', 'unauthorized')));
    await expectLater(const NativeChannel('vn.tando/auth_session').invokeMethod<String>('read'),
      throwsA(isA<UnsupportedError>()));
    await expectLater(AndroidSessionStore().read(), throwsA(isA<UnsupportedError>()));
    api.close();
  });

  test('browser store only accepts local account handles, not bearer credentials', () async {
    final store = defaultSessionStore() as BrowserSessionStore;
    await store.finishLogout();
    expect(await store.read(), browserRestoreHandle);
    await expectLater(store.write('fixture.signed'), throwsA(isA<AuthFailure>()));
    await store.write('web.customer1');
    expect(await store.read(), 'web.customer1');
    await store.beginLogout('web.customer1');
    await store.clear();
    expect(await store.read(), isNull);
    final reloaded = defaultSessionStore() as BrowserSessionStore;
    expect(reloaded.pendingLogout, 'web.customer1');
    await reloaded.finishLogout();
    expect(reloaded.pendingLogout, isNull);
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
    expect(store.reads, 1);
    expect(api.calls, 0);
  });

  testWidgets('pending browser logout blocks session restoration until proxy responds', (tester) async {
    final store = defaultSessionStore() as BrowserSessionStore;
    await store.beginLogout('web.customer1');
    final api = _LogoutApi();
    try {
      await tester.pumpWidget(TandoApp(channel:AppChannel.customer,authApi:api,sessionStore:store));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Thử lại'), findsOneWidget);
      expect(store.pendingLogout,'web.customer1');
      api.failLogout = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsWidgets);
      expect(store.pendingLogout,isNull);
      expect(api.paths,['/api/v1/auth/logout','/api/v1/auth/logout']);
    } finally {
      await store.finishLogout();
    }
  });

  testWidgets('Web cannot enable the APK update gate', (tester) async {
    await tester.pumpWidget(MaterialApp(home: UpdateGate(enabled: true,
      builder: (context, check) {
        expect(check, isNull);
        return const Text('Browser shell');
      })));
    expect(find.text('Browser shell'), findsOneWidget);
  });
}
