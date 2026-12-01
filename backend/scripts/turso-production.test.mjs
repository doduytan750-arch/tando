import test from "node:test";
import assert from "node:assert/strict";
import { createClient } from "@libsql/client";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { initialize, inspect, reviewedPlan, TARGET } from "./turso-production.mjs";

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
