import test from "node:test";
import assert from "node:assert/strict";
import { auditCatalogRows, readOnlyCatalogToken } from "./catalog-audit.mjs";

const group={id:"g",name:"Synthetic group",active:1n,sortOrder:0n};
const product={id:"p",groupId:"g",sku:"P",name:"Synthetic product",unit:"Bag",priceVnd:12000n,active:1n,imageKey:null};
const detail={productId:"p",description:"",optionName1:"Flavor",optionName2:null};
const variant={id:"v",productId:"p",sku:"V",value1:"A",value2:"",priceVnd:null,active:1n,sortOrder:0n,imageKey:null};
test("seed-style variant and inherited prices are valid; report contains counts only",()=>{
  const result=auditCatalogRows([group],[product],[detail],[variant,{...variant,id:"v2",sku:"V2",value1:"B",priceVnd:13000n}]);
  assert.equal(result.counts.activeSellable,2);
  assert.equal(result.counts.inheritedPrices,1);
  assert.equal(result.appBlockedProducts,0);
  assert.equal(result.appOrApiBlockedProducts,0);
  assert.ok(Object.values(result.problems).every(n=>n===0));
  assert.ok(!JSON.stringify(result).includes("Synthetic"));
});
test("hidden invalid sibling and missing second value block an otherwise valid edit",()=>{
  const result=auditCatalogRows([group],[product],[{...detail,optionName2:"Size"}],
    [{...variant,value2:"Small"},{...variant,id:"v2",sku:"V2",value1:"\u0085",priceVnd:-1n,active:0n}]);
  assert.equal(result.problems.variantNameBlank,1);
  assert.equal(result.problems.variantSecondMissing,1);
  assert.equal(result.problems.variantPriceInvalid,1);
  assert.equal(result.appBlockedProducts,1);
});
test("existing identity normalization and duplicates are diagnosed independently from Flutter guard",()=>{
  const result=auditCatalogRows([group],[product],[detail],
    [{...variant,sku:"v",value1:" A "},{...variant,id:"v2",sku:"V",value1:"a"}]);
  assert.equal(result.problems.variantSkuWouldChange,1);
  assert.equal(result.problems.variantLabelsWouldChange,1);
  assert.equal(result.problems.duplicateSkuRows,2);
  assert.equal(result.problems.duplicateVariantRows,2);
  assert.equal(result.appBlockedProducts,0);
  assert.equal(result.appOrApiBlockedProducts,1);
});
test("zero is permitted, oversized prices are detected, and plain products need no details row",()=>{
  const good=auditCatalogRows([group],[{...product,priceVnd:0n}],[],[]);
  assert.equal(good.counts.zeroEffectivePrice,1);
  assert.equal(good.appOrApiBlockedProducts,0);
  const bad=auditCatalogRows([group],[{...product,priceVnd:1000000000001n}],[],[]);
  assert.equal(bad.problems.productPriceInvalid,1);
  assert.equal(bad.appBlockedProducts,0);
  assert.equal(bad.appOrApiBlockedProducts,1);
});

test("Dart-only whitespace in product fields and first option is detected",()=>{
  for(const field of ["name","unit"]){
    const result=auditCatalogRows([group],[{...product,[field]:"\u0085"}],[detail],[variant]);
    assert.equal(result.problems.productFieldsInvalid,1);
    assert.equal(result.appBlockedProducts,1);
  }
  const result=auditCatalogRows([group],[product],[{...detail,optionName1:"\u0085"}],[variant]);
  assert.equal(result.problems.optionsInvalid,1);
  assert.equal(result.appBlockedProducts,1);
});
test("orphan rows and duplicate orphan codes do not inflate blocked-product counts",()=>{
  const result=auditCatalogRows([],[],[{...detail,productId:"missing"}],
    [{...variant,productId:"missing"},{...variant,id:"v2",productId:"missing"}]);
  assert.equal(result.problems.detailsOrphan,1);
  assert.equal(result.problems.variantParentMissing,2);
  assert.equal(result.problems.duplicateSkuRows,2);
  assert.equal(result.appOrApiBlockedProducts,0);
});
test("malformed stored image keys are counted, but GET sanitizes them to null",()=>{
  const result=auditCatalogRows([group],[{...product,imageKey:"bad"}],[detail],[{...variant,imageKey:"bad"}]);
  assert.equal(result.problems.imageKeyInvalid,2);
  assert.equal(result.appOrApiBlockedProducts,0);
});
test("catalog audit accepts explicitly read-only database JWTs without exchanging credentials",()=>{
  // Synthetic, unsigned shapes only. Actual signature verification is remote.
  const token=claims=>["eyJhbGciOiJFZERTQSJ9",Buffer.from(JSON.stringify(claims)).toString("base64url"),"c2ln"].join(".");
  for(const claims of [{a:"ro"},{p:{ro:{ns:["example"]}}}]){
    assert.equal(readOnlyCatalogToken(token(claims)),token(claims));
  }
  for(const claims of [{},{a:"rw"},{a:"ro",p:{rw:{ns:["example"]}}},{p:{ro:{},rw:{}}}]){
    assert.throws(()=>readOnlyCatalogToken(token(claims)));
  }
  assert.throws(()=>readOnlyCatalogToken("turso_pat_synthetic_example_only"));
  assert.throws(()=>readOnlyCatalogToken(""));
});
