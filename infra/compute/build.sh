#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
# Preserve the independent locked Prisma 6 backend. The deployment CLI is Prisma 8,
# not a migration or upgrade of the ORM.
export DATABASE_URL="file:./build-only.db"
npm --prefix ../../backend ci
npm --prefix ../../backend run db:generate
npm --prefix ../../backend run build
# Check the actual pinned Composer API types, not just imports of descriptors.
../../backend/node_modules/.bin/tsc --allowJs --checkJs --noEmit --strict --skipLibCheck \
  --target ES2022 --module ESNext --moduleResolution Bundler service.mjs module.mjs prisma.config.ts
rm -rf dist
mkdir -p dist/src dist/node_modules/.prisma
cp -R ../../backend/dist/src/. dist/src/
cp service.mjs runtime.mjs dist/
# The Prisma client has dynamic imports of generated code. Ship it explicitly.
cp -R ../../backend/node_modules/.prisma/client dist/node_modules/.prisma/
# Resolve dynamic imports during external dependency assembly too.
mkdir -p node_modules/.prisma
cp -R ../../backend/node_modules/.prisma/client node_modules/.prisma/
test -s dist/node_modules/.prisma/client/index.js
# Local import checks; no external database or credentials needed.
bun -e 'const m=require("./dist/src/bootstrap.js"); if(typeof m.startApi!=="function") process.exit(1)'
bun -e 'const m=await import("./module.mjs"); if(!m.default) process.exit(1)'
