import test from "node:test";
import assert from "node:assert/strict";
import { createClient } from "@libsql/client";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { initialize, inspect, reviewedPlan, TARGET, safeDiagnostic, probeHttp, runMaintenance, databaseToken, classifyHttpBody } from "./turso-production.mjs";

async function local(run) {
  const dir = await mkdtemp(join(tmpdir(), "tando-baseline-"));
  const db = createClient({url: pathToFileURL(join(dir, "test.db")).href});
  try { await run(db); } finally { db.close(); await rm(dir, {recursive:true, force:true}); }
}

test("reviewed baseline is pinned to the original schema and fixed target", () => {
  assert.equal(TARGET, "https://tan-do-tando.aws-ap-southeast-1.turso.io");
  const plan = reviewedPlan();
  assert.equal(plan.schema.filter(x => x.type === "table").length, 11);
  assert.match(plan.sha256, /^[0-9a-f]{64}$/);
});

test("initialize only an empty local database, verify exact DDL, and reject reruns", async () => local(async db => {
  assert.deepEqual(await inspect(db), {state:"EMPTY", objects:0});
  const result = await initialize(db);
  assert.equal(result.state, "INITIALIZED");
  assert.equal((await inspect(db)).state, "INITIALIZED");
  await assert.rejects(initialize(db), /schema is not empty/);
  assert.equal((await db.execute('SELECT count(*) AS n FROM "users"')).rows[0].n, 0);
}));

test("refuse every nonempty schema and preserve existing data", async () => local(async db => {
  await db.execute("CREATE TABLE existing (id INTEGER PRIMARY KEY)");
  await db.execute("INSERT INTO existing VALUES (42)");
  assert.equal((await inspect(db)).state, "NONEMPTY_OR_DIFFERENT");
  await assert.rejects(initialize(db), /schema is not empty/);
  assert.equal((await db.execute("SELECT id FROM existing")).rows[0].id, 42);
}));

test("a failed DDL statement rolls back all prior DDL", async () => local(async db => {
  const plan = reviewedPlan();
  await assert.rejects(initialize(db, {...plan, steps:[...plan.steps, "CREATE TABLE \"users\" (id TEXT)"]}));
  assert.deepEqual(await inspect(db), {state:"EMPTY", objects:0});
}));

test("inspect refuses a changed schema or receipt", async () => local(async db => {
  await initialize(db);
  await db.execute("UPDATE tando_schema_migrations SET sha256='wrong'");
  assert.equal((await inspect(db)).state, "RECEIPT_MISMATCH");
  await db.execute("ALTER TABLE users ADD COLUMN extra TEXT");
  assert.equal((await inspect(db)).state, "NONEMPTY_OR_DIFFERENT");
}));

test("an internal sqlite_sequence alone is not a fresh empty database", async () => local(async db => {
  await db.execute("CREATE TABLE previous (id INTEGER PRIMARY KEY AUTOINCREMENT)");
  await db.execute("INSERT INTO previous DEFAULT VALUES");
  await db.execute("DROP TABLE previous");
  assert.equal((await inspect(db)).state, "NONEMPTY_OR_DIFFERENT");
  await assert.rejects(initialize(db), /schema is not empty/);
}));

test("one-shot owner initialization is safe to repeat after a confirmed commit", async () => local(async db => {
  assert.equal((await runMaintenance(db, "initialize-empty")).state, "INITIALIZED");
  assert.equal((await runMaintenance(db, "initialize-empty")).state, "INITIALIZED");
}));

test("diagnostics reveal only approved status labels, not arbitrary upstream strings", () => {
  const secret = "do-not-log-this-secret";
  const err = Object.assign(new Error("SERVER_ERROR: Server returned HTTP status 401: " + secret), {
    code: "SERVER_ERROR", cause: {code:"ENOTFOUND", message: secret}
  });
  assert.equal(safeDiagnostic(err), "SERVER_ERROR, HTTP_401, ENOTFOUND");
  assert.equal(safeDiagnostic({code:secret,message:secret}), "UNCLASSIFIED");
});

test("HTTP probe is read-only, fixed-origin and suppresses credentials and response bodies", async () => {
  const token = "synthetic-token";
  const status = await probeHttp(token, async (url, options) => {
    assert.equal(url, TARGET + "/v2/pipeline");
    assert.equal(options.redirect, "error");
    assert.equal(options.headers.Authorization, "Bearer " + token);
    assert.equal(JSON.parse(options.body).requests[0].stmt.sql, "SELECT 1 AS probe");
    return new Response("never print this body", {status:401});
  });
  assert.equal(status, "HTTP_401_UNCLASSIFIED");
  assert.equal(await probeHttp(token, async () => Response.json({results:[{
    type:"ok",response:{type:"execute",result:{rows:[[{type:"integer",value:"1"}]]}}
  }]})), "HTTP_SELECT_1_OK");
});

test("normalizes only known pasted credential wrappers and never logs token", () => {
  const jwt = "eyJhIjoiYiJ9.eyJzY29wZSI6ImRiIn0.signature";
  assert.equal(databaseToken(jwt), jwt);
  assert.equal(databaseToken('"' + jwt + '"'), jwt);
  assert.equal(databaseToken("'Bearer " + jwt + "'"), jwt);
  assert.equal(databaseToken("Bearer " + jwt), jwt);
  assert.throws(() => databaseToken("turso_pat_example"), /database JWT shape/);
  assert.throws(() => databaseToken(""), /secret is missing/);
});

test("safe HTTP error category classifies authentication versus request shape without printing body", async () => {
  assert.equal(classifyHttpBody({error: "Invalid JWT: secret eyJfake"}), "AUTH_TOKEN");
  assert.equal(classifyHttpBody({error: "Invalid request baton"}), "PROTOCOL_REQUEST");
  assert.equal(classifyHttpBody({error: "Unknown database name"}), "DATABASE_TARGET");
  assert.equal(classifyHttpBody({error: "some secret value"}), "UNCLASSIFIED");
  const result = await probeHttp("synthetic-token", async () =>
    Response.json({error: "Invalid JWT: sensitive-value"}, {status:400}), "v3");
  assert.equal(result, "HTTP_400_AUTH_TOKEN");
});

test("read-only HTTP v3 probe never changes host or SQL", async () => {
  const status = await probeHttp("synthetic-token", async (url, opts) => {
    assert.equal(url, TARGET + "/v3/pipeline");
    assert.equal(opts.redirect, "error");
    assert.equal(JSON.parse(opts.body).requests[0].stmt.sql, "SELECT 1 AS probe");
    return Response.json({error:"Unexpected request shape"}, {status:400});
  }, "v3");
  assert.equal(status, "HTTP_400_PROTOCOL_REQUEST");
});
