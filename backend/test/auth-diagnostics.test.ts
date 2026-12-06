import assert from "node:assert/strict";
import { test } from "node:test";
import { ApiError } from "../src/neon-auth";
import { loginStageRetry, traceAuth, transientAccount, transientProvider } from "../src/auth-diagnostics";

test("one shared retry for transient post-login stages, no retry for authorization or rate limit", async () => {
  const retry = loginStageRetry();
  let provider = 0, db = 0;
  assert.equal(await retry(async () => {
    if (++provider === 1) throw new ApiError(503, "auth_unavailable");
    return "identity";
  }, transientProvider), "identity");
  await assert.rejects(retry(async () => {
    db++; throw Object.assign(new Error("synthetic"), {code: "P1001"});
  }, transientAccount));
  assert.equal(db, 1);
  const next = loginStageRetry();
  assert.equal(await next(async () => {
    if (++db === 2) throw Object.assign(new Error("synthetic"), {code: "P1001"});
    return "account";
  }, transientAccount), "account");
  for (const denied of [new ApiError(401, "unauthorized"), new ApiError(429, "try_later"),
    new ApiError(403, "wrong_role"), new ApiError(409, "account_conflict"), new Error("unknown")]) {
    let calls = 0;
    await assert.rejects(loginStageRetry()(async () => { calls++; throw denied; },
      error => transientProvider(error) || transientAccount(error)));
    assert.equal(calls, 1);
  }
});

test("auth diagnostics report only fixed fields, stage timing and status, never raw errors or credentials", async () => {
  const logs: string[] = [];
  const original = console.info;
  console.info = (value: string) => { logs.push(value); };
  try {
    await assert.rejects(traceAuth("login", "android", async step => {
      await step("sign_in", async () => "secret-fixture");
      await step("local_account", async () => { throw new Error("secret-email@example.invalid"); });
    }));
  } finally { console.info = original; }
  assert.equal(logs.length, 1);
  assert.ok(!logs[0]!.includes("secret"));
  const log = JSON.parse(logs[0]!);
  assert.deepEqual(Object.keys(log).sort(), ["client","event","ms","requestId","route","stages","status"]);
  assert.equal(log.status, 503);
  assert.deepEqual(log.stages.map((s: {stage:string; ok:boolean}) => [s.stage,s.ok]),
    [["sign_in",true],["local_account",false]]);
});
