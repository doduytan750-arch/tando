import { createPrivateKey, sign, randomUUID } from "node:crypto";
import type { PrismaClient } from "@prisma/client";

const project="tando-9835a";
const oauth="https://oauth2.googleapis.com/token";
const endpoint="https://fcm.googleapis.com/v1/projects/"+project+"/messages:send";
const scope="https://www.googleapis.com/auth/firebase.messaging";
const b64=(value:unknown)=>Buffer.from(JSON.stringify(value)).toString("base64url");
const day=24*60*60*1000;
const attemptsLimit=8;
export type PushMessage={token:string;notificationId:string;recipientId:string;channel:string};
export type PushResult="accepted"|"unregistered"|"retry";
export type PushSender=(message:PushMessage)=>Promise<PushResult>;

// The service credential stays in Prisma's encrypted input, never in CI or APK.
// Fixed Google hosts/project/scope; only a short-lived OAuth token is cached.
export function createFcmSender(raw:string|undefined,request:typeof fetch=fetch):PushSender|null {
  if(!raw?.trim())return null;
  let email:string,key:ReturnType<typeof createPrivateKey>;
  try {
    const account=JSON.parse(raw);
    if(account.type!=="service_account"||account.project_id!==project||
       typeof account.client_email!=="string"||
       !/^[A-Za-z0-9_-]+@tando-9835a\.iam\.gserviceaccount\.com$/.test(account.client_email)||
       typeof account.private_key!=="string")throw Error();
    email=account.client_email;
    key=createPrivateKey(account.private_key);
    if(key.asymmetricKeyType!=="rsa")throw Error();
  } catch {throw new Error("Invalid Firebase service account configuration");}
  let cached:{token:string;expires:number}|null=null;
  async function access(){
    if(cached&&cached.expires>Date.now()+60000)return cached.token;
    const now=Math.floor(Date.now()/1000);
    const unsigned=b64({alg:"RS256",typ:"JWT"})+"."+b64({iss:email,scope,aud:oauth,iat:now,exp:now+3600});
    const assertion=unsigned+"."+sign("RSA-SHA256",Buffer.from(unsigned),key).toString("base64url");
    const response=await request(oauth,{method:"POST",redirect:"error",signal:AbortSignal.timeout(10000),
      body:new URLSearchParams({grant_type:"urn:ietf:params:oauth:grant-type:jwt-bearer",assertion})});
    if(!response.ok){await response.body?.cancel();throw Error("FCM OAuth unavailable");}
    const data=await response.json();
    if(typeof data.access_token!=="string"||data.access_token.length>4096||
        typeof data.expires_in!=="number"||data.expires_in<60||data.expires_in>7200)
      throw Error("FCM OAuth invalid response");
    cached={token:data.access_token,expires:Date.now()+data.expires_in*1000};
    return cached.token;
  }
  return async message=>{
    try{
      const token=await access();
      // Only opaque identifiers and a channel. No order/customer/address or price
      // content is sent to the push provider or displayed on the lock screen.
      const response=await request(endpoint,{method:"POST",redirect:"error",signal:AbortSignal.timeout(12000),
        headers:{Authorization:"Bearer "+token,"Content-Type":"application/json"},
        body:JSON.stringify({message:{token:message.token,data:{notificationId:message.notificationId,
          recipientId:message.recipientId,channel:message.channel},android:{priority:"HIGH",ttl:"86400s"}}})});
      if(response.ok){await response.body?.cancel();return "accepted";}
      if(response.status===401)cached=null;
      if(response.status===404){
        const body=await response.json().catch(()=>null);
        if(body?.error?.details?.some((x:Record<string,unknown>)=>
          x["@type"]==="type.googleapis.com/google.firebase.fcm.v1.FcmError"&&x.errorCode==="UNREGISTERED"))
          return "unregistered";
      }else await response.body?.cancel();
      return "retry";
    }catch{return "retry";}
  };
}

// The inbox is durable before any push; delivery rows are a separate persistent
// outbox. Newly registered devices do not receive historical notification spam.
export async function enqueuePush(db:PrismaClient,now=new Date()){
  const cutoff=new Date(now.getTime()-7*day).toISOString();
  // Select eligible pairs using normalized timestamps, but write dates via Prisma.
  // Raw ISO text can compare differently from the adapter's DateTime representation.
  const pairs=await db.$queryRaw<{notificationId:string;deviceId:string}[]>`SELECT n."id" AS "notificationId",d."id" AS "deviceId"
    FROM "notifications" n
    JOIN "users" u ON u."id"=n."userId" AND u."active"=1
    JOIN "device_tokens" d ON d."userId"=n."userId" AND d."active"=1 AND d."channel"=u."role"
    WHERE n."kind" IN ('ORDER_NEW','ORDER_EDIT','ORDER_STATUS') AND n."readAt" IS NULL
      AND (CASE WHEN typeof(n."createdAt") IN ('integer','real') THEN julianday(n."createdAt"/1000.0,'unixepoch') ELSE julianday(n."createdAt") END)>=julianday(${cutoff})
      AND (CASE WHEN typeof(d."updatedAt") IN ('integer','real') THEN julianday(d."updatedAt"/1000.0,'unixepoch') ELSE julianday(d."updatedAt") END)
        <= (CASE WHEN typeof(n."createdAt") IN ('integer','real') THEN julianday(n."createdAt"/1000.0,'unixepoch') ELSE julianday(n."createdAt") END)
      AND NOT EXISTS (SELECT 1 FROM "push_deliveries" p WHERE p."notificationId"=n."id" AND p."deviceId"=d."id")
    ORDER BY n."createdAt",n."id",d."id" LIMIT 100`;
  for(const pair of pairs){
    try{
      await db.pushDelivery.upsert({where:{notificationId_deviceId:pair},create:{...pair,nextAttemptAt:now},update:{}});
    }catch(error){
      // Concurrent workers may race on this composite primary key. Never reset a claimed or sent delivery.
      if(!(error&&typeof error==='object'&&'code' in error&&error.code==='P2002'))throw error;
    }
  }
}
export async function deliverPushBatch(db:PrismaClient,sender:PushSender,now=new Date()){
  await enqueuePush(db,now);
  const due={state:"PENDING",nextAttemptAt:{lte:now},OR:[{leaseUntil:null},{leaseUntil:{lt:now}}]};
  const rows=await db.pushDelivery.findMany({where:due,orderBy:[{nextAttemptAt:"asc"},{notificationId:"asc"}],take:20});
  for(const row of rows){
    const lease=randomUUID();
    const where={notificationId:row.notificationId,deviceId:row.deviceId};
    const claimed=await db.pushDelivery.updateMany({where:{...where,...due},data:{leaseId:lease,
      leaseUntil:new Date(Date.now()+90000),attempts:{increment:1}}});
    if(claimed.count!==1)continue;
    const current=await db.pushDelivery.findUnique({where:{notificationId_deviceId:where},include:{
      notification:{include:{user:{select:{active:true,role:true}}}},device:true}});
    if(!current||current.leaseId!==lease)continue;
    const n=current.notification,d=current.device;
    let result:PushResult|"discard"="discard";
    if(current.attempts<=attemptsLimit && n.readAt===null && n.user.active && d.active &&
        d.userId===n.userId && d.channel===n.user.role && d.updatedAt<=n.createdAt &&
        now.getTime()-n.createdAt.getTime()<=7*day){
      try{result=await sender({token:d.token,notificationId:n.id,recipientId:n.userId,channel:d.channel});}
      catch{result="retry";}
    }
    if(result==="unregistered"){
      // A delayed provider error cannot deactivate a token that was rebound
      // or refreshed after the send started.
      await db.deviceToken.updateMany({where:{id:d.id,token:d.token,userId:d.userId,updatedAt:d.updatedAt},data:{active:false}});
    }
    const final=result==="accepted"?"SENT":result!=="retry"||current.attempts>=attemptsLimit?"DISCARDED":"PENDING";
    const backoff=Math.min(30*60*1000,30000*Math.pow(2,Math.max(0,current.attempts-1)));
    await db.pushDelivery.updateMany({where:{...where,leaseId:lease},data:{
      state:final,leaseId:null,leaseUntil:null,nextAttemptAt:new Date(Date.now()+backoff),
      ...(final==="SENT"?{sentAt:new Date()}:{})}});
  }
}
export function startPushWorker(db:PrismaClient,sender:PushSender){
  let running=false,stopped=false;
  const tick=async()=>{
    if(running||stopped)return;
    running=true;
    try{await deliverPushBatch(db,sender);}
    catch{
      // During deploy-before-migration, the new outbox table may not exist.
      // Retry on next tick; never expose raw DB errors or credentials.
      console.warn("Push outbox temporarily unavailable");
    }finally{running=false;}
  };
  const timer=setInterval(()=>void tick(),15000);
  timer.unref();
  void tick();
  return ()=>{stopped=true;clearInterval(timer);};
}
