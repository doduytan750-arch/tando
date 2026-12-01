import { readFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { pathToFileURL } from "node:url";
import { createClient } from "@libsql/client";

// Fixed production database; no caller-supplied URL, SQL, or migration filename.
export const TARGET = "https://tan-do-tando.aws-ap-southeast-1.turso.io";
const MIGRATION = "20261130000000_initial";
const BLOB = "cf28df4891f6d1b31ea0a404eadd49f0cc522d0f";
const marker = "CREATE TABLE \"tando_schema_migrations\" (\"migration\" TEXT NOT NULL PRIMARY KEY, \"sha256\" TEXT NOT NULL, \"appliedAt\" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)";
const ALL_OBJECTS = "SELECT count(*) AS n FROM sqlite_master";
const SCHEMA = "SELECT type, name, sql FROM sqlite_master WHERE name NOT GLOB 'sqlite_*' ORDER BY type, name";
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
  if (rows.length === 0) {
    const all = await client.execute(ALL_OBJECTS);
    return all.rows.length === 1 && Number(all.rows[0].n) === 0
      ? { state: "EMPTY", objects: 0 }
      : { state: "NONEMPTY_OR_DIFFERENT", objects: Number(all.rows[0]?.n ?? 1) };
  }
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
    const before = await tx.execute(ALL_OBJECTS);
    if (before.rows.length !== 1 || Number(before.rows[0].n) !== 0)
      throw new Refusal("Refused: production schema is not empty. Run inspect.");
    // An entirely empty sqlite_master proves there is no existing table or
    // index data to export. This is not a claim of a physical provider backup.
    console.log("Preflight PASS: zero schema objects (including internal tables) under write lock. Logical recovery baseline: empty database.");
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

// A Turso database JWT is commonly pasted with JSON quotes or a Bearer
// prefix. Normalize only these known wrappers, and fail closed on other
// credential types. Never log any part of the credential.
export function databaseToken(raw) {
  let value = typeof raw === "string" ? raw.trim() : "";
  if (!value) throw new Refusal("TURSO_MIGRATION_TOKEN secret is missing.");
  for (let i = 0; i < 2; i++) {
    if ((value.startsWith('"') && value.endsWith('"')) ||
        (value.startsWith("'") && value.endsWith("'"))) {
      value = value.slice(1, -1).trim();
      continue;
    }
    if (/^Bearer\s+/i.test(value)) {
      value = value.replace(/^Bearer\s+/i, "").trim();
      continue;
    }
    break;
  }
  if (!/^[a-zA-Z0-9_-]+\.[a-zA-Z0-9_-]+\.[a-zA-Z0-9_=-]+$/.test(value))
    throw new Refusal("Credential does not have database JWT shape. Check the database-scoped token, not the Turso account API token.");
  return value;
}

// Extract only fixed diagnostic labels/status numbers, never server message
// text, authorization headers, URLs from errors, response bodies, or tokens.
export function safeDiagnostic(error) {
  const allowed = new Set(["AUTH_TOKEN_EXPIRED", "AUTHORIZATION_FAILED", "SQLITE_AUTH",
    "SQLITE_BUSY", "SQLITE_ERROR", "SERVER_ERROR", "HTTP_ERROR", "TRANSACTION_CLOSED",
    "FETCH_ERROR", "SQLITE_CONSTRAINT", "SQLITE_READONLY", "ENOTFOUND", "ECONNREFUSED",
    "ETIMEDOUT", "ECONNRESET", "UND_ERR_CONNECT_TIMEOUT", "CERT_HAS_EXPIRED",
    "ERR_TLS_CERT_ALTNAME_INVALID"]);
  const labels = new Set();
  const seen = new Set();
  for (let e = error; e && typeof e === "object" && !seen.has(e) && seen.size < 8; e = e.cause) {
    seen.add(e);
    if (allowed.has(e.code)) labels.add(e.code);
    const match = typeof e.message === "string" &&
      /\b(?:Server returned HTTP status|HTTP status code|HTTP status)\s+([1-5]\d{2})\b/i.exec(e.message);
    if (match) labels.add("HTTP_" + match[1]);
    for (const n of [e.status, e.statusCode])
      if (Number.isInteger(n) && n >= 100 && n <= 599) labels.add("HTTP_" + n);
    if (e.name === "TimeoutError" || e.name === "AbortError") labels.add("TIMEOUT");
  }
  return [...labels].join(", ") || "UNCLASSIFIED";
}

export function classifyHttpBody(responseBody) {
  const error = (responseBody && typeof responseBody === "object") ?
    (responseBody.error || responseBody.message || "") : "";
  if (typeof error !== "string") return "UNCLASSIFIED";
  if (/\b(jwt|token|signature|credentials?|authentication|authorization)\b/i.test(error))
    return "AUTH_TOKEN";
  if (/\b(database|namespace|tenant|organization|libsql)\b/i.test(error))
    return "DATABASE_TARGET";
  if (/\b(baton|stream|protocol|request|json|syntax|malformed)\b/i.test(error))
    return "PROTOCOL_REQUEST";
  return "UNCLASSIFIED";
}

export async function probeHttp(token, request = fetch, protocol = "v2") {
  // Read-only protocol probe on the exact approved host. Redirects are
  // refused, so the database bearer credential cannot leave this origin.
  try {
    if (!["v2", "v3"].includes(protocol)) throw new Refusal("Unsupported read-only probe protocol.");
    const response = await request(TARGET + "/" + protocol + "/pipeline", {
      method: "POST",
      headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" },
      body: JSON.stringify({ requests: [
        { type: "execute", stmt: { sql: "SELECT 1 AS probe" } },
        { type: "close" },
      ] }),
      redirect: "error",
      signal: AbortSignal.timeout(12000),
    });
    if (!response.ok) {
      let kind = "UNCLASSIFIED";
      try {
        if (response.headers.get("content-type")?.includes("json")) {
          const body = await response.json();
          kind = classifyHttpBody(body);
        } else { await response.body?.cancel(); }
      } catch { /* never print the untrusted response */ }
      return "HTTP_" + response.status + "_" + kind;
    }
    const value = await response.json();
    const result = value?.results?.[0];
    const cell = result?.response?.result?.rows?.[0]?.[0];
    if (result?.type === "ok" && result.response?.type === "execute" &&
        cell?.type === "integer" && cell.value === "1") return "HTTP_SELECT_1_OK";
    const code = result?.error?.code;
    const allowed = new Set(["SQLITE_AUTH", "SQLITE_ERROR", "SQLITE_READONLY", "SQLITE_BUSY",
      "AUTHORIZATION_FAILED", "SERVER_ERROR", "DATABASE_NOT_FOUND", "AUTH_TOKEN_EXPIRED"]);
    return allowed.has(code) ? "HTTP_SQL_" + code : "HTTP_UNEXPECTED_PROTOCOL_RESULT";
  } catch (error) { return safeDiagnostic(error); }
}

export async function runMaintenance(client, mode, plan = reviewedPlan()) {
  // A single owner command can finish first-time initialization or stop
  // cleanly on an already-initialized database; no repeated DDL on retry.
  const connectivity = await client.execute("SELECT 1 AS probe");
  if (connectivity.rows.length !== 1 || Number(connectivity.rows[0].probe) !== 1)
    throw new Refusal("Unexpected connection probe result.");
  console.log("Turso SELECT 1 PASS");
  const before = await inspect(client, plan);
  console.log("Turso preflight state: " + before.state + "; schema objects: " + before.objects);
  if (!["EMPTY", "INITIALIZED"].includes(before.state))
    throw new Refusal("Unexpected schema. No automatic repair.");
  if (mode === "inspect" || before.state === "INITIALIZED") return before;
  return initialize(client, plan);
}

async function main() {
  const mode = process.argv[2];
  if (process.argv.length !== 3 || !["inspect", "initialize", "initialize-empty"].includes(mode))
    throw new Refusal("Use an authorized inspect or initialize command.");
  const token = databaseToken(process.env.TURSO_MIGRATION_TOKEN);
  const plan = reviewedPlan();
  console.log("Fixed Turso target: tan-do-tando; reviewed migration SHA256: " + plan.sha256);
  const client = createClient({ url: TARGET, authToken: token });
  try {
    const result = await runMaintenance(client, mode, plan);
    console.log("Turso state: " + result.state + "; schema objects: " + result.objects);
  } catch (error) {
    if (!(error instanceof Refusal)) {
      console.error("Turso SDK diagnostic: " + safeDiagnostic(error));
      console.error("Turso read-only HTTP v2 diagnostic: " + await probeHttp(token));
      console.error("Turso read-only HTTP v3 diagnostic: " + await probeHttp(token, fetch, "v3"));
    }
    throw error;
  } finally { client.close(); }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(error => {
    // Never print upstream messages, request headers, credentials, or row values.
    console.error(error instanceof Refusal ? error.message :
      "Turso operation failed (" + safeDiagnostic(error) + "). Inspect database state before any retry.");
    process.exitCode = 1;
  });
}
