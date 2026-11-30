import { readConfig } from "./config";
import { createDb } from "./db";
import { createApi } from "./server";
import { NeonAuth, readNeonConfig } from "./neon-auth";
import { createAuthRoutes } from "./auth-routes";

async function main() {
  const config = readConfig(process.env);
  const neonConfig = readNeonConfig(process.env);
  const db = createDb(config);
  const routes = neonConfig ? createAuthRoutes(db, new NeonAuth(neonConfig)) : undefined;
  // Verify schema exists without returning any row values to the caller.
  const server = createApi(async () => { await db.$queryRaw`SELECT 1 FROM "users" LIMIT 1`; }, routes);
  server.listen(config.port, "0.0.0.0", () => console.log("Tân Đô API listening"));
  server.on("error", () => {
    console.error("API listener failed");
    process.exitCode = 1;
    void db.$disconnect();
  });
  let stopping = false;
  const shutdown = () => {
    if (stopping) return;
    stopping = true;
    const deadline = setTimeout(() => process.exit(1), 10000);
    deadline.unref();
    server.close(() => {
      void db.$disconnect().then(() => { clearTimeout(deadline); }).catch(() => { process.exitCode = 1; });
    });
  };
  process.on("SIGTERM", shutdown);
  process.on("SIGINT", shutdown);
}
main().catch(() => { console.error("API configuration/startup failed"); process.exitCode = 1; });
