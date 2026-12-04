import assert from "node:assert/strict";
import {test} from "node:test";
import {readFile} from "node:fs/promises";
import {runInNewContext} from "node:vm";
const source=await readFile(new URL("../../apps/mobile/web/tando_capabilities.js",import.meta.url),"utf8");
const gen="12345678-1234-4234-8234-123456789abc",replacement="abcdefab-1234-4234-8234-123456789abc";
const handle="web.customer1."+gen,next="web.customer2."+replacement;
const fence="tando.offline.generation.v1",binding="tando.push.generation.v1";
const key=Buffer.concat([Buffer.from([4]),Buffer.alloc(64,1)]).toString("base64url");
function fixture(){
  const storage=new Map([[fence,"active:"+gen]]),calls=[];
  let subscription=null,requested=false,release;
  const reg={active:{},pushManager:{
    async getSubscription(){return subscription;},
    subscribe(options){
      requested=true;calls.push("subscribe");
      assert.equal(options.userVisibleOnly,true);assert.equal(options.applicationServerKey.length,65);
      subscription={endpoint:"https://web.push.apple.com/"+"a".repeat(40),
        async unsubscribe(){calls.push("unsubscribe");subscription=null;return true;}};
      return release?release.then(()=>subscription):Promise.resolve(subscription);
    }},async getNotifications(){return [];}};
  const ctx={isSecureContext:true,PushManager:function(){},Notification:{permission:"default"},
    navigator:{serviceWorker:{getRegistration:async()=>reg,addEventListener(){}},
      locks:{request:async(_,opts,fn)=>fn({})},setAppBadge:async n=>calls.push("badge:"+n),
      clearAppBadge:async()=>calls.push("clear"),geolocation:{getCurrentPosition(ok){ok({coords:{latitude:17,longitude:106}});}}},
    localStorage:{getItem:k=>storage.get(k)??null,setItem:(k,v)=>storage.set(k,v),removeItem:k=>storage.delete(k)},
    setTimeout,clearTimeout,AbortSignal,atob,URL,location:{origin:"https://tando-web-4kk.pages.dev"},
    fetch:async(path,opts)=>{calls.push(path);assert.equal(opts.headers["X-Tando-Login-Id"],gen);return new Response(null,{status:200});}
  };
  ctx.tandoBrowserRequest=async(path,method,body,scope)=>{
    assert.equal(path,"/api/v1/me/web-push/register");assert.equal(method,"POST");
    assert.equal(JSON.parse(body).endpoint,subscription.endpoint);
    if(!ctx.tandoWebPushRegisterAllowed(scope))return JSON.stringify({status:409});
    calls.push("register");return JSON.stringify({status:200,body:{ok:true}});
  };
  runInNewContext(source,ctx);
  return {ctx,storage,calls,requested:()=>requested,delay(p){release=p;}};
}
test("prepare never prompts; explicit tap subscribes immediately; logout clears matching generation",async()=>{
  const {ctx,storage,calls,requested}=fixture();
  assert.equal(await ctx.tandoWebPushPrepare(handle,key),"ready");
  assert.equal(requested(),false);
  const enable=ctx.tandoWebPushEnable(handle);
  assert.equal(requested(),true);
  assert.equal(await enable,"enabled");
  assert.equal(storage.get(binding),gen);
  await ctx.tandoWebBadge(handle,7);
  assert.ok(calls.includes("badge:7"));
  storage.set(fence,"blocked:"+gen);
  await ctx.tandoWebPushCleanup("logout",handle);
  assert.ok(calls.includes("/api/v1/me/web-push/revoke"));
  assert.ok(calls.includes("unsubscribe"));
  assert.ok(!storage.has(binding));
  assert.equal(await ctx.tandoWebBadge(handle,99),"not_ready");
});
test("a stale tap cannot register or revoke a replacement login",async()=>{
  const f=fixture(),{ctx,storage,calls}=f;
  assert.equal(await ctx.tandoWebPushPrepare(handle,key),"ready");
  let finish;
  f.delay(new Promise(r=>{finish=r;}));
  const enable=ctx.tandoWebPushEnable(handle);
  storage.set(fence,"active:"+replacement);storage.set(binding,replacement);
  finish();
  assert.equal(await enable,"session_changed");
  assert.equal(ctx.tandoWebPushRegisterAllowed(handle),false);
  assert.equal(ctx.tandoWebPushRegisterAllowed(next),true);
  await ctx.tandoWebPushCleanup("logout",handle);
  assert.equal(storage.get(binding),replacement);
  assert.ok(!calls.includes("register")&&!calls.includes("unsubscribe"));
});
test("browser location and unsupported sharing fallback are explicit",async()=>{
  const {ctx}=fixture();
  assert.equal(ctx.tandoWebCapability("location"),true);
  assert.deepEqual(JSON.parse(await ctx.tandoWebLocation()),{latitude:17,longitude:106});
  assert.equal(await ctx.tandoWebShare("receipt",false),"unsupported");
  ctx.navigator.share=async()=>{throw Object.assign(Error("cancel"),{name:"AbortError"});};
  assert.equal(await ctx.tandoWebShare("receipt",false),"cancelled");
});
