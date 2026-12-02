import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tando/core/admin_order_panel.dart';
import 'package:tando/core/auth_api.dart';
import 'package:tando/core/notification_panel.dart';

class IntakeFixture implements AuthApi {
  int unread=1;
  final calls=<String>[];
  final order=<String,dynamic>{
    'id':'o','code':'DH-TEST','status':'NEW','revision':'2026-12-02T00:00:00.000Z',
    'createdAt':'2026-12-02T00:00:00.000Z','recipient':'Khách thử','phone':'000',
    'address':'Địa chỉ mẫu','totalVnd':10000,'invoice':null,'items':[
      {'id':'i','productId':'p','variantId':null,'sku':'SKU','name':'Mặt hàng mẫu',
        'unit':'Chai','quantity':1,'unitPriceVnd':10000,'lineTotalVnd':10000}
    ],
  };
  @override
  Future<AuthReply> call(String path,{String method='GET',Map<String,Object?>? body,String? token})async{
    calls.add('$method $path');
    if(path=='/api/v1/admin/orders/search')return AuthReply({'orders':[Map.of(order)],'newCount':1,'nextOffset':null});
    if(path=='/api/v1/admin/orders/o')return AuthReply({'order':Map.of(order)});
    if(path=='/api/v1/admin/orders/o/status'){
      expect(body?['revision'],order['revision']);
      expect(body?['operationId'],matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(body?['reason'],'Đã kiểm tra');
      order['status']=body?['status'];order['revision']='2026-12-02T00:01:00.000Z';
      return AuthReply({'order':Map.of(order)});
    }
    if(path=='/api/v1/me/notifications'||path=='/api/v1/me/notifications/search') {
      return AuthReply({
      'unread':unread,'nextOffset':null,'notifications':[{'id':'n','orderId':'o','title':'Đơn hàng mới',
        'body':'Có đơn hàng cần xử lý','createdAt':'2026-12-02T00:00:00.000Z','readAt':unread==0?'2026-12-02T00:00:01.000Z':null}],
      });
    }
    if(path=='/api/v1/me/notifications/read'){unread=0;return const AuthReply({'ok':true,'unread':0});}
    throw const AuthFailure('not_found',404);
  }
}
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const ui = MethodChannel('vn.tando/ui');
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ui, (_) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ui, null);
  });
  test('only valid forward transitions; terminal orders cannot change',(){
    expect(nextOrderStatuses('NEW'),['CONFIRMED','CANCELLED']);
    expect(nextOrderStatuses('CONFIRMED'),['DELIVERING','CANCELLED']);
    expect(nextOrderStatuses('DELIVERING'),['COMPLETED','CANCELLED']);
    expect(nextOrderStatuses('COMPLETED'),isEmpty);
    expect(nextOrderStatuses('CANCELLED'),isEmpty);
  });
  testWidgets('admin confirms a new order from its detail', (tester)async{
    final api=IntakeFixture();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:AdminOrdersPanel(client:AdminOrderClient(api,'fixture.signed'),
      sessionError:(_)=>fail('unexpected session error')))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Khách thử'));
    await tester.pumpAndSettle();
    expect(find.text('Mặt hàng mẫu'),findsOneWidget);
    final confirm=find.widgetWithText(FilledButton,'Đã xác nhận');
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last,'Đã kiểm tra');
    await tester.pumpAndSettle();
    final submit=find.widgetWithText(FilledButton,'Xác nhận');
    expect(tester.widget<FilledButton>(submit).onPressed,isNotNull);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(api.order['status'],'CONFIRMED');
    expect(find.widgetWithText(FilledButton,'Đang giao'),findsOneWidget);
  });
  testWidgets('bell marks only selected notice read and opens its order', (tester)async{
    final api=IntakeFixture();
    String? opened;
    await tester.pumpWidget(MaterialApp(home:Scaffold(appBar:AppBar(actions:[
      NotificationBell(api:api,account:const AuthAccount(id:'u',email:'qa@example.invalid',role:'ADMIN'),
        token:'fixture.signed',sessionError:(_)=>fail('unexpected session error'),openOrder:(id)=>opened=id),
    ]))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Thông báo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đơn hàng mới'));
    await tester.pumpAndSettle();
    expect(opened,'o');
    expect(api.unread,0);
  });
}
