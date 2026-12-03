import 'package:flutter_test/flutter_test.dart';
import 'package:tando/core/catalog_search.dart';

Map<String,dynamic> product(String id,String name,String sku,{
  String group='g1',bool active=true,bool groupActive=true,List<Map<String,dynamic>> variants=const []})=> {
    'id':id,'name':name,'sku':sku,'unit':'Chai','groupId':group,'groupName':'Siro',
    'active':active,'groupActive':groupActive,'hasVariants':variants.isNotEmpty,
    'minPriceVnd':12000,'maxPriceVnd':50000,'sellableMinPriceVnd':12000,
    'sellableMaxPriceVnd':12000,'searchVariants':variants,
};
Map<String,dynamic> variant(String sku,String name,{bool active=true})=>
  {'sku':sku,'value1':name,'value2':'','active':active,'priceVnd':12000};
List<String> results(List<Map<String,dynamic>> items,String query,{String? group,bool sellable=false})=>
  (filterCatalogIndex(items,query:query,offset:0,groupId:group,sellableOnly:sellable).data['products'] as List)
    .map((p)=>p['id'] as String).toList();

void main(){
  test('folds Vietnamese uppercase and decomposed accents; token order is independent',(){
    expect(foldCatalogText('  ĐÀO   SỮA / BỘT '),'dao sua / bot');
    expect(foldCatalogText('Da\u0302u'),'dau');
    final items=[product('a','Siro Đào','SP01'),{...product('b','Trà đào','SP02'),'groupName':'Trà'}];
    expect(results(items,'dao siro'),['a']);
  });
  test('exact variant SKU is first, no cross-variant token match; group and active filters',(){
    final items=[
      product('a','Siro DAO-1','FAMILY-X',variants:[variant('OTHER','Dâu')]),
      product('b','Siro Mama','TD-FAM-AABBCCDDEEFF',variants:[
        variant('DAO-1','Đào'),variant('DAU-2','Dâu'),variant('CAM-3','Cam',active:false),
      ]),
      product('c','Siro Đào','DAOC',group:'g2',groupActive:false),
    ];
    expect(results(items,'dao-1'),['b','a']);
    expect(results(items,'mama dao'),['b']);
    expect(results(items,'mama dao dau'),isEmpty);
    expect(results(items,'dao',group:'g1'),['b','a']);
    expect(results(items,'cam-3',sellable:true),isEmpty);
    expect(results(items,'dao',sellable:true),['b','a']);
    final p=(filterCatalogIndex(items,query:'DAO-1',offset:0,sellableOnly:true).data['products'] as List).first;
    expect(quickSkuLabel(p),'DAO-1');
    expect(p['maxPriceVnd'],12000);
    expect(p['matchedPriceVnd'],12000);
    expect(p.containsKey('searchVariants'),isFalse);
  });
  test('rank is applied before paging, stable and never returns partial page as complete',(){
    final items=[for(var i=0;i<40;i++)product('id-$i','Siro $i','CODE-$i'),
      product('exact','Z Siro','SIRO')];
    final a=filterCatalogIndex(items,query:'siro',offset:0);
    final b=filterCatalogIndex(items,query:'siro',offset:30);
    final first=a.data['products'] as List,second=b.data['products'] as List;
    expect(first.first['id'],'exact');expect(first.length,30);expect(second.length,11);
    expect(a.data['nextOffset'],30);expect(b.data['nextOffset'],isNull);
    expect([...first,...second].map((p)=>p['id']).toSet().length,41);
  });
}
