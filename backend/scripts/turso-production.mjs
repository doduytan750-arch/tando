import { readFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { pathToFileURL } from "node:url";
import { createClient } from "@libsql/client";

// Fixed production database; no caller-supplied URL, SQL, or migration filename.
export const TARGET = "https://tan-do-tando.aws-ap-southeast-1.turso.io";
const MIGRATION = "20261130000000_initial";
const BLOB = "cf28df4891f6d1b31ea0a404eadd49f0cc522d0f";
const marker = "CREATE TABLE \"tando_schema_migrations\" (\"migration\" TEXT NOT NULL PRIMARY KEY, \"sha256\" TEXT NOT NULL, \"appliedAt\" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)";
const SCHEMA = "SELECT type, name, sql FROM sqlite_schema WHERE name NOT GLOB 'sqlite_*' ORDER BY type, name";
const normalize = s => s.trim().replace(/\s+/g, " ").replace(/;$/, "");
class Refusal extends Error {}

export function reviewedPlan() {
  const raw = readFileSync(new URL("../prisma/migrations/20261130000000_initial/migration.sql", import.meta.url));
  const blob = createHash("sha1").update("blob " + raw.length + "\0").update(raw).digest("hex");
  if (blob !== BLOB) throw new Refusal("Baseline does not match the reviewed Git blob.");
  // The pinned migration contains no triggers, embedded semicolons or dynamic SQL.
  const steps = raw.toString("utf8").replace(/^--[^\r\n]*$/gm, "")
    .split(";").map(s => s.trim()).filter(Boolean);
  const schema = [...steps, marker].map(sql => {
    const match = /^CREATE (TABLE|(?:UNIQUE )?INDEX) "([A-Za-z0-9_]+)"\s/i.exec(sql);
    if (!match) throw new Refusal("Unexpected baseline statement.");
    return { type: match[1] === "TABLE" ? "table" : "index", name: match[2], sql: normalize(sql) };
  });
  if (schema.filter(x => x.type === "table").length !== 11 ||
      new Set(schema.map(x => x.name)).size !== schema.length) {
    throw new Refusal("Unexpected baseline object set.");
  }
  return { steps, schema, sha256: createHash("sha256").update(raw).digest("hex") };
}

function exactSchema(rows, plan) {
  return rows.length === plan.schema.length && plan.schema.every(expected =>
    rows.some(row => row.type === expected.type && row.name === expected.name &&
      typeof row.sql === "string" && normalize(row.sql) === expected.sql));
}

export async function inspect(client, plan = reviewedPlan()) {
  const { rows } = await client.execute(SCHEMA);
  if (rows.length === 0) return { state: "EMPTY", objects: 0 };
  if (!exactSchema(rows, plan)) return { state: "NONEMPTY_OR_DIFFERENT", objects: rows.length };
  const receipt = await client.execute({
    sql: 'SELECT migration, sha256 FROM "tando_schema_migrations"',
    args: [],
  });
  const applied = receipt.rows.length === 1 &&
    receipt.rows[0].migration === MIGRATION && receipt.rows[0].sha256 === plan.sha256;
  return { state: applied ? "INITIALIZED" : "RECEIPT_MISMATCH", objects: rows.length };
}

export async function initialize(client, plan = reviewedPlan()) {
  // No read-only replica check can authorize writes: recheck under BEGIN IMMEDIATE.
  const tx = await client.transaction("write");
  let committed = false;
  try {
    const before = await tx.execute(SCHEMA);
    if (before.rows.length !== 0) throw new Refusal("Refused: production schema is not empty. Run inspect.");
    // The owner must already have exported the exact database. The snapshot
    // is empty; no customer data or backup bytes enter GitHub logs/artifacts.
    console.log("Preflight PASS: zero non-internal schema objects under write lock.");
    const results = await tx.batch([
      ...plan.steps, marker,
      {sql: 'INSERT INTO "tando_schema_migrations" (migration,sha256) VALUES (?,?)',
       args: [MIGRATION, plan.sha256]},
      SCHEMA, "PRAGMA foreign_key_check",
    ]);
    const schema = results.at(-2);
    const fk = results.at(-1);
    if (!schema || !fk || !exactSchema(schema.rows, plan) || fk.rows.length !== 0) {
      throw new Refusal("Baseline verification failed; no commit.");
    }
    await tx.commit();
    committed = true;
  } finally {
    if (!committed) {
      try { await tx.rollback(); } catch { /* outcome must be inspected if the connection failed */ }
    }
    tx.close();
  }
  const result = await inspect(client, plan);
  if (result.state !== "INITIALIZED") throw new Refusal("Post-commit receipt not confirmed. Inspect before retrying.");
  return result;
}

async function main() {
  const mode = process.argv[2];
  if (process.argv.length !== 3 || !["inspect", "initialize"].includes(mode))
    throw new Refusal("Use an authorized inspect or initialize command.");
  const token = process.env.TURSO_MIGRATION_TOKEN?.trim();
  if (!token) throw new Refusal("TURSO_MIGRATION_TOKEN secret is missing.");
  const plan = reviewedPlan();
  console.log("Fixed Turso target: tan-do-tando; reviewed migration SHA256: " + plan.sha256);
  const client = createClient({ url: TARGET, authToken: token });
  try {
    const result = mode === "inspect" ? await inspect(client, plan) : await initialize(client, plan);
    console.log("Turso state: " + result.state + "; schema objects: " + result.objects);
    if (!["EMPTY", "INITIALIZED"].includes(result.state)) throw new Refusal("Unexpected schema. No automatic repair.");
  } finally { client.close(); }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(error => {
    // Never print upstream messages, request headers, credentials, or row values.
    const known = new Set(["AUTH_TOKEN_EXPIRED", "AUTHORIZATION_FAILED", "SQLITE_AUTH",
      "SQLITE_BUSY", "SQLITE_ERROR", "SERVER_ERROR", "HTTP_ERROR", "TRANSACTION_CLOSED",
      "FETCH_ERROR", "SQLITE_CONSTRAINT", "SQLITE_READONLY"]);
    const safeCode = known.has(error?.code) ? " (" + error.code + ")" : "";
    console.error(error instanceof Refusal ? error.message :
      "Turso operation failed" + safeCode + ". Inspect database state before any retry.");
    process.exitCode = 1;
  });
}
