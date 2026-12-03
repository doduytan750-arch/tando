import 'package:flutter_test/flutter_test.dart';
import 'package:tando/core/auth_api.dart';
import 'package:tando/core/catalog_search.dart';

const handle='web.customer1.12345678-1234-4234-8234-123456789abc';
const variant={'id':'v1','sku':'DAU','value1':'Dâu','value2':'','active':true,'priceVnd':11000};
const product={'id':'p1','groupId':'g1','groupName':'Siro','sku':'P1','name':'Siro dâu','unit':'Chai',
  'active':true,'groupActive':true,'imageKey':null,'priceVnd':10000,'minPriceVnd':11000,
  'maxPriceVnd':11000,'sellableMinPriceVnd':11000,'sellableMaxPriceVnd':11000,
  'hasVariants':true,'searchVariants':[variant]};
const line={'productId':'p1','variantId':'v1','quantity':2,'name':'Siro dâu','variantName':'Dâu'};

void main(){
  test('catalog projection strips unrelated fields and retains real variant ID',(){
    final rows=offlineCatalog([<String,dynamic>{...product,'email':'hidden','token':'fixture',
      'searchVariants':[<String,dynamic>{...variant,'secret':'hidden'}]}]);
    expect(rows.single.containsKey('email'),isFalse);
    expect(rows.single.containsKey('token'),isFalse);
    expect((rows.single['searchVariants'] as List).single['id'],'v1');
    expect((rows.single['searchVariants'] as List).single.containsKey('secret'),isFalse);
    final result=filterCatalogIndex(rows,query:'siro dau',offset:0);
    expect((result.data['products'] as List).single['id'],'p1');
    expect(()=>offlineCatalog([<String,dynamic>{...product,'active':false}]),throwsA(isA<AuthFailure>()));
  });
  test('draft projects identity/quantity only, rejects a foreign variant',(){
    final detail=<String,dynamic>{...product,'variants':[variant]};
    final items=draftLines(detail,[{'productId':'p1','variantId':'v1','quantity':2,'priceVnd':123}]);
    expect(items,[line]);
    expect(()=>draftLines(detail,[{'productId':'p1','variantId':'wrong','quantity':1}]),throwsA(isA<AuthFailure>()));
  });
  test('native stub RAM fallback is bounded, revision checked, and fenced on close',()async{
    final store=CustomerOffline(handle);
    final first=await store.addDraft([Map<String,dynamic>.of(line)]);
    expect(store.memoryOnly,isTrue);
    final second=await store.addDraft([Map<String,dynamic>.of(line)]);
    expect(second.items.single['quantity'],4);
    await expectLater(store.replaceDraft(first,[]),throwsA(isA<AuthFailure>()));
    await expectLater(store.addDraft([<String,dynamic>{...line,'quantity':999}]),throwsA(isA<AuthFailure>()));
    await store.saveCatalog('catalog',offlineCatalog([product]));
    expect((await store.readCatalog('catalog'))!.rows.single['id'],'p1');
    expect(await store.clearTransferredDraft(second),isFalse);
    expect((await store.readDraft()).items,isEmpty);
    store.close();
    await expectLater(store.readDraft(),throwsA(isA<AuthFailure>()));
  });

  test('a quota failure cannot replace the refreshed RAM catalog with stale IndexedDB',()async{
    final oldAt=DateTime.now().millisecondsSinceEpoch-60000;
    final old=<String,dynamic>{...product,'name':'Siro cũ'};
    final refreshed=<String,dynamic>{...product,'name':'Siro mới'};
    final store=CustomerOffline(handle,operation:(op,scope,key,[value])async{
      expect(key,'catalog');
      if(op=='write'){
        expect((value as List).single['name'],'Siro mới');
        return {'state':'quota'};
      }
      expect(op,'read');
      return {'state':'ok','value':{'savedAt':oldAt,'data':[old]}};
    });
    expect((await store.readCatalog('catalog'))!.rows.single['name'],'Siro cũ');
    await store.saveCatalog('catalog',offlineCatalog([refreshed]));
    final snapshot=(await store.readCatalog('catalog'))!;
    expect(snapshot.rows.single['name'],'Siro mới');
    expect(snapshot.savedAt,greaterThan(oldAt));
    final result=filterCatalogIndex(snapshot.rows,query:'siro moi',offset:0);
    expect((result.data['products'] as List).single['id'],'p1');
    expect((filterCatalogIndex(snapshot.rows,query:'siro cu',offset:0).data['products'] as List),isEmpty);
    expect(store.memoryOnly,isFalse);
  });

  test('quota recovery requires a successful durable read, not a stale RAM view',()async{
    final calls=<String>[];
    final store=CustomerOffline(handle,operation:(op,scope,key,[value])async{
      calls.add(op);
      return {'state':op=='draftAdd'?'quota':'disabled'};
    });
    await expectLater(store.addDraft([Map<String,dynamic>.of(line)]),throwsA(isA<AuthFailure>()));
    expect(calls,['draftAdd','read']);
    expect(store.memoryOnly,isFalse);
  });

  test('RAM-only draft cannot claim a cross-tab transfer',()async{
    final store=CustomerOffline(handle);
    final selected=await store.addDraft([Map<String,dynamic>.of(line)]);
    await expectLater(store.claimDraft(selected),throwsA(isA<AuthFailure>()));
    expect((await store.readDraft()).items,[line]);
  });

  test('a persisted claim locks the revision and cannot be sent again',()async{
    var claimed=false;
    final store=CustomerOffline(handle,operation:(op,scope,key,[value])async{
      if(op=='read'){
        return {'state':'ok','value':{'savedAt':DateTime.now().millisecondsSinceEpoch,
          'data':{'version':claimed?'claimed':'pending','items':[line],'claimed':claimed}}};
      }
      if(op=='draftClaim'){
        expect(value,{'version':'pending'});
        if(claimed)return {'state':'conflict'};
        claimed=true;
        return {'state':'ok','value':{'version':'claimed','items':[line],'claimed':true}};
      }
      throw StateError('Unexpected operation');
    });
    final pending=await store.readDraft();
    final claimedDraft=await store.claimDraft(pending);
    expect(claimedDraft.claimed,isTrue);
    expect(claimedDraft.version,'claimed');
    await expectLater(store.claimDraft(pending),throwsA(isA<AuthFailure>()));
    await expectLater(store.claimDraft(claimedDraft),throwsA(isA<AuthFailure>()));
  });

  test('release only a definitively rejected transfer, preserving items',()async{
    expect(draftTransferRejected(const AuthFailure('cart_changed',400)),isTrue);
    expect(draftTransferRejected(const AuthFailure('product_unavailable',400)),isTrue);
    expect(draftTransferRejected(const AuthFailure('cart_changed',503)),isFalse);
    expect(draftTransferRejected(const AuthFailure('unavailable',503)),isFalse);
    expect(draftTransferRejected(const AuthFailure('invalid_response')),isFalse);
    final items=[Map<String,dynamic>.of(line)];
    final calls=<String>[];
    final store=CustomerOffline(handle,operation:(op,scope,key,[value])async{
      calls.add(op);
      expect(op,'draftRelease');
      if((value as Map)['version']!='claimed')return {'state':'conflict'};
      return {'state':'ok','value':{'version':'editable','items':items,'claimed':false}};
    });
    await expectLater(store.releaseDraft(DraftSnapshot('stale',items,claimed:true)),throwsA(isA<AuthFailure>()));
    final released=await store.releaseDraft(DraftSnapshot('claimed',items,claimed:true));
    expect(released.claimed,isFalse);
    expect(released.version,'editable');
    expect(released.items,items);
    await expectLater(store.releaseDraft(released),throwsA(isA<AuthFailure>()));
    expect(calls,['draftRelease','draftRelease']);
  });

  test('temporary drafts fail closed when the cross-tab fence cannot be read',()async{
    var fenceReadable=true;
    final store=CustomerOffline(handle,operation:(op,scope,key,[value])async{
      return {'state':fenceReadable?'disabled':'fence_unavailable'};
    });
    final saved=await store.addDraft([Map<String,dynamic>.of(line)]);
    expect(saved.items,[line]);
    fenceReadable=false;
    await expectLater(store.readDraft(),throwsA(isA<AuthFailure>()));
    await expectLater(store.addDraft([Map<String,dynamic>.of(line)]),throwsA(isA<AuthFailure>()));
  });

  test('post-transfer cleanup cannot fall back to RAM on durable failure',()async{
    var failClear=true;
    final calls=<String>[];
    final store=CustomerOffline(handle,operation:(op,scope,key,[value])async{
      calls.add(op);
      if(op=='read'){
        return {'state':'ok','value':{
          'savedAt':DateTime.now().millisecondsSinceEpoch,'data':{'version':'persisted','items':[line]}}};
      }
      if(op=='draftClear'){
        expect(value,{'version':'persisted'});
        return {'state':failClear?'error':'ok'};
      }
      throw StateError('Unexpected mutation');
    });
    final selected=await store.readDraft();
    await expectLater(store.clearTransferredDraft(selected),throwsA(isA<AuthFailure>()));
    expect(store.memoryOnly,isFalse);
    expect(calls,['read','draftClear']);
    failClear=false;
    expect(await store.clearTransferredDraft(selected),isTrue);
    expect(calls,['read','draftClear','draftClear']);
  });
}
