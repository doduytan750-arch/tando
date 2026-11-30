// Tân Đô app root for Prisma Compute.
// The deploy reads this file (see the `composer` section of prisma.config.ts):
// it provisions the Postgres database and the API service.
import { appRoot } from "@prisma/composer";
import { dataContract, postgres } from "@prisma/composer-prisma-cloud/orm";
import contractJson from "./backend/src/prisma/contract.json" with { type: "json" };
import api from "./backend/dist/service.mjs";

export default appRoot("tando", ({ provision }) => {
  const db = provision(
    postgres({
      name: "db",
      contract: dataContract(contractJson),
      config: "./prisma.config.ts",
    }),
  );
  provision(api, { deps: { db } });
});
