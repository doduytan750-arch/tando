# LOT SKU-04A — production Google Play compatibility

The owner requested Google Play for Order and existing direct APK updates. No
package, secure storage, Firebase client, API, R2 updater, or durable signing
identity is changed. Sales remains a direct APK. Use one release version name,
even direct versionCode and the immediately following odd Play versionCode.
This release: 0.1.14, direct 16, Play 17. Future releases must increment both
monotonically (and check the actual highest Play code before release).

The customer production release restores the existing customer signing key via
the existing protected OIDC path. It builds and independently verifies the direct
APK, then builds a separate Play AAB with the same certificate, package
vn.tando.order, API 36 or later and no APK self-update code or install permission.
Only after these checks does it publish the direct APK through the existing R2
release protocol. The signed AAB and a public receipt are retained as a GitHub
Actions artifact; no keystore or password is retained. CI builds an unsigned
Play bundle with synthetic config, not a preview deployment. The Play version
opens the official store on user request, and relies on Google Play for updates.

## Required one-time Play Console setup before publishing

- If creating this app on Play, select custom **existing app signing key** before
  the first public release. Do not select a new Google-generated classical key.
  Use Google's official PEPK transfer of the existing customer private key
  encrypted to the exact Play Console key, performed only in an authorized secure
  environment. Never expose raw key files or passwords in a repository, chat or
  artifact. No key transfer is implemented or authorized by this PR.
- If an app already exists in Play Console, confirm package vn.tando.order and
  the app-signing certificate SHA-256 exactly match the existing direct APK
  certificate. The upload certificate must accept the signed AAB (or register
  a separate upload key in a later reviewed setup). Stop if either mismatches;
  never create a replacement package or rotate the existing signing key to
  work around a mismatch. Configure Firebase/API certificate fingerprints as
  applicable, including any Google Play additional signatures.
- Check current highest published/versionCode in both channels before releasing.
  Download the signed AAB from the customer production run. Upload to the
  existing app in Play Console, complete the applicable app access, Data safety,
  privacy policy, account deletion and production eligibility requirements.
  Submission/review and production availability are controlled by Google.
- Verify an existing direct APK upgrades in place (direct APK to newer direct
  APK; eligible Play account/device to Play) without uninstall, retaining the
  session and data. Same signing certificate/package and higher versionCode are
  necessary; Play eligibility/library and device compatibility also matter.
  Play-installed builds update via Play only. Keep the R2 channel for customers
  who have not moved to Play.

## LOT 04 data and production release gate

No real catalog payload is included here. Retrieve the private source workbook,
reconcile exact base SKU/variant and source unit/factor/price, obtain a verified
Turso recovery point, then stage inactive carton rows without overwriting existing
data. Migrate only after exact-main API readiness; independently verify the
schema. Release API, both APKs and PWA from reviewed main. Activate only
reconciled active-source positive-price packs after the clients are ready; never
infer prices. Verify representative retail/carton checkout and real-device
update. No migration, private import, production deployment or Play publication
is performed by this PR.
