import assert from "node:assert/strict";
import {test} from "node:test";
import {randomUUID} from "node:crypto";
import {createDb} from "../src/db";
import {readConfig} from "../src/config";
import {listPacks,stagePack,assertLegacyProductEdit} from "../src/product-packs";
import {quote} from "../src/ordering-routes";

test("SKU-01 independent carton price/unit, exact base variant, staging and zero-price protection",async()=>{
  const runtime=readConfig(process.env);assert.ok(runtime.url.startsWith("file:"));
  const db=createDb(runtime);const prefix="TEST-PACK-"+randomUUID().slice(0,8).toUpperCase();
  try{
    const g=await db.productGroup.create({data:{name:prefix}});
    const base=await db.product.create({data:{groupId:g.id,sku:prefix+"-BASE",name:"Synthetic",unit:"Chai",priceVnd:100n}});
    const family=await db.product.create({data:{groupId:g.id,sku:prefix+"-FAMILY",name:"Synthetic family",unit:"Chai",priceVnd:200n}});
    const v=await db.productVariant.create({data:{productId:family.id,sku:prefix+"-V",value1:"A",priceVnd:250n}});
    const input={sku:prefix+"-C",baseVariantId:null,unitsPerCarton:6,priceVnd:550};
    const pack=await db.$transaction(tx=>stagePack(tx,base.id,input));
    assert.equal(pack.active,false);
    assert.deepEqual(await db.$transaction(tx=>stagePack(tx,base.id,input)),pack);
    await assert.rejects(db.$transaction(tx=>stagePack(tx,base.id,{...input,unitsPerCarton:7})));
    assert.deepEqual(await db.$transaction(tx=>listPacks(tx,base.id,false)),[]);
    assert.equal((await db.$transaction(tx=>listPacks(tx,base.id,true)))[0]?.baseSku,base.sku);
    await assert.rejects(db.$transaction(tx=>stagePack(tx,family.id,{...input,sku:prefix+"-BAD"})));
    await assert.rejects(db.$transaction(tx=>stagePack(tx,base.id,{...input,sku:prefix+"-BAD",baseVariantId:v.id})));
    await assert.rejects(db.$transaction(tx=>stagePack(tx,base.id,{...input,sku:v.sku})));
    await assert.rejects(db.$transaction(tx=>stagePack(tx,base.id,{...input,sku:prefix+"-BAD",unitsPerCarton:0})));
    await assert.rejects(db.$transaction(tx=>stagePack(tx,pack.productId,{...input,sku:prefix+"-BAD"})));
    const vp=await db.$transaction(tx=>stagePack(tx,family.id,{...input,sku:prefix+"-VC",baseVariantId:v.id,priceVnd:1400}));
    assert.equal((await db.$transaction(tx=>listPacks(tx,family.id,true)))[0]?.baseSku,v.sku);
    const refs=[{productId:base.id,variantId:null,quantity:2},{productId:pack.productId,variantId:null,quantity:1}];
    await assert.rejects(db.$transaction(tx=>quote(tx,refs)));
    await db.product.update({where:{id:pack.productId},data:{active:true}});
    const lines=await db.$transaction(tx=>quote(tx,refs));
    assert.deepEqual(lines.map(x=>[x.sku,x.unit,x.unitPriceVnd,x.quantity]),[[base.sku,"Chai",100,2],[pack.sku,"Thùng",550,1]]);
    assert.equal((await db.$transaction(tx=>listPacks(tx,base.id,false)))[0]?.unitsPerCarton,6);
    await db.product.update({where:{id:pack.productId},data:{priceVnd:0n}});
    assert.deepEqual(await db.$transaction(tx=>listPacks(tx,base.id,false)),[]);
    assert.equal((await db.$transaction(tx=>quote(tx,refs,lines)))[1]?.available,false);
    await assert.rejects(db.$transaction(tx=>quote(tx,refs)));
    await db.product.update({where:{id:vp.productId},data:{active:true}});
    await db.productVariant.update({where:{id:v.id},data:{active:false}});
    await assert.rejects(db.$transaction(tx=>quote(tx,[{productId:vp.productId,variantId:null,quantity:1}])));
    await assert.rejects(db.$transaction(tx=>assertLegacyProductEdit(tx,{...base,variants:[]},{groupId:g.id,unit:"Hộp"},0)));
    assert.equal((await db.product.findUniqueOrThrow({where:{id:base.id}})).priceVnd,100n);
  }finally{await db.$disconnect();}
});
