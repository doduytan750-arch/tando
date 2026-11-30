import { createApi } from "./server";

async function main() {
  // The service declaration carries the database dependency: the client is
  // the one Compute wires up, never one built from an environment variable.
  const service = (await import("../service.mjs")).default;
  const { db } = service.load();
  // Verify schema exists without returning any row values to the caller.
  const server = createApi(async () => { await db.client.orm.public.User.first(); });
  server.listen(service.port(), "0.0.0.0", () => console.log("Tân Đô API listening"));
  server.on("error", () => {
    console.error("API listener failed");
    process.exitCode = 1;
  });
  let stopping = false;
  const shutdown = () => {
    if (stopping) return;
    stopping = true;
    const deadline = setTimeout(() => process.exit(1), 10000);
    deadline.unref();
    server.close(() => {
      const pool = db.connection.kind === "pgPool" ? db.connection.pool : undefined;
      const closing = pool ? pool.end() : Promise.resolve();
      void closing.then(() => { clearTimeout(deadline); }).catch(() => { process.exitCode = 1; });
    });
  };
  process.on("SIGTERM", shutdown);
  process.on("SIGINT", shutdown);
}
main().catch(() => { console.error("API configuration/startup failed"); process.exitCode = 1; });
