import assert from "node:assert/strict";
import {test} from "node:test";
import {newOrderCode,withOrderCode} from "../src/order-code";

const conflict={code:"P2002",meta:{modelName:"Order",target:["code"]}};
test("short code is canonical and uses an unambiguous alphabet",()=>{
  for(let i=0;i<64;i++)assert.match(newOrderCode(),/^DH-[0-9A-HJKMNP-TV-Z]{12}$/);
});

test("only an explicitly identified code collision retries the transaction",async()=>{
  let attempts=0,replays=0;
  const result=await withOrderCode(async code=>{
    attempts++;
    assert.match(code,/^DH-[0-9A-HJKMNP-TV-Z]{12}$/);
    if(attempts===1)throw conflict;
    return code;
  },async()=>{replays++;return null;});
  assert.match(result,/^DH-[0-9A-HJKMNP-TV-Z]{12}$/);
  assert.equal(attempts,2);assert.equal(replays,1);
  attempts=0;
  await assert.rejects(withOrderCode(async()=>{attempts++;throw conflict;},async()=>null),e=>e===conflict);
  assert.equal(attempts,3);
  const other={code:"P2002",meta:{modelName:"Order",target:["customerId","idempotencyKey"]}};
  attempts=0;
  await assert.rejects(withOrderCode(async()=>{attempts++;throw other;},async()=>null),e=>e===other);
  assert.equal(attempts,1);
});

test("a committed replay wins before any retry, including on a code conflict",async()=>{
  let attempts=0;
  const original={id:"saved",code:"DH-legacy-uuid"};
  const result=await withOrderCode(async()=>{attempts++;throw conflict;},async()=>original);
  assert.deepEqual(result,original);
  assert.equal(attempts,1);
});
