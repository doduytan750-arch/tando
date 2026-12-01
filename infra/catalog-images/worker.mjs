const API = 'https://ik5uf7pptx22qo81b0vzfr2e.sin.prisma.build/api/v1/admin/session';
const KEY = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.jpg$/;
const TOKEN = /^[A-Za-z0-9._~%+=/-]{1,2048}$/;
const MAX = 2 * 1024 * 1024;
const noStore={'cache-control':'no-store','x-content-type-options':'nosniff'};
const json=(body,status=200)=>Response.json(body,{status,headers:noStore});
const error=(status,code)=>json({error:code},status);
const objectKey=key=>'catalog/'+key;

async function admin(req,transport) {
  const auth=req.headers.get('authorization')??'';
  if (!auth.startsWith('Bearer ') || !TOKEN.test(auth.slice(7))) return 401;
  if(req.headers.has('origin') || req.headers.has('cookie')) return 403;
  try {
    const res=await transport(API,{method:'GET',headers:{
      Authorization:auth,'X-Tando-Client':'android',Accept:'application/json',
    },redirect:'manual',signal:AbortSignal.timeout(10000)});
    if(res.status===401 || res.status===403) {await res.body?.cancel();return res.status;}
    if(res.status!==200 || res.redirected) {await res.body?.cancel();return 503;}
    const data=await res.json();
    return data?.user?.role==='ADMIN' ? 200 : 403;
  } catch {return 503;}
}
async function bounded(req,size) {
  if(!req.body) return null;
  const reader=req.body.getReader();
  const result=new Uint8Array(size);
  let offset=0;
  try {
    while(true){
      const {done,value}=await reader.read();
      if(done) break;
      if(offset+value.byteLength>size) {await reader.cancel();return null;}
      result.set(value,offset);offset+=value.byteLength;
    }
    return offset===size ? result : null;
  } finally { reader.releaseLock(); }
}
export function handler(transport=fetch) {
  return async(req,env)=>{
    try{
      const url=new URL(req.url);
      if(url.pathname==='/health'&&req.method==='GET') return json({ok:true});
      const bucket=env.IMAGES;
      if(url.pathname==='/v1/images'&&req.method==='POST'){
        const status=await admin(req,transport);
        if(status!==200) return error(status,status===401?'unauthorized':status===403?'forbidden':'auth_unavailable');
        if(req.headers.get('content-type')?.trim().toLowerCase()!=='image/jpeg') return error(415,'invalid_image');
        const length=req.headers.get('content-length')??'';
        if(!/^\d{1,7}$/.test(length)) return error(411,'invalid_image');
        const size=Number(length);
        if(size<4||size>MAX) return error(413,'invalid_image');
        const bytes=await bounded(req,size);
        if(!bytes||bytes[0]!==0xff||bytes[1]!==0xd8||bytes[2]!==0xff||bytes[size-2]!==0xff||bytes[size-1]!==0xd9)
          return error(400,'invalid_image');
        const key=crypto.randomUUID()+'.jpg';
        const stored=await bucket.put(objectKey(key),bytes,{onlyIf:{etagDoesNotMatch:'*'},
          httpMetadata:{contentType:'image/jpeg',cacheControl:'public, max-age=31536000, immutable'}});
        if(!stored||stored.size!==size) return error(503,'image_unavailable');
        return json({imageKey:key},201);
      }
      const key=url.pathname.startsWith('/v1/images/')?url.pathname.slice('/v1/images/'.length):'';
      if(KEY.test(key)&&['GET','HEAD'].includes(req.method)){
        const obj=req.method==='HEAD'?await bucket.head(objectKey(key)):await bucket.get(objectKey(key));
        if(!obj || obj.httpMetadata?.contentType!=='image/jpeg') return error(404,'not_found');
        return new Response(req.method==='HEAD'?null:obj.body,{headers:{
          'content-type':'image/jpeg','cache-control':'public, max-age=31536000, immutable',
          'x-content-type-options':'nosniff','content-security-policy':"default-src 'none'; sandbox",
          'content-length':String(obj.size),etag:obj.httpEtag,
        }});
      }
      return error(404,'not_found');
    }catch{return error(503,'image_unavailable');}
  };
}
export default {fetch:handler()};
