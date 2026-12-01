# LOT 04A — Catalog and customer account data

Owner decision: one category level grouping products; optional variants inside each product,
with one or two attribute names (e.g. flavor and package), each combination a stable independent SKU.
Base VND integer price inherited unless variant override; independent active flags, no inventory.
No hard-delete of published product/variant through API; archive by disabling. SKU and variant
identity cannot be changed; add a new variant and disable the old one. A product with variants
is never sold as its parent SKU; LOT 05 must resolve variant ID and effective price server-side.
Customer search excludes disabled groups/products/variants; products with no active variants
are hidden. Group/product/variant edits require verified ADMIN. All amounts are bounded integer VND.

Customer account: multiple addresses retained, optional coordinate pair per address, tax invoice
profile (legal name, tax code, billing address, email), scoped to the authenticated customer.
This stores invoice details only, not tax validation or actual electronic invoice issuance.
Location is optional, not a background tracking feature. Exact GPS and invoice information
are not logged or public. Customer order creation remains LOT 05.

## Deployment and migration
The four new tables are additive; the initial migration is unchanged. New production runtime
accepts either exact original schema or the exact extended schema with valid migration receipts.
Deploy reviewed new API first (no preview), before applying additive DDL. Existing app profile
and address endpoints remain compatible before migration; new catalog/invoice/location
endpoints require the new tables. Verify production API health and confirm a recoverable
Turso backup before writing. Only then owner may post
`/turso migrate-catalog <full-main-SHA> backup-confirmed` in Issue #1.
The migration checks exact original schema and administrator receipt under write lock,
applies the pinned CREATE TABLE/INDEX statements and receipt atomically, verifies exact
schema and foreign keys, and verifies again after commit. No reset, no arbitrary SQL.
Do not roll back to an old runtime that rejects the extension; recover with forward fixes.
Do not deploy customer APK using new endpoints until migration and live smoke succeed.

Android: Admin catalog editor and Customer list/detail popup; account invoice fields, multiple
addresses and explicit one-shot foreground GPS stored only when saving an address. Customer top
actions reserve notification/cart, update and logout are in Account, no separate quick-order tab.
No actual cart, order or notification behavior is claimed. APK version is unchanged until the
complete LOT 04 image integration and production database rollout pass. Remaining: private R2
product/variant image upload and display, actual device GPS permission and denied-permission UAT.
No real customer data or live writes in CI. This PR does not publish APKs.
