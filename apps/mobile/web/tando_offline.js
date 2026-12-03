// Customer-only local data. Never store credentials or arbitrary API responses.
(() => {
  const DB="tando-customer-offline", VERSION=1, SCHEMA=1;
  const scopePattern=/^web\.[A-Za-z0-9_-]{1,100}\.[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
  const idPattern=/^[A-Za-z0-9_-]{1,100}$/;
  const DAY=86400000;
  const limits={catalog:4*1024*1024,groups:128*1024,draft:64*1024};
  const ttl={catalog:DAY,groups:DAY,draft:7*DAY};
  const empty=()=>({version:null,items:[],claimed:false});
  const status=(state,value=null)=>({state,value});
  const text=(v,n)=>typeof v==="string"&&v.length<=n;
  const id=v=>typeof v==="string"&&idPattern.test(v);
  const integer=(v,min,max)=>Number.isSafeInteger(v)&&v>=min&&v<=max;
  const price=v=>integer(v,0,1000000000000);
  const record=v=>v&&typeof v==="object"&&!Array.isArray(v);
  const exact=(v,keys)=>record(v)&&Object.keys(v).every(k=>keys.includes(k));
  const image=v=>v===null||text(v,256);
  const variantKeys=["id","sku","value1","value2","active","priceVnd"];
  const productKeys=["id","groupId","groupName","sku","name","unit","active","imageKey","priceVnd",
    "minPriceVnd","maxPriceVnd","hasVariants","groupActive","sellableMinPriceVnd","sellableMaxPriceVnd","searchVariants"];
  function catalog(v){
    return Array.isArray(v)&&v.length<=5000&&v.every(p=>exact(p,productKeys)&&id(p.id)&&id(p.groupId)&&
      text(p.groupName,120)&&text(p.sku,512)&&text(p.name,160)&&text(p.unit,40)&&p.active===true&&
      p.groupActive===true&&image(p.imageKey)&&price(p.priceVnd)&&price(p.minPriceVnd)&&price(p.maxPriceVnd)&&
      price(p.sellableMinPriceVnd)&&price(p.sellableMaxPriceVnd)&&typeof p.hasVariants==="boolean"&&
      Array.isArray(p.searchVariants)&&p.searchVariants.length<=40&&p.hasVariants===(p.searchVariants.length>0)&&
      p.searchVariants.every(x=>exact(x,variantKeys)&&id(x.id)&&text(x.sku,512)&&text(x.value1,60)&&
        (x.value2===null||text(x.value2,60))&&x.active===true&&price(x.priceVnd)));
  }
  function groups(v){
    return Array.isArray(v)&&v.length<=300&&v.every(g=>exact(g,["id","name","active","sortOrder"])&&
      id(g.id)&&text(g.name,120)&&g.active===true&&integer(g.sortOrder,0,100000));
  }
  const itemKeys=["productId","variantId","quantity","name","variantName"];
  function items(v){
    return Array.isArray(v)&&v.length<=40&&v.every(x=>exact(x,itemKeys)&&id(x.productId)&&
      (x.variantId===null||id(x.variantId))&&integer(x.quantity,1,999)&&text(x.name,160)&&text(x.variantName,180))&&
      new Set(v.map(x=>JSON.stringify([x.productId,x.variantId]))).size===v.length;
  }
  const valid=(key,v)=>key==="catalog"?catalog(v):key==="groups"?groups(v):
    key==="draft"&&exact(v,["version","items","claimed"])&&typeof v.version==="string"&&text(v.version,64)&&
    (v.claimed===undefined||typeof v.claimed==="boolean")&&items(v.items);
  const sizeOk=(key,v)=>new TextEncoder().encode(JSON.stringify(v)).length<=limits[key];
  let opening;
  function database(){
    if(opening)return opening;
    opening=new Promise((resolve,reject)=>{
      let req,finished=false;
      const timer=setTimeout(()=>{finished=true;reject(Error("open timeout"));},1200);
      try{req=indexedDB.open(DB,VERSION);}catch(e){clearTimeout(timer);reject(e);return;}
      req.onupgradeneeded=()=>{if(!req.result.objectStoreNames.contains("records"))req.result.createObjectStore("records",{keyPath:"key"});};
      req.onerror=req.onblocked=()=>{clearTimeout(timer);finished=true;reject(Error("open unavailable"));};
      req.onsuccess=()=>{
        clearTimeout(timer);
        if(finished){req.result.close();return;}
        const db=req.result;
        db.onversionchange=()=>{db.close();opening=undefined;};
        resolve(db);
      };
    }).catch(e=>{opening=undefined;throw e;});
    return opening;
  }
  function request(req){return new Promise((resolve,reject)=>{req.onsuccess=()=>resolve(req.result);req.onerror=()=>reject(req.error);});}
  function entry(scope,key,value){
    const savedAt=Date.now();
    return {key,scope,schema:SCHEMA,savedAt,expiresAt:savedAt+ttl[key],value};
  }
  function usable(e,scope,key,now){
    return e&&e.scope===scope&&e.schema===SCHEMA&&Number.isSafeInteger(e.savedAt)&&
      e.savedAt<=now&&e.expiresAt===e.savedAt+ttl[key]&&e.expiresAt>now&&valid(key,e.value)&&sizeOk(key,e.value);
  }
  async function operate(op,scope,key,payload){
    if(op==="purgeAbsent"?scope!==null:typeof scope!=="string"||!scopePattern.test(scope))return status("blocked");
    let db;
    try{db=await database();}catch{return status("disabled");}
    let tx;
    try{tx=db.transaction("records","readwrite");}catch{return status("disabled");}
    const store=tx.objectStore("records");
    let result=status("error"), abortState="error";
    return new Promise(resolve=>{
      const timer=setTimeout(()=>{try{tx.abort();}catch{}},1800);
      const finish=value=>{clearTimeout(timer);resolve(value);};
      tx.oncomplete=()=>finish(result);
      tx.onabort=()=>finish(status(tx.error?.name==="QuotaExceededError"?"quota":abortState));
      // Preserve the request error while allowing the transaction's default
      // atomic abort, rather than converting a quota error to AbortError.
      tx.onerror=event=>{if(event.target?.error?.name==="QuotaExceededError")abortState="quota";};
      (async()=>{
        const meta=await request(store.get("@scope"));
        if(op==="purgeAbsent"){
          // Called only while the same-origin cookie lock is held and the
          // edge has confirmed no session. Preserve a tombstone for old tabs.
          await request(store.clear());
          await request(store.put({key:"@scope",scope:meta?.scope??null,blocked:true}));
          result=status("ok");return;
        }
        if(op==="activate"){
          if(meta?.scope===scope){result=status(meta.blocked?"blocked":"ok");return;}
          await request(store.clear());
          await request(store.put({key:"@scope",scope,blocked:false}));
          result=status("ok");return;
        }
        if(op==="purge"){
          // A late logout cannot remove a replacement sign-in's data.
          if(!meta||meta.scope===scope){
            await request(store.clear());
            await request(store.put({key:"@scope",scope,blocked:true}));
          }
          result=status("ok");return;
        }
        if(!meta){result=status("disabled");return;}
        if(meta.scope!==scope||meta.blocked){result=status("blocked");return;}
        if(!Object.hasOwn(limits,key)){result=status("error");return;}
        let old=await request(store.get(key));
        if(!usable(old,scope,key,Date.now())){
          if(old)await request(store.delete(key));
          old=null;
        }
        if(op==="read"){result=status("ok",old?{savedAt:old.savedAt,data:old.value}:null);return;}
        if(op==="write"&&key!=="draft"){
          if(!valid(key,payload)||!sizeOk(key,payload)){result=status("too_large");return;}
          const saved=entry(scope,key,payload);
          await request(store.put(saved));result=status("ok",saved.savedAt);return;
        }
        if(key!=="draft"){result=status("error");return;}
        const draft=old?.value??empty();
        if(op==="draftClear"){
          if(!record(payload)||payload.version!==draft.version){result=status("conflict");return;}
          // Delete rather than allocate a new record (also avoids quota on clear).
          if(old)await request(store.delete("draft"));
          result=status("ok");return;
        }
        if(op==="draftClaim"){
          if(!old||draft.claimed===true||!record(payload)||payload.version!==draft.version||draft.items.length===0){
            result=status("conflict");return;
          }
          // Exactly one tab may claim the selected revision. A new revision
          // remains locked even if the server response or tab is lost.
          const value={version:crypto.randomUUID(),items:draft.items,claimed:true};
          await request(store.put(entry(scope,"draft",value)));
          result=status("ok",value);return;
        }
        if(draft.claimed===true){result=status("claimed");return;}
        let next;
        if(op==="draftAdd"&&items(payload)){
          next=draft.items.map(x=>({...x}));
          for(const item of payload){
            const existing=next.find(x=>x.productId===item.productId&&x.variantId===item.variantId);
            if(existing)existing.quantity+=item.quantity;else next.push({...item});
          }
        }else if(op==="draftReplace"&&record(payload)&&items(payload.items)){
          if(payload.version!==draft.version){result=status("conflict");return;}
          next=payload.items;
        }else{result=status("error");return;}
        if(!items(next)){result=status("limit");return;}
        const value={version:crypto.randomUUID(),items:next,claimed:false};
        if(!sizeOk("draft",value)){result=status("limit");return;}
        await request(store.put(entry(scope,"draft",value)));
        result=status("ok",value);
      })().catch(error=>{
        if(error?.name==="QuotaExceededError")abortState="quota";
        try{tx.abort();}catch{}
      });
    });
  }
  globalThis.tandoOfflineRequest=async(op,scope,key,payload)=>{
    try{return JSON.stringify(await operate(op,scope,key,payload==null?null:JSON.parse(payload)));}
    catch{return JSON.stringify(status("error"));}
  };
})();
