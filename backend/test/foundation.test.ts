import assert from "node:assert/strict";
import { test } from "node:test";
import { once } from "node:events";
import { readConfig } from "../src/config";
import { createApi } from "../src/server";
import { createDb } from "../src/db";

test("production config refuses local DB, missing token and invalid port", () => {
  assert.throws(() => readConfig({NODE_ENV:"production",TURSO_DATABASE_URL:"file:local.db"}));
  assert.throws(() => readConfig({NODE_ENV:"production",TURSO_DATABASE_URL:"libsql://example.invalid"}));
  assert.throws(() => readConfig({TURSO_DATABASE_URL:"file:local.db",PORT:"0"}));
  assert.throws(() => readConfig({TURSO_DATABASE_URL:"libsql://example.invalid",TURSO_AUTH_TOKEN:"synthetic"}));
  assert.equal(readConfig({NODE_ENV:"production",TURSO_DATABASE_URL:"libsql://example.invalid",TURSO_AUTH_TOKEN:"synthetic"}).port,8080);
});

test("HTTP liveness, readiness, closed routes and method guards", async () => {
  let healthy = true;
  const server = createApi(async () => { if (!healthy) throw new Error("unavailable"); });
  server.listen(0,"127.0.0.1");
  await once(server,"listening");
  const addr = server.address();
  assert.ok(addr && typeof addr !== "string");
  const base = "http://127.0.0.1:"+addr.port;
  try {
    assert.equal((await fetch(base+"/healthz")).status,200);
    assert.equal((await fetch(base+"/readyz")).status,200);
    healthy=false;
    const failed=await fetch(base+"/readyz");
    assert.equal(failed.status,503);
    assert.deepEqual(await failed.json(),{status:"not_ready"});
    assert.equal((await fetch(base+"/api/v1/orders")).status,404);
    assert.equal((await fetch(base+"/healthz",{method:"POST"})).status,405);
  } finally {
    await new Promise<void>((resolve,reject) => server.close(err=>err?reject(err):resolve()));
  }
});

test("libSQL adapter reads migrated SQLite and enforces unique subject", async () => {
  const config=readConfig(process.env);
  assert.ok(config.url.startsWith("file:"),"tests may use only disposable file DB");
  const db=createDb(config);
  try {
    await db.$queryRaw`SELECT 1 FROM "users" LIMIT 1`;
    const user=await db.user.create({data:{email:"lot00-test@example.invalid",authSubject:"lot00-test"}});
    assert.equal(user.role,"CUSTOMER");
    await assert.rejects(db.user.create({data:{email:"duplicate@example.invalid",authSubject:"lot00-test"}}));
    await db.user.delete({where:{id:user.id}});
  } finally { await db.$disconnect(); }
});
