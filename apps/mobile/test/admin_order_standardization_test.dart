import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tando/core/admin_order_card.dart';
import 'package:tando/core/order_presentation.dart';
import 'package:tando/core/order_share.dart';

final order=<String,dynamic>{
  'id':'fixture','code':'DH-000001','createdAt':'2026-12-03T07:25:00Z',
  'status':'NEW','totalVnd':1250000,'recipient':'Người nhận','phone':'0900000000',
  'address':'Đường thử, Bạc Liêu','latitude':9.29,'longitude':105.72,
  'customer':{'name':'Chủ mới','storeName':'Quán mới','zalo':'0900000001'},
  'customerIdentity':{'name':'Chủ cũ','storeName':'Quán cũ'},
  'items':<Map<String,dynamic>>[],
};
void main(){
  test('saved identity wins, including an intentionally missing store',(){
    expect(orderCustomerTitle(order),'Quán cũ');
    expect(orderOwnerName(order),'Chủ cũ');
    expect(orderCustomerTitle({...order,'customerIdentity':null}),'Quán mới');
    expect(orderCustomerTitle({...order,'customerIdentity':{'name':'Cá nhân','storeName':null}}),'Cá nhân');
    expect(orderCustomerTitle({'recipient':'Người nhận'}),'Người nhận');
  });
  test('Google Maps uses valid snapshot coordinates, then encoded address, never pickup placeholder',(){
    expect(orderMapUri(order)?.queryParameters['query'],'9.29,105.72');
    final fallback={...order,'latitude':91};
    expect(orderMapUri(fallback)?.queryParameters['query'],'Đường thử, Bạc Liêu');
    expect(orderMapUri({'address':'Nhận trực tiếp'}),isNull);
    expect(orderMapUri({'latitude':double.nan,'longitude':105,'address':' '}),isNull);
    final text=orderShareText(order);
    expect(text,contains('Cửa hàng: Quán cũ'));
    expect(text,contains('Chủ cửa hàng: Chủ cũ'));
    expect(text,contains(orderMapUri(order).toString()));
    expect(text,isNot(contains('Quán mới')));
    expect(orderShareText(fallback),contains('Google Maps (tìm theo địa chỉ):'));
    expect(orderShareText({...order,'latitude':null,'longitude':null,'address':'Nhận trực tiếp'}),isNot(contains('Google Maps')));
  });
  for(final (width,scale) in [(320.0,1.0),(360.0,1.0),(320.0,1.8)]){
    testWidgets('compact Admin card actions aligned at $width / $scale',(tester)async{
      await tester.binding.setSurfaceSize(Size(width,720));
      addTearDown(()=>tester.binding.setSurfaceSize(null));
      final taps=<String>[];
      await tester.pumpWidget(MaterialApp(builder:(context,child)=>MediaQuery(
        data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(scale)),child:child!),
        home:Scaffold(body:Padding(padding:const EdgeInsets.all(12),child:AdminOrderCard(
          order:order,onOpen:()=>taps.add('open'),onZalo:()=>taps.add('zalo'),onExport:()=>taps.add('export'))))));
      await tester.pumpAndSettle();
      expect(find.text('Quán cũ'),findsOneWidget);
      expect(find.text('1.250.000đ'),findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('admin-order-total'))).style!.fontWeight,FontWeight.w800);
      final zalo=find.byTooltip('Zalo khách'),share=find.byTooltip('Xuất đơn');
      expect(tester.getCenter(zalo).dy,closeTo(tester.getCenter(share).dy,0.1));
      expect(tester.getSize(zalo).width,greaterThanOrEqualTo(44));
      await tester.tap(zalo);await tester.pumpAndSettle();
      await tester.tap(share);await tester.pumpAndSettle();
      await tester.tap(find.text('Quán cũ'));await tester.pumpAndSettle();
      expect(taps,['zalo','export','open']);
      expect(tester.takeException(),isNull);
    });
  }
}
