import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tando/core/auth_api.dart';
import 'package:tando/core/retained_tabs.dart';

class _Store implements SessionStore {
  String? token = 'fixture.signed';
  @override
  Future<String?> read() async => token;
  @override
  Future<void> write(String value) async {token=value;}
  @override
  Future<void> clear() async {token=null;}
}

class _Transport implements AuthApi {
  final calls=<String>[];
  Future<AuthReply> Function(String, String, Map<String,Object?>?) respond =
      (path, method, body) async => AuthReply({'value':path,'body':body});
  @override
  Future<AuthReply> call(String path,{String method='GET',Map<String,Object?>? body,String? token}) {
    calls.add('$method $path');
    return respond(path,method,body);
  }
}

SessionManager _session(_Transport api,{Duration Function()? now}) =>
    SessionManager(api,_Store(),'fixture.signed',cacheClock:now,
      onInvalid:(_)=>fail('unexpected auth failure'),onStorageFailure:()=>fail('storage'));

class _RetainedProbe extends StatefulWidget {
  const _RetainedProbe({required this.session, required this.path});
  final SessionManager session;
  final String path;
  @override
  State<_RetainedProbe> createState() => _RetainedProbeState();
}

class _RetainedProbeState extends State<_RetainedProbe> with RetainedReads<_RetainedProbe> {
  bool _busy = false;
  @override
  AuthApi get retainedApi => widget.session;
  @override
  Set<ReadDomain> get retainedDomains => const {ReadDomain.profile};
  @override
  Duration get retainedTtl => const Duration(minutes: 5);
  @override
  bool get retainedBusy => _busy;
  @override
  void initState() {
    super.initState();
    unawaited(reloadRetained());
  }
  @override
  Future<void> reloadRetained() async {
    _busy = true;
    retainedReadStarted();
    try {
      await widget.session.call(widget.path, token: widget.session.handle);
      if (!mounted) return;
      retainedReadCheck();
      retainedReadSucceeded();
    } finally {
      _busy = false;
      if (mounted) retainedFinished();
    }
  }
  @override
  Widget build(BuildContext context) => Text(widget.path);
}

void main(){
  testWidgets('resume refreshes expired visible reads, not fresh or hidden pages', (tester) async {
    var clock = Duration.zero;
    final api = _Transport(), session = _session(api, now: () => clock);
    const profile = '/api/v1/me/profile', addresses = '/api/v1/me/addresses';
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    Widget shell(int selected) => MaterialApp(home: Scaffold(body: LazyPageStack(index: selected, pages: [
      _RetainedProbe(session: session, path: profile),
      _RetainedProbe(session: session, path: addresses),
    ])));
    Future<void> resumeAt(Duration at) async {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      clock = at;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(shell(0));
    await tester.pumpAndSettle();
    await tester.pumpWidget(shell(1));
    await tester.pumpAndSettle();
    expect(api.calls, ['GET $profile', 'GET $addresses']);
    await resumeAt(const Duration(minutes: 4));
    expect(api.calls, ['GET $profile', 'GET $addresses']);
    await resumeAt(const Duration(minutes: 5));
    expect(api.calls, ['GET $profile', 'GET $addresses', 'GET $addresses']);
    await tester.pumpWidget(shell(0));
    await tester.pumpAndSettle();
    expect(api.calls, ['GET $profile', 'GET $addresses', 'GET $addresses', 'GET $profile']);
    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });


  test('RAM TTL, canonical filters, pages, app paths and defensive copies',()async{
    var clock=Duration.zero;
    final api=_Transport(),s=_session(api,now:()=>clock);
    const path='/api/v1/catalog/products/search';
    Future<AuthReply> read(Map<String,Object?> body)=>s.call(path,method:'POST',body:body,token:s.handle);
    final one=await read({'query':'A','offset':0});
    (one.data['body'] as Map)['query']='corrupt';
    final same=await read({'offset':0,'query':'A'});
    expect(same.data['body']['query'],'A');
    expect(api.calls.length,1);
    await read({'query':'A','offset':20});
    await read({'query':'B','offset':0});
    await s.call('/api/v1/admin/catalog/products/search',method:'POST',body:{'query':'A','offset':0},token:s.handle);
    expect(api.calls.length,4);
    clock=const Duration(minutes:4);
    await read({'offset':0,'query':'A'});
    expect(api.calls.length,4);
    clock=const Duration(minutes:5);
    await read({'offset':0,'query':'A'});
    expect(api.calls.length,5);
    refreshReads(s,{ReadDomain.products});
    await read({'offset':0,'query':'A'});
    expect(api.calls.length,6);
    final other=_session(api,now:()=>clock);
    await other.call(path,method:'POST',body:{'query':'A','offset':0},token:other.handle);
    expect(api.calls.length,7);
    await s.close();
    await expectLater(read({'query':'A','offset':0}),throwsA(isA<AuthFailure>()));
    await other.close();
  });

  test('coalescing, invalidation and late read cannot replace newer data',()async{
    final api=_Transport(),s=_session(api);
    final late=Completer<AuthReply>();
    var reads=0;
    api.respond=(path,method,body)async{
      if(method=='PUT')return const AuthReply({'cart':{'version':2}});
      if(++reads==1)return late.future;
      return const AuthReply({'cart':{'version':2}});
    };
    Future<AuthReply> read()=>s.call('/api/v1/me/cart',token:s.handle);
    final first=read(),duplicate=read();
    await Future<void>.delayed(Duration.zero);
    expect(reads,1);
    await s.call('/api/v1/me/cart',method:'PUT',body:{'version':1,'items':[]},token:s.handle);
    expect((await read()).data['cart']['version'],2);
    late.complete(const AuthReply({'cart':{'version':1}}));
    expect((await first).data['cart']['version'],2);
    expect((await duplicate).data['cart']['version'],2);
    expect((await read()).data['cart']['version'],2);
    expect(reads,2);
    await s.close();
  });

  test('session barrier applies even on hits; no bearer in cached replies',()async{
    final api=_Transport(),s=_session(api);
    api.respond=(path,method,body)async=>const AuthReply({'profile':{'name':'Fixture'}},token:'renewed.signed');
    final reply=await s.call('/api/v1/me/profile',token:s.handle);
    expect(reply.token,isNull);
    expect(s.currentToken,'renewed.signed');
    s.pause();
    var done=false;
    final pending=s.call('/api/v1/me/profile',token:s.handle).then((r){done=true;return r;});
    await Future<void>.delayed(Duration.zero);
    expect(done,isFalse);
    s.allow();
    expect((await pending).data['profile']['name'],'Fixture');
    expect(api.calls.length,1);
    await expectLater(s.call('/api/v1/me/profile',token:'another'),throwsA(isA<AuthFailure>()));
    await s.close();
  });

  test('errors and mutations are not cached; failed writes invalidate ambiguous state',()async{
    final api=_Transport(),s=_session(api);
    var failNext=true;
    api.respond=(path,method,body)async{
      if(method=='PATCH'||failNext){failNext=false;throw const AuthFailure('unavailable',503);}
      return const AuthReply({'profile':{'name':'Fixture'}});
    };
    Future<AuthReply> profile()=>s.call('/api/v1/me/profile',token:s.handle);
    await expectLater(profile(),throwsA(isA<AuthFailure>()));
    await profile();await profile();
    expect(api.calls.length,2);
    for(var i=0;i<2;i++){
      await expectLater(s.call('/api/v1/me/profile',method:'PATCH',body:{'name':'Fixture'},token:s.handle),throwsA(isA<AuthFailure>()));
    }
    await profile();
    expect(api.calls.length,5);
    await s.close();
  });
}
