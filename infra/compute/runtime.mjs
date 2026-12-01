import service from "./service.mjs";
import bootstrap from "./src/bootstrap.js";
import { createClient } from "@libsql/client";
import { TARGET, reviewedPlan, runMaintenance } from "./scripts/turso-production.mjs";

try {
  const input = service.input();
  // The existing Prisma Compute production secret is already provisioned.
  // Never export/copy it into GitHub Actions. Run the pinned first migration
  // only for the exact production Turso database after an owner-gated deploy.
  const liveDb = "libsql://tan-do-tando.aws-ap-southeast-1.turso.io";
  if (input.tursoUrl !== liveDb || typeof input.tursoToken.expose() !== "string" ||
      !input.tursoToken.expose()) {
    throw new Error("Refused: production database identity or credential missing.");
  }
  await bootstrap.startApi({
    NODE_ENV: "production",
    PORT: String(service.port()),
    TURSO_DATABASE_URL: input.tursoUrl,
    TURSO_AUTH_TOKEN: input.tursoToken.expose(),
    NEON_AUTH_BASE_URL: input.neonAuthUrl,
    TANDO_AUTH_ORIGIN: input.authOrigin,
  });
  // Liveness stays online during first-schema provisioning. Readiness is
  // already gated by the real users table. No HTTP route or env override may
  // trigger DDL; this only runs on an explicitly deployed production revision.
  const maintenance = createClient({
    url: TARGET,
    authToken: input.tursoToken.expose(),
  });
  try {
    const result = await runMaintenance(maintenance, "initialize-empty", reviewedPlan());
    if (result.state !== "INITIALIZED") throw new Error("First schema not confirmed");
    console.log("Tân Đô production first schema: verified");
  } catch {
    // No raw error text or token material in logs. The smoke gate reports
    // failed readiness and keeps the release from being accepted.
    console.error("Tân Đô production schema: verification failed; no startup DDL retry");
  } finally {
    maintenance.close();
  }
} catch {
  console.error("API configuration/startup failed");
  process.exitCode = 1;
}
