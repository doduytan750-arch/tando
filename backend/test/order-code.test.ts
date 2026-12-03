import assert from "node:assert/strict";
import {test} from "node:test";
import {formatOrderCode,withOrderCode} from "../src/order-code";

const conflict={code:"P2002",meta:{modelName:"Order",target:["code"]}};
test("numeric codes are compact, grow without reset and reject overflow",()=>{
  assert.equal(formatOrderCode(1),"DH-000001");
  assert.equal(formatOrderCode(999999),"DH-999999");
  assert.equal(formatOrderCode(1000000),"DH-1000000");
  assert.equal(formatOrderCode(99999999999),"DH-99999999999");
  for(const n of [0,-1,1.5,100000000000,NaN])assert.throws(()=>formatOrderCode(n));
});

test("only explicit code collisions or write conflicts retry allocation",async()=>{
  for(const failure of [conflict,{code:"P2034"},{code:"P2010",meta:{code:"SQLITE_BUSY"}},
    {code:"P2010",meta:{driverAdapterError:{cause:{kind:"SocketTimeout",originalCode:"SQLITE_BUSY"}}}},
    {code:"P1008",meta:{driverAdapterError:{cause:{kind:"SocketTimeout",originalCode:"SQLITE_BUSY_SNAPSHOT"}}}},
    {code:"P2010",meta:{driverAdapterError:{cause:{code:517}}}}]){
    let attempts=0,replays=0;
    const result=await withOrderCode(async()=>{
      attempts++;
      if(attempts===1)throw failure;
      return formatOrderCode(attempts);
    },async()=>{replays++;return null;});
    assert.equal(result,"DH-000002");
    assert.equal(attempts,2);assert.equal(replays,1);
  }
  let attempts=0;
  await assert.rejects(withOrderCode(async()=>{attempts++;throw conflict;},async()=>null),e=>e===conflict);
  assert.equal(attempts,3);
  const other={code:"P2002",meta:{modelName:"Order",target:["customerId","idempotencyKey"]}};
  attempts=0;
  await assert.rejects(withOrderCode(async()=>{attempts++;throw other;},async()=>null),e=>e===other);
  assert.equal(attempts,1);
  for(const failure of [{code:"P1008"},{code:"P1008",meta:{driverAdapterError:{cause:{kind:"SocketTimeout",originalCode:"ETIMEDOUT"}}}},
    {code:"P2010",meta:{driverAdapterError:{cause:{originalCode:"SQLITE_ERROR"}}}}]){
    let calls=0,checks=0;
    await assert.rejects(withOrderCode(async()=>{calls++;throw failure;},async()=>{checks++;return null;}),e=>e===failure);
    assert.equal(calls,1);assert.equal(checks,1);
  }
});

test("a committed replay wins before any retry, including on a code conflict",async()=>{
  let attempts=0;
  const original={id:"saved",code:"DH-legacy-uuid"};
  const result=await withOrderCode(async()=>{attempts++;throw conflict;},async()=>original);
  assert.deepEqual(result,original);
  assert.equal(attempts,1);
});
