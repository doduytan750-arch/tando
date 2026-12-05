// Isolated store listing capture. Real customer widgets, synthetic records.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tando/core/app.dart';
import 'package:tando/core/auth_api.dart';
import '../test/app_test.dart' show FakeStore, FakeApi;

final groups = <Map<String, dynamic>>[
  for(final (id,name) in [('g1','Siro'),('g2','Trà'),('g3','Bột pha chế'),
    ('g4','Sinh tố / Mứt'),('g5','Topping'),('g6','Ly / Bao bì')])
    {'id':id,'name':name,'active':true,'sortOrder':int.parse(id.substring(1))},
];
final products = <Map<String, dynamic>>[
  for(final (id,g,name,unit,price) in [
    ('p1','g1','Siro dâu','Chai',95000),('p2','g2','Trà đen','Gói',85000),
    ('p3','g3','Bột sữa pha chế','Gói',120000),('p4','g4','Mứt đào','Hộp',110000),
    ('p5','g5','Trân châu đen','Gói',65000),('p6','g6','Ly nhựa 500ml','Cây',55000),
  ]) {'id':id,'groupId':g,'groupName':groups.firstWhere((x)=>x['id']==g)['name'],
    'name':name,'sku':'DEMO-${id.toUpperCase()}','unit':unit,'active':true,
    'hasVariants':false,'imageKey':null,'priceVnd':price,'minPriceVnd':price,
    'maxPriceVnd':price,'groupActive':true,'sellableMinPriceVnd':price,
    'sellableMaxPriceVnd':price,'searchVariants':<Map<String,dynamic>>[],
    'variants':<Map<String,dynamic>>[]},
];
final orders = <Map<String,dynamic>>[
  {'id':'o1','code':'TD-001','status':'DELIVERING','createdAt':'2026-12-05T02:30:00Z','totalVnd':395000},
  {'id':'o2','code':'TD-002','status':'COMPLETED','createdAt':'2026-12-03T03:15:00Z','totalVnd':525000},
  {'id':'o3','code':'TD-003','status':'COMPLETED','createdAt':'2026-12-01T07:00:00Z','totalVnd':260000},
];

class StoreFixture extends FakeApi {
  StoreFixture():super('CUSTOMER');
  @override
  Future<AuthReply> call(String path,{String method='GET',Map<String,Object?>? body,String? token}) async {
    switch(path) {
      case '/api/v1/me':
        return const AuthReply({'user':{'id':'store-demo','email':'cuahang@example.invalid','role':'CUSTOMER'}});
      case '/api/v1/me/home':
        return AuthReply({'revision':1,'serverTime':'2026-12-05T08:00:00.000Z','refreshAfterSeconds':300,
          'nextChangeAt':null,'blocks':['featuredProducts','featuredCategories'],'heroSlideSeconds':5,
          'banners':[],'promotions':[],'featuredProducts':products.take(4).toList(),'featuredCategories':groups,'popup':null});
      case '/api/v1/catalog/groups':
        return AuthReply({'groups':groups});
      case '/api/v1/catalog/search-index':
        return AuthReply({'products':products,'nextCursor':null});
      case '/api/v1/catalog/products/search':
        final group=body?['groupId'];
        return AuthReply({'products':products.where((p)=>group==null||p['groupId']==group).toList(),'nextOffset':null});
      case '/api/v1/me/orders/search':
        return AuthReply({'orders':orders.where((p)=>body?['status']==null||p['status']==body?['status']).toList(),'nextOffset':null});
      case '/api/v1/me/orders/purchased-products':
        return AuthReply({'products':[for(final p in products.take(3)) {'productId':p['id'],'variantId':null,'name':p['name'],
          'variantName':'','unit':p['unit'],'priceVnd':p['priceVnd'],'available':true}], 'nextOffset':null});
      case '/api/v1/me/profile':
        return const AuthReply({'profile':{'name':'Khách hàng mẫu','storeName':'Cửa hàng mẫu Tân Đô','phone':'0000000000','zalo':''}});
      case '/api/v1/me/addresses':
        return const AuthReply({'addresses':[{'id':'a1','label':'Cửa hàng','recipient':'Người nhận mẫu','phone':'0000000000','address':'Địa chỉ giao hàng mẫu'}]});
      case '/api/v1/me/invoice':
        return const AuthReply({'invoice':{'legalName':'Cửa hàng mẫu Tân Đô','taxCode':'','billingAddress':'Địa chỉ mẫu','invoiceEmail':'cuahang@example.invalid'}});
      case '/api/v1/me/contact':
        return const AuthReply({'phone':''});
      default:
        return super.call(path,method:method,body:body,token:token);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final data=File(Platform.environment['SCREENSHOT_FONT']!).readAsBytesSync();
    final font=FontLoader('Roboto')..addFont(Future.value(ByteData.sublistView(data)));
    await font.load();
    final icons=FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(File(Platform.environment['SCREENSHOT_ICONS']!).readAsBytesSync())));
    await icons.load();
  });
  testWidgets('capture all five actual customer tabs at 1200 x 2400', (tester) async {
    tester.view.devicePixelRatio=3;
    tester.view.physicalSize=const Size(1200,2400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key=GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key:key,child:TandoApp(
      channel:AppChannel.customer,authApi:StoreFixture(),sessionStore:FakeStore('test.signed'),updatesEnabled:false)));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar),findsOneWidget);
    final tabs=[('Trang chủ','01-trang-chu'),('Sản phẩm','02-san-pham'),
      ('Đặt nhanh','03-dat-nhanh'),('Đơn hàng','04-don-hang'),('Tài khoản','05-tai-khoan')];
    for(final (index,(label,filename)) in tabs.indexed) {
      if(index!=0) {
        await tester.tap(find.descendant(of:find.byType(NavigationBar),matching:find.text(label)));
        await tester.pumpAndSettle();
      }
      expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,index);
      expect(tester.takeException(),isNull);
      // Give the actual Flutter image decoder time to finish logo asset loads.
      await tester.runAsync(() async {await Future<void>.delayed(const Duration(milliseconds:150));});
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary=key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image=await boundary.toImage(pixelRatio:3);
        try{
          final data=(await image.toByteData(format:ui.ImageByteFormat.png))!;
          File('build/store-screenshots/$filename.png').writeAsBytesSync(data.buffer.asUint8List(data.offsetInBytes,data.lengthInBytes));
        }finally{image.dispose();}
      });
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
