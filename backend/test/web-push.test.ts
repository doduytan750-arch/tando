import assert from "node:assert/strict";
import {test} from "node:test";
import {generateKeyPairSync,verify} from "node:crypto";
import {createWebPushSender,webToken,decodeWebToken,pushEndpoint} from "../src/web-push";

test("Web Push allows only browser capability endpoints and authenticates an empty payload",async()=>{
  const endpoint="https://web.push.apple.com/"+"a".repeat(40);
  const token=webToken(endpoint);
  assert.equal(decodeWebToken(token)?.href,endpoint);
  for(const invalid of ["http://web.push.apple.com/"+ "a".repeat(40),
    "https://web.push.apple.com.evil.invalid/"+"a".repeat(40),
    "https://fcm.googleapis.com/other/"+ "a".repeat(40),
    endpoint+"?x=1",endpoint+"#fragment","https://127.0.0.1/"+"a".repeat(40)])
    assert.equal(pushEndpoint(invalid),null);
  const {privateKey,publicKey}=generateKeyPairSync("ec",{namedCurve:"prime256v1"});
  let status=201,calls=0,last="";
  const config=createWebPushSender(JSON.stringify(privateKey.export({format:"jwk"})),async(url,opts)=>{
    calls++;
    assert.equal(url,endpoint);assert.equal(opts?.method,"POST");assert.equal(opts?.redirect,"error");
    const headers=new Headers(opts?.headers);
    const header=headers.get("Authorization")!;
    assert.ok(header.startsWith("vapid t="));assert.equal(headers.get("TTL"),"300");
    assert.equal((opts?.body as Uint8Array).length,0);
    const [jwt,key]=header.slice(8).split(", k=");
    assert.ok(jwt&&key);assert.equal(key,config?.publicKey);
    const [head,payload,sig]=jwt!.split(".");
    assert.ok(head&&payload&&sig);
    const data=JSON.parse(Buffer.from(payload!,"base64url").toString());
    assert.equal(data.aud,"https://web.push.apple.com");
    assert.equal(data.sub,"https://tando-web-4kk.pages.dev");
    assert.ok(verify("sha256",Buffer.from(head+"."+payload),{key:publicKey,dsaEncoding:"ieee-p1363"},Buffer.from(sig!,"base64url")));
    if(last)assert.equal(header,last);last=header;
    return new Response(null,{status});
  });
  assert.ok(config);
  const message={token,notificationId:"private-order",recipientId:"private-account",channel:"CUSTOMER"};
  assert.equal(await config.sender(message),"accepted");
  status=410;assert.equal(await config.sender(message),"unregistered");
  assert.equal(await config.sender({...message,channel:"ADMIN"}),"unregistered");
  assert.equal(calls,2);
  assert.equal(createWebPushSender(undefined),null);
});
