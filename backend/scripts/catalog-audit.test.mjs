import test from "node:test";
import assert from "node:assert/strict";
import { auditCatalogRows } from "./catalog-audit.mjs";
import { launchCatalogAudit, TARGET } from "./turso-production.mjs";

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
test("Dart whitespace cannot silently change an existing option or variant identity",()=>{
  const result=auditCatalogRows([group],[product],[{...detail,optionName2:"\u0085"}],[variant]);
  assert.equal(result.problems.optionsWouldChange,1);
  assert.equal(result.appBlockedProducts,0);
  assert.equal(result.appOrApiBlockedProducts,1);
  const padded=auditCatalogRows([group],[product],[detail],[{...variant,value1:"\u0085A"}]);
  assert.equal(padded.problems.variantLabelsWouldChange,1);
  assert.equal(padded.appOrApiBlockedProducts,1);
});
function expectChild(expected){
  return (exe,args,opts)=>{
    assert.equal(exe,process.execPath);
    assert.equal(args.length,1);
    assert.ok(args[0].endsWith("/catalog-audit.mjs")||args[0].endsWith("\\catalog-audit.mjs"));
    assert.deepEqual(opts.env,{});
    assert.equal(opts.input,expected);
    assert.deepEqual(opts.stdio,["pipe","inherit","inherit"]);
    return {status:0};
  };
}
test("catalog launcher reuses existing database JWT without platform exchange",async()=>{
  const jwt="header.payload.signature";
  let closed=0;
  await launchCatalogAudit(jwt,{
    request:async()=>{throw new Error("Unexpected platform call");},
    clientFactory:opts=>{
      assert.deepEqual(opts,{url:TARGET,authToken:jwt});
      return {execute:async sql=>{assert.equal(sql,"SELECT 1 AS probe");return {rows:[{probe:1}]};},close:()=>{closed++;}};
    },
    spawn:expectChild(jwt),
  });
  assert.equal(closed,1);
});
test("both platform token forms mint read-only; child receives only the database JWT",async()=>{
  const paths=[];
  const base="https://api.turso.tech/v1/organizations/tando/databases/tan-do";
  const request=async (url,opts)=>{
    paths.push([url,opts.method]);
    return opts.method==="GET"
      ? Response.json({database:{Name:"tan-do",Hostname:new URL(TARGET).hostname,block_writes:true}})
      : Response.json({jwt:"new.header.signature"});
  };
  for(const raw of ["turso_pat_"+"a".repeat(32),"header.payload.signature"]){
    paths.length=0;
    await launchCatalogAudit(raw,{request,clientFactory:()=>({
      execute:async()=>{throw Object.assign(new Error("Server returned HTTP status 400"),{code:"SERVER_ERROR"});},
      close:()=>{}
    }),spawn:expectChild("new.header.signature")});
    assert.deepEqual(paths,[[base,"GET"],[base+"/auth/tokens?expiration=1h&authorization=read-only","POST"]]);
  }
});
test("missing credentials never launch audit; nonzero child status fails",async()=>{
  let called=0;
  await assert.rejects(launchCatalogAudit("",{request:async()=>{called++;},spawn:()=>{called++;}}));
  assert.equal(called,0);
  await assert.rejects(launchCatalogAudit("header.payload.signature",{
    clientFactory:()=>({execute:async()=>({rows:[{probe:1}]}),close:()=>{}}),
    spawn:()=>({status:1}),
  }),/audit did not complete/);
});
