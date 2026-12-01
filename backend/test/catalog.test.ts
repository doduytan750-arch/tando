import assert from "node:assert/strict";
import {once} from "node:events";
import {test} from "node:test";
import {createDb} from "../src/db";
import {readConfig} from "../src/config";
import {createApi} from "../src/server";
import {createAuthRoutes} from "../src/auth-routes";
import {NeonAuth} from "../src/neon-auth";

test("catalog enforces roles, independent variant pricing, stable SKUs and customer visibility",async()=>{
  const runtime=readConfig(process.env); assert.ok(runtime.url.startsWith("file:"));
  const db=createDb(runtime);
  const prefix="LOT04TEST";
  const provider=new NeonAuth({baseUrl:"https://ep-example.neonauth.c-2.us-east-2.aws.neon.tech/neondb/auth",origin:"https://app.example.invalid"},async(_url,init)=>{
    const key=new Headers(init?.headers).get("cookie")?.split("=")[1]?.split(".")[0];
    if(key!=="admin"&&key!=="customer") return Response.json(null);
    return Response.json({user:{id:prefix+key,email:key+"@lot04.example.invalid",name:key,emailVerified:true},
      session:{userId:prefix+key,expiresAt:new Date(Date.now()+60000).toISOString()}});
  });
  const server=createApi(async()=>{},createAuthRoutes(db,provider));
  server.listen(0,"127.0.0.1");await once(server,"listening");
  const address=server.address();assert.ok(address&&typeof address!=="string");
  const root="http://127.0.0.1:"+address.port+"/api/v1";
  async function call(path:string,key:string|undefined,method="GET",body?:object){
    return fetch(root+path,{method,headers:{"X-Tando-Client":"android",...(key?{Authorization:"Bearer "+key+".signed"}:{}),...(body?{"Content-Type":"application/json"}:{})},...(body?{body:JSON.stringify(body)}:{})});
  }
  try{
    await db.user.create({data:{authSubject:prefix+"admin",email:"admin@lot04.example.invalid",role:"ADMIN"}});
    assert.equal((await call("/catalog/groups",undefined)).status,401);
    assert.equal((await call("/admin/catalog/groups","customer")).status,403);
    const group=await call("/admin/catalog/groups","admin","POST",{name:prefix,active:true,sortOrder:0});
    assert.equal(group.status,201);const gid=(await group.json()).group.id;
    const duplicate=await call("/admin/catalog/groups","admin","POST",{name:prefix,active:true,sortOrder:0});
    assert.equal(duplicate.status,400);
    assert.deepEqual(await duplicate.json(),{error:"duplicate_group"});
    const other=await call("/admin/catalog/groups","admin","POST",{name:prefix+"-OTHER",active:true,sortOrder:1});
    assert.equal(other.status,201);
    const otherId=(await other.json()).group.id;
    const rename=await call("/admin/catalog/groups/"+otherId,"admin","PUT",{name:prefix,active:true,sortOrder:1});
    assert.equal(rename.status,400);
    assert.deepEqual(await rename.json(),{error:"duplicate_group"});
    assert.equal((await db.productGroup.findUniqueOrThrow({where:{id:otherId}})).name,prefix+"-OTHER");
    const input={groupId:gid,sku:prefix+"-P",name:"Synthetic syrup",unit:"Chai",priceVnd:95000,active:true,description:"Synthetic",optionName1:"Flavor",optionName2:null,variants:[
      {sku:prefix+"-A",value1:"A",value2:"",priceOverrideVnd:null,active:true},
      {sku:prefix+"-B",value1:"B",value2:"",priceOverrideVnd:110000,active:true},
      {sku:prefix+"-C",value1:"C",value2:"",priceOverrideVnd:120000,active:false},
    ]};
    assert.equal((await call("/admin/catalog/products","customer","POST",input)).status,403);
    assert.equal((await call("/admin/catalog/products","admin","POST",{...input,priceVnd:1.5})).status,400);
    assert.equal((await call("/admin/catalog/products","admin","POST",{...input,imageKey:"https://example.invalid/a.jpg"})).status,400);
    const created=await call("/admin/catalog/products","admin","POST",input);
    assert.equal(created.status,201);const saved=(await created.json()).product;
    const search=await call("/catalog/products/search","customer","POST",{query:"",groupId:gid,offset:0});
    assert.equal(search.status,200);const p=(await search.json()).products[0];
    assert.equal(p.minPriceVnd,95000);assert.equal(p.maxPriceVnd,110000);
    const detail=await call("/catalog/products/"+saved.id,"customer");
    const variants=(await detail.json()).product.variants;
    assert.equal(variants.length,2);assert.equal(variants[0].priceVnd,95000);assert.equal(variants[1].priceVnd,110000);
    assert.equal((await call("/admin/catalog/products/"+saved.id,"admin","PUT",{...input,variants:[]})).status,400);
    const updated={...input,priceVnd:99000,variants:input.variants.map((v,i)=>({...v,id:saved.variants[i].id,active:false}))};
    assert.equal((await call("/admin/catalog/products/"+saved.id,"admin","PUT",updated)).status,200);
    assert.equal((await call("/catalog/products/"+saved.id,"customer")).status,404);
    assert.equal((await call("/admin/catalog/products","admin","POST",{...input,sku:prefix+"-A",optionName1:null,variants:[]})).status,400);
    const single=await call("/admin/catalog/products","admin","POST",{...input,sku:prefix+"-S",optionName1:null,variants:[]});
    assert.equal(single.status,201);
    // A baseline-schema product can predate the uppercase/format rules.
    // Editing price or availability cannot rewrite its stable SKU.
    const legacySku=prefix+"-legacy";
    const legacy=await db.product.create({data:{groupId:gid,sku:legacySku,name:"Legacy product",unit:"Chai",priceVnd:123n}});
    const legacyInput={...input,sku:legacySku,name:"Legacy product",priceVnd:456,
      optionName1:null,optionName2:null,variants:[],active:false};
    const legacyUpdate=await call("/admin/catalog/products/"+legacy.id,"admin","PUT",legacyInput);
    assert.equal(legacyUpdate.status,200);
    assert.equal((await legacyUpdate.json()).product.sku,legacySku);
    const unchangedSku=await db.product.findUniqueOrThrow({where:{id:legacy.id}});
    assert.equal(unchangedSku.sku,legacySku);
    assert.equal(unchangedSku.priceVnd,456n);
    assert.equal(unchangedSku.active,false);
    const changedSku=await call("/admin/catalog/products/"+legacy.id,"admin","PUT",{...legacyInput,sku:legacySku.toUpperCase()});
    assert.equal(changedSku.status,400);
    assert.deepEqual(await changedSku.json(),{error:"sku_immutable"});
    assert.equal((await db.product.findUniqueOrThrow({where:{id:legacy.id}})).sku,legacySku);
    const normalized=await call("/admin/catalog/products","admin","POST",{...legacyInput,sku:prefix+"-new",active:true});
    assert.equal(normalized.status,201);
    assert.equal((await normalized.json()).product.sku,prefix+"-NEW");
    assert.equal((await call("/admin/catalog/groups/"+gid,"admin","PUT",{name:prefix,active:false,sortOrder:0})).status,200);
    assert.deepEqual((await (await call("/catalog/products/search","customer","POST",{query:"",groupId:gid,offset:0})).json()).products,[]);
  }finally{
    await new Promise<void>((resolve,reject)=>server.close(e=>e?reject(e):resolve()));
    await db.productVariant.deleteMany({where:{sku:{startsWith:prefix}}});
    await db.product.deleteMany({where:{sku:{startsWith:prefix}}});
    await db.productGroup.deleteMany({where:{name:{startsWith:prefix}}});
    await db.customer.deleteMany({where:{user:{authSubject:{startsWith:prefix}}}});
    await db.user.deleteMany({where:{authSubject:{startsWith:prefix}}});
    await db.$disconnect();
  }
});
