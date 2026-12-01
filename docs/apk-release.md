# LOT 01 — Android release infrastructure (production only)

## Status and activation

### 2026-12-01 — Separate owner-authorized initial Admin authentication pilot

The owner completed email OTP, and the reviewed production API deployment
for PR #22 confirmed the first administrator grant and read-only smoke.
The owner now authorized **one initial signed Sales 0.1.0 (versionCode 1)**
on the production channel solely for real-device Admin login and updater
acceptance. This is not general Admin publishing or V1.0 acceptance; LOT
02/03/08/09 remain subject to their outstanding acceptance criteria.

The reviewed deployment contract keeps `ADMIN_PUBLISH_ENABLED=false`,
`SIGNING_BOOTSTRAP_ENABLED=false`, `PUBLISH_ENABLED=true` and adds
`ADMIN_AUTH_PILOT_ENABLED=true`. Only a fresh repository-owner comment
`/apk publish admin-auth-pilot <full-main-SHA>` on open Issue #1, after
exact PR CI, clean Codex, merge and exact main CI, can authorize the pilot.
The exact event-derived channel determines a dedicated signed OIDC audience
`tando-apk-admin-auth-pilot-v1`, accepted only for the immutable owner ID
and issue_comment under the same existing workflow, repo, main, environment,
signature and time checks. Normal Customer issue tokens and manual dispatch
tokens cannot use this authorization. The pilot cannot read Customer signing
material, initialize either key, publish a different version or change the
minimum supported code. Worker preflight and internal routes refuse the
pilot once `admin/latest.json` exists, so this narrow permission is consumed
at first successful promotion. General Admin release and pilot release flags
must not both be enabled; future reviewed LOT 09 configuration must disable
the pilot flag before general Admin publication.

The first Admin signed APK is served via the existing independent Sales
install endpoint; distribution of the APK is not a grant of business role.
Backend auth, ADMIN role checks, verification, and data boundaries remain
unchanged. Keep the existing signing records and both wrapping secrets,
no preview, no debug signing, no overwrite or downgrade. Record actual
run ID, manifest, hash, and public-install smoke; do not claim device login
or upgrade acceptance without owner test evidence. If an immutable stage
or manifest was written but promotion failed, investigate before any retry;
this one-version pilot does not authorize a second version.

The earlier Customer-only configuration and historical release incidents
below describe the prior reviewed rollout; the separate initial Admin pilot
above supersedes only the prohibition on the first Admin device-validation
APK, not the general LOT 09 gate.


Code/CI review precedes production mutations. LOT 02 native updater is implemented;
LOT 08/09 device upgrade QA and full Admin rollout remain separate acceptance gates.
On 2026-12-01 the owner explicitly authorized a first signed Customer V1 APK release
to test production signup/email OTP on Android. Initial Customer publishing is now
enabled on both the Worker and GitHub, **but only an authorized manual dispatch or exact owner-only Customer
issue command from CI-green main may sign or promote**. No APK is published by this configuration
change alone, and no preview is deployed. Both durable signing keys already exist in
private R2. Never regenerate them, expose the wrapping secrets, or imply that
receiving OTP on a real device has been verified before testing.

## Deployment contract (Cloudflare)

Account: Tân Đô, `5ee87140bed4c1c37a2f66dfee6436eb`.
Private R2 bucket `tando-app-releases`, separate from images. No r2.dev public access
or custom domain on the bucket. Worker `tando-apk-release` serves the only HTTPS API.
Deploy `infra/apk-release/worker.mjs` and `oidc.mjs` as ES modules using the Cloudflare
REST Worker script upload API (multipart metadata with main_module and bindings;
see `infra/apk-release/deploy-contract.json`). Configure account workers.dev
subdomain if absent, then enable only production Worker hostname; no preview URLs.
No AWS/R2 access keys in GitHub. Worker uses native R2 binding.

Production configuration:
- R2 binding `RELEASES` → `tando-app-releases`.
- Worker secrets `ADMIN_WRAP_KEY`, `CUSTOMER_WRAP_KEY`: independently generated
  cryptographically random 32-byte lowercase hex. Keep separate secure offline
  backups, never write values in repo, CI output, chat or deployment manifests.
  Do not rotate without a tested re-encryption and recovery procedure.
- Worker text bindings `SIGNING_BOOTSTRAP_ENABLED=false`, `PUBLISH_ENABLED=true`,
  **`ADMIN_PUBLISH_ENABLED=false`** for general Admin rollout, with the separately
  scoped `ADMIN_AUTH_PILOT_ENABLED=true` described above. Outside the one-time
  owner-only auth pilot, the Worker requires the general Admin gate to be
  exactly `true` and the pilot flag `false` before Admin APK readback, staging or promotion;
  absent/invalid values deny Admin. Customer publishing remains permitted
  through the approved global gate. The authenticated preflight exposes
  `publishChannels: {admin:false, customer:true}`, and the GitHub runner
  refuses an Admin publish before compiling an APK. Enabling Admin in LOT 09
  requires a separate reviewed Cloudflare configuration change; **do not**
  set `ADMIN_PUBLISH_ENABLED=true` in this Customer-only release.
  GitHub-only variables do not change Cloudflare Worker bindings.
- GitHub environment `apk-production`: REQUIRED, exact single custom deployment
  branch policy `main` (branch, not tag). Per owner decision, independent deployment
  reviewer is optional; trusted repository collaborators with write/admin access may
  manually dispatch. Only the immutable repository owner may use the Customer issue command.
  Public/read-only users and bots cannot release. Disable admin
  bypass if using additional protection rules. Never set No restriction.
  Workflow checks the actual GitHub collaborator permission and immutable user ID
  before scheduling production and again in the production job, using the read-only
  job token. It queries current collaborator access and exact main SHA again before
  each sensitive signing read and every production mutation. Revoked access, API
  errors, missing permissions, non-main policy and reruns fail closed.
  GitHub itself enforces any optional configured environment approval rules.
  REST list/get deployment policies may omit type; confirm Branch in the UI.
  Workflow, runner and Worker independently enforce refs/heads/main.
  Protect main against direct/unreviewed pushes; keep the PR, CI and Codex gate.
  Removing required deployment reviewers removes a separate human approval layer:
  grant write access only to trusted release operators. The owner has explicitly
  authorized an initial signed Customer APK for email-OTP testing. Keep both
  bootstrap gates false and the independent `ADMIN_PUBLISH_ENABLED=false` Worker
  gate. Further Admin/product rollout remains gated by LOT 09.
- Environment variables (not secrets): `TANDO_APK_RELEASE_URL` =
  https://tando-apk-release.<account-subdomain>.workers.dev; 
  `TANDO_APK_BOOTSTRAP_ENABLED=false`, `TANDO_APK_PUBLISH_ENABLED=true`.
  These were verified in the GitHub production environment; the Worker still
  needs the matching reviewed `PUBLISH_ENABLED=true` and
  `ADMIN_PUBLISH_ENABLED=false` deployment.
  The runner currently accepts only the production Worker hostname; custom domains
  require an explicit reviewed change.

OIDC issuer token.actions.githubusercontent.com; audience tando-apk-release-v1;
repository ID 1477542537, owner ID 362975011, exact workflow path on refs/heads/main,
workflow_dispatch (or issue_comment only with the immutable owner actor ID),
apk-production environment, authorized fresh dispatch, both legacy and immutable
GitHub environment subjects, signature/expiry/issuer/audience validation. The Worker
also checks first run attempt, GitHub-hosted runner, branch ref type and workflow SHA
matching the source SHA; it trusts GitHub dispatch authorization and the exact reviewed
workflow's collaborator permission gate, not arbitrary actors or fork workflows. Job cannot
mint a release token on PR. The production job depends on all five exact-main CI jobs.
Global release concurrency serializes both channels. Before every production write
(signing bootstrap, APK upload and manifest promotion), and before reading private
signing material, the runner rechecks the dispatching user's current write/admin
permission and the main ref with its read-only GitHub token. Revocation, changed
SHA, or API failure blocks the request. If main advances, dispatch a fresh release
after the new SHA passes CI. These checks are not an atomic cross-service transaction. No reusable cross-project credentials.
Official API references: https://docs.github.com/en/actions/reference/security/oidc and
https://developers.cloudflare.com/r2/api/workers/workers-api-reference/.

## GitHub public-key transport recovery

The authoritative JWKS is https://token.actions.githubusercontent.com/.well-known/jwks.
The Worker uses the fixed HTTPS URL with no redirect or credential forwarding and retries
transient network/HTTP failures with bounded timeouts. The outbound public-key
request sets an explicit repository-identifying User-Agent because some WAFs reject
headerless Worker fetches; this changes no OIDC trust/claim/signature rule.
Cloudflare's redirect error mode is not enabled by default before compatibility date
2026-12-22. The reviewed production Worker uses compatibility date 2026-11-30.
An unflagged redirect:'error' fetch rejects before contacting GitHub. Use
redirect:'manual' and accept only successful, non-redirected responses; never follow a
Location header. The regression test exercises a runtime without error-mode support
and rejects redirect responses even if they contain a valid verification key.
Reference: https://developers.cloudflare.com/changelog/post/2026-11-28-fetch-redirect-error/
The first owner Customer publish run 46582535259 was rejected with
`jwks_snapshot_expired` because live JWKS was unavailable and the cached key
snapshot was older than one hour. Do not simply extend its timestamp.
The code regression test simulates a WAF 403 without User-Agent. During a primary fetch failure
only, an account operator may provision a short-lived public JWKS snapshot at
`_private/oidc/github-jwks.json` in the existing private release bucket. Snapshot format:
`{schema:1, issuer, jwksUri, fetchedAt, keys}`, where fetchedAt is UTC Unix seconds from
a fresh direct HTTPS retrieval. Use only the official issuer endpoint, reject redirects
to other hosts, and retain only its actual RSA public verification fields
(kty, kid, n, e, alg, use). Never accept keys, timestamps or URLs from the release caller.
The authenticated Cloudflare account operator already controls the deployed trust code
and private R2; no application/CI endpoint may write the snapshot. Maximum age one hour,
checked before and after signature verification; stale, missing, malformed snapshots,
unknown kids and bad signatures deny access. A successful live JWKS response is
authoritative, even if its keys are missing or invalid; never fall back after a successful
response or failed signature. No raw token or signing key is stored in the snapshot.
If live fetch remains broken, refresh from the official issuer immediately before a
release via the trusted account management path; do not extend stale timestamps.
Verify reports live/snapshot as the key source. This is a bounded operational fallback,
not a permanent guarantee of availability or a bypass of GitHub OIDC.

## Read-only production verification

After exact main CI succeeds and the matching Worker code is deployed, manually dispatch
`operation=verify`, `channel=admin`, `confirm=VERIFY-admin` on main. Both mutation gates may
remain false. The authenticated `/internal/v1/verify` route validates OIDC, checks both wrap
keys without revealing values, and reports only gate and record-existence booleans. It never
creates a key, decrypts stored records, or writes R2. A 401 reports a fixed diagnostic stage
on this route only; no token, raw claims or arbitrary response/error text is printed. Normal
signing API failures remain generic 401. Bootstrap/publish also run this preflight before
creating keys or building APKs. A valid existing key must never be regenerated.

## Signing bootstrap (after merge, exact main green, approved production setup)

1. Back up wrap keys in a secure vault and verify the Worker secret bindings exist.
2. Enable bootstrap only (both Worker and GitHub), keep publish disabled.
3. Manually run APK production release on main: operation bootstrap, channel admin,
   confirm BOOTSTRAP-admin. Repeat separately for customer, BOOTSTRAP-customer.
4. Each runner generates its own RSA-3072 PKCS12 key with a random password, uploads
   via short-lived OIDC, Worker encrypts with AES-256-GCM and channel-specific AAD,
   and writes `_private/signing/<channel>.json` with an atomic create-only condition.
   Read back and verify public certificate SHA-256. Never reinitialize an existing key.
5. Back up both encrypted R2 objects separately from the wrap keys; verify restore
   in a protected offline environment without printing secrets. Record only public
   cert fingerprints in issue; disable bootstrap on both systems immediately.
   If key is lost or missing, STOP and restore from backup; do not regenerate.
   Temp key files are 0600 in ephemeral runner temp; no artifact upload or caching of keys.

## APK publish (initial owner-authorized Customer release; wider LOT 09 rollout separate)

For each channel, raise pubspec versionCode when publishing a subsequent version;
verify notes/min supported code and native updater readiness. The owner specifically
approved the initial Customer signed APK for OTP/device validation, not the complete
Admin/product rollout. Both global publish gates must be true for this authorized
Customer release; the separate Worker Admin publish gate stays **false**.
Both bootstrap gates must remain explicitly false. Runner and Worker reject either mutation
mode if the other gate is not exactly false (including absent/invalid values).
Dispatch operation publish with PUBLISH-admin or PUBLISH-customer. Alternatively,
for the initial Customer release only, the repository owner may add a new comment
on open Master Plan Issue #1 with the exact command `/apk publish customer <full-main-SHA>`.
The issue path additionally checks the exact merged PR's clean Codex receipt, event author,
issue and main SHA, and rechecks current access before every sensitive request. The Customer command fixes
Customer, operation publish, confirmation, min version 1 and initial OTP release notes.
The separate Admin auth-pilot command uses the restricted audience, channel, version and gate
above. No key initialization is accepted from any issue event.
The standard manual dispatch remains available. Workflow verifies
main SHA and exact CI success, restores channel key, builds release flavor, verifies
aapt package/version and apksigner single signer certificate, SHA-256 and byte size.
It streams APK to R2 with create-only condition and R2 SHA-256 validation, independently
downloads through the authenticated Worker, recomputes hash/size and repeats signer and
package checks; only then promotes. Worker matches stored digest/size and durable signer,
rejects non-monotonic code/minimum, stores immutable history, and CAS-updates latest.
Private staging is never exposed before promotion. Public smoke fetches manifest and APK.
Limit single upload to 100 MiB and check account request-size limit before larger releases.
The first Customer production attempt (run 46585616845, main 84c3355) built
a 46.5 MB APK but stopped before the R2 upload: the Flutter Gradle APK signer
did not match the restored durable Customer certificate. The runner now keeps
its original, strict package/version/minSdk/signer checks. Only on the exact
"APK signer mismatch" diagnostic, it uses Android SDK apksigner to strip the
unexpected signature and final-sign a **separate** APK with the same existing
R2-restored PKCS12 key and alias; passwords are passed via a subprocess-only
environment variable, never as command arguments or log output. The APK must
not be debuggable. It re-verifies the final APK's single certificate digest
before any R2 write, repeats verification on the private R2 readback, and checks
the public APK SHA-256 after promotion. All non-signer build failures and any
second signer mismatch stop the release without an upload. No key regeneration,
identity rotation, Admin release permission, Worker change, or new secret is
part of this recovery. Successful publication remains unproven until a
fresh authorized production run and public smoke actually pass.

The second attempt (run 46588513804) also failed after the final-sign step at certificate
verification. The former verifier selected the highest installed Android SDK version and
assumed one exact text format. Build Tools 37 changed the CLI's signer certificate display;
this is a plausible explanation for a false mismatch, not proof of the runner's SDK version.
Release verification, signing and real SDK regression now explicitly use Build Tools
36.0.0. CI creates a manifest-only APK and two disposable PKCS12 certificates, verifies the
correct signer, rejects the wrong signer, re-signs and verifies the resulting APK. No live
keys or release artifacts are involved. Unknown signer output and multiple signers are
separate hard failures, never an excuse to re-sign or skip verification. Public certificate
fingerprints and the pinned SDK version are printed for actionable diagnostics.

A failed smoke after promotion requires incident review and forward-fix with a higher
versionCode. Never downgrade or overwrite; if a failed partial run staged different
bytes or a history record exists, use a higher code after investigating.

## LOT 02 public contract

No app session or ticket is required for these HTTPS endpoints. APKs contain no secrets;
admin business data remains protected by backend role/auth. Bucket/key records are not
publicly accessible directly. Both channels use the same schema and separate paths.

| Method | Route | Result |
| --- | --- | --- |
| GET | /health | JSON ok (liveness) |
| GET | /v1/apps/admin/latest | Latest manifest, or 404 no_release |
| GET | /v1/apps/customer/latest | Same, independent customer channel |
| GET / HEAD | /v1/apps/{channel}/install.apk | Current signed APK; 404 until published |
| GET / HEAD | /v1/apps/{channel}/download/{versionCode}.apk | Current immutable version only; 404 if no longer current |

Manifest schema 1: app/channel, packageName (admin vn.tando.sales, customer vn.tando.order),
versionCode, versionName, minSupportedVersionCode, size (bytes), sha256 (lowercase hex),
signerSha256 (lowercase hex), objectKey (logical ID, not an R2 URL), notes, releasedAt UTC,
downloadUrl (relative versioned endpoint, resolve against configured Worker origin).
Latest and download responses use no-store. Workers FixedLengthStream ensures the
runtime emits the correct Content-Length for full/ranged GET. Download supports single byte Range, 206
Content-Range, ETag, If-Range, 416 invalid range and HEAD. On version change/404, app
must fetch latest and restart its partial download; never append bytes from another
version. Check length, SHA-256, package, version, and installed signer before invoking
Android installer. No silent install/uninstall.

Internal API: GET/PUT /internal/v1/{channel}/signing, PUT/GET
/internal/v1/{channel}/releases/{versionCode}/apk, POST
/internal/v1/{channel}/releases/{versionCode}/promote. OIDC only; no list/delete/arbitrary keys.
Immutable APKs `{channel}/releases/{versionCode}/tando-{channel}.apk`;
history `{channel}/releases/{versionCode}/manifest.json`; pointer `{channel}/latest.json`.
History is private (including possible orphan manifests from failed CAS); public only latest.

## Verification checklist

- PR CI: backend, Flutter, Android debug packages (both), release-infra test job
  including real APK signing and verification against the pinned SDK.
- Review exact head; no merge until CI and Codex review clean.
- After merge: verify exact main CI; provision bucket, Worker, env and secrets;
  smoke /health, both latest 404, anonymous internal 401, no direct bucket access.
- Verify independent signing certs, backup and restore; never regenerate signed
  keys. Bootstrap gates stay false, Worker/GitHub global publish gates true
  only for the owner-authorized first Customer release, and the extra Worker
  `ADMIN_PUBLISH_ENABLED` gate remains **false** until a separate LOT 09 review.
- First Customer signed APK publication is explicitly permitted to test OTP on a
  real Android device. Do not report that OTP delivery or LOT 08/09 signed
  upgrade/device QA for both channels is complete without actual evidence.
  Production checks are not proven by mocked R2 tests.
