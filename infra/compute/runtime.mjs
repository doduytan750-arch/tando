import service from "./service.mjs";
import bootstrap from "./src/bootstrap.js";

try {
  const input = service.input();
  await bootstrap.startApi({
    NODE_ENV: "production",
    PORT: String(service.port()),
    TURSO_DATABASE_URL: input.tursoUrl,
    TURSO_AUTH_TOKEN: input.tursoToken.expose(),
    NEON_AUTH_BASE_URL: input.neonAuthUrl,
    TANDO_AUTH_ORIGIN: input.authOrigin,
  });
} catch {
  console.error("API configuration/startup failed");
  process.exitCode = 1;
}
