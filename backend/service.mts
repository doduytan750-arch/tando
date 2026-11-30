// Tân Đô API service declaration. Imported by the app entry (../service.mjs)
// and by module.mjs at the repository root; compiled by tsc into dist/service.mjs.
import { compute } from "@prisma/composer-prisma-cloud";
import { dataContract, postgres } from "@prisma/composer-prisma-cloud/orm";
import nodeBuild from "@prisma/composer/node";
import contractJson from "./src/prisma/contract.json" with { type: "json" };
import type { Contract } from "./src/prisma/contract.js";

const contract = dataContract<Contract>(contractJson);

export default compute({
  name: "api",
  deps: { db: postgres(contract) },
  build: nodeBuild({
    module: import.meta.url,
    dir: ".",
    entry: "./src/index.js",
    dependencies: "external",
  }),
});
