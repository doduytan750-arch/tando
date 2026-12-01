import service from "./service.mjs";
import bootstrap from "./src/bootstrap.js";
import { createClient } from "@libsql/client";
import { TARGET, reviewedPlan, runMaintenance, grantInitialAdmin } from "./scripts/turso-production.mjs";

try {
  const input = service.input();
  // The existing Prisma Compute production secret is already provisioned.
  // Never export/copy it into GitHub Actions. The already-initialized database
  // must pass the reviewed schema and receipt check before the one-time grant.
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
  // No HTTP route or login may grant roles. Only the exact reviewed production
  // deployment can consume the redacted administrator authorization.
  const maintenance = createClient({
    url: TARGET,
    authToken: input.tursoToken.expose(),
  });
  try {
    const plan = reviewedPlan();
    const result = await runMaintenance(maintenance, "inspect", plan);
    if (result.state !== "INITIALIZED") throw new Error("First schema not confirmed");
    console.log("Tân Đô production first schema: verified");
    const grant = await grantInitialAdmin(maintenance, input.initialAdminGrant.expose(), plan);
    console.log("Tân Đô initial administrator grant: " + grant);
  } catch {
    // No raw error text or token material in logs. The smoke gate reports
    // failed readiness and keeps the release from being accepted.
    console.error("Tân Đô production maintenance: verification or grant failed; inspect before retry");
  } finally {
    maintenance.close();
  }
} catch {
  console.error("API configuration/startup failed");
  process.exitCode = 1;
}
