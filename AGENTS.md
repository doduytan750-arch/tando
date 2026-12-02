# Tân Đô engineering contract

Follow Issue #1 and its LOT sequence. Open a PR for each LOT; link Issue #1 without automatically closing it. Require exact-head CI green and a clean trusted review before merging (CodeRabbit preferred during trial; accept clean Codex or a completed CodeRabbit check plus actual exact-head bot approval; a completed Codex finding cannot be bypassed). Main CI must pass before production changes; no preview deployments. Do not claim completion without evidence.

- Flutter/Dart, one codebase, two separate Android app IDs. Do not change application IDs or release signing identities after first release.
- Backend owns auth, roles, pricing, order totals, status transitions and reports. Never trust client-supplied role or totals.
- Never manage inventory. Preserve historical SKU/price snapshots; use idempotency for order intake. VND integers and explicit quantity rules; business dates Asia/Ho_Chi_Minh.
- No secrets, live customer data, tokens or keystores in code, commits, logs or build artifacts. No real data in CI. Use isolated local SQLite tests.
- Never apply a migration to production without verifying the target, reviewing SQL and backup/recovery plan. Prisma local migrate is not a remote Turso migration tool.
- LOT 01–02: independently signed APK release channels via private R2 and shared updater; no public V1.0 or debug signing. Require native verification and real-device update acceptance.
- Add tests, document decisions and blockers; record PR/CI/deploy/release evidence in Issue #1.