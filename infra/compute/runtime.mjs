import service from "./service.mjs";
import bootstrap from "./src/bootstrap.js";
import revision from "./revision.mjs";
import { createClient } from "@libsql/client";
import { TARGET, startAfterAdminGrant } from "./scripts/turso-production.mjs";

try {
  const input = service.input();
  // Use the already provisioned production secret; never export it to CI.
  const liveDb = "libsql://tan-do-tando.aws-ap-southeast-1.turso.io";
  const token = input.tursoToken.expose();
  if (input.tursoUrl !== liveDb || typeof token !== "string" || !token) {
    throw new Error("Refused: production database identity or credential missing.");
  }
  // No HTTP listener, health or readiness response may precede a verified
  // grant outcome. Failure propagates and the new deployment exits nonzero.
  const maintenance = createClient({ url: TARGET, authToken: token });
  await startAfterAdminGrant(
    maintenance,
    () => input.initialAdminGrant.expose(),
    () => bootstrap.startApi({
      NODE_ENV: "production",
      TANDO_BUILD_SHA: revision,
      PORT: String(service.port()),
      TURSO_DATABASE_URL: input.tursoUrl,
      TURSO_AUTH_TOKEN: token,
      NEON_AUTH_BASE_URL: input.neonAuthUrl,
      TANDO_AUTH_ORIGIN: input.authOrigin,
      TANDO_FCM_SERVICE_ACCOUNT: input.fcmServiceAccount.expose(),
      TANDO_WEB_PUSH_VAPID_JWK: input.webPushVapid.expose(),
      TANDO_WEB_PUSH_EDGE_KEY: input.webPushEdge.expose(),
    }),
  );
} catch {
  // Do not include raw errors, identity values or credentials.
  console.error("API production startup or administrator grant failed; inspect before retry");
  process.exitCode = 1;
}
