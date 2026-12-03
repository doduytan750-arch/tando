# LOT 12A — Order presentation

- Issue #71; master plan #1. Independent of LOT 11C (#70). No changes to shared ordering_panel.dart, catalog files or web bridge.
- Admin order card prioritizes the snapshot store/owner, bold right-aligned amount and aligned dark 34dp action artwork in 48dp touch targets. Existing role and status rules are retained.
- Details separate delivery, lines, totals, invoice expansion and audit. Text/PNG/PDF share formatter uses the existing delivery snapshot GPS; address lookup is explicitly labeled; pickup without an address produces no link.
- Both order intake paths capture customerIdentity in the existing checkout JSON. Older orders use current profile data in Admin; historical identity cannot be reconstructed for them. Search includes saved and live names.
- New order codes are DH-000001 upward (minimum six digits), allocated in the order transaction from the existing unique codes. Legacy UUID/base32 codes are untouched and excluded from the numeric sequence. The application never hard-deletes orders; do not hard-delete highest-numbered orders in production. No schema migration. Retry only explicit order-code conflicts or recognized transaction conflicts, after idempotency reconciliation.
- Test scope: backend numbering, snapshot persistence, historical search, Flutter card layout/actions and share links. Exact-head CI + trusted review before merge; after PWA integration rerun on current main. Main CI green before production backend and APK rollout. Real device acceptance remains required.
