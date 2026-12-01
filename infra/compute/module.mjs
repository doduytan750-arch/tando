import { appRoot } from "@prisma/composer";
import { envParam, envSecret } from "@prisma/composer-prisma-cloud";
import api from "./service.mjs";

// Only Compute. Existing Turso is external; no Prisma database or migration resource.
export default appRoot("tando", ({ provision }) => {
  provision(api, {
    input: {
      tursoUrl: envParam("TURSO_DATABASE_URL"),
      tursoToken: envSecret("TURSO_AUTH_TOKEN"),
      neonAuthUrl: envParam("NEON_AUTH_BASE_URL"),
      authOrigin: envParam("TANDO_AUTH_ORIGIN"),
    },
  });
});
