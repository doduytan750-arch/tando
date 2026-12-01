import { compute } from "@prisma/composer-prisma-cloud";
import { secretString } from "@prisma/composer/arktype";
import node from "@prisma/composer/node";
import { type } from "arktype";

export default compute({
  name: "api",
  input: type({
    tursoUrl: "string",
    tursoToken: secretString(),
    neonAuthUrl: "string",
    authOrigin: "string",
  }),
  build: node({
    module: import.meta.url,
    dir: "./dist",
    entry: "runtime.mjs",
    dependencies: "external",
  }),
});
