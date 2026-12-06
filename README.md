# MedFlux

MedFlux is the public brand for the existing app. Android package/signing identity, Windows upgrade identity, storage keys and backup formats are intentionally stable so users retain their installs and progress. The existing PWA origin continues to support its enrolled passkeys; a second origin needs its own local session and passkey.

Independent USMLE Step 1, Step 2 CK and Step 3 study app. This is a private development repository. The active Flutter entry point uses MedFlux username/password accounts with a migration path for existing accounts and a separate Cloudflare Worker and Supabase project. NEO-QBANK production is not modified.

## Web app

[Open MedFlux](https://medflux-pwa-web.voidrunner-812.workers.dev). Existing PWA installations can keep using their original address and enrolled passkeys.

## Current development build

- MedFlux dashboard, study library, block builder, tutor/exam review, previous tests, progress, notes, markers, account and owner access controls.
- Complete catalog counts are visible while question content is requested one item at a time from the private R2-backed Worker. The APK contains no question database or media package. Answers and explanations are sent only after the server permits feedback for the block mode.
- Server-owned access decisions, manually approved trial and subscriptions, and synchronized answers, notes, and markers are implemented for the MedFlux project. Trial limits and idempotent block creation are enforced on the server.
- Permanent Android package `com.qynx.qbank`, with a retained signing certificate. The owner approved one migration from older review apps. Later versions keep this package and certificate and increase versionCode. Screenshots are enabled for owner testing. See [Android releases and migration](docs/ANDROID_RELEASE.md).
- The old local import, personal activation, video library, and offline question cache remain only as unreachable migration reference files. Do not run the NEO SQL files or its deployment templates against MedFlux.

## Build and deployment

The Android workflow generates the platform files with Flutter 3.47.2, runs Worker policy and Flutter regression checks, checks the APK for private content, and builds an optimized unsigned arm64 release. Signing runs outside CI with the permanent owner-controlled key; unsigned build artifacts must not be distributed. The Worker lives in `worker/` and uses the private `qynx-content-dev` R2 binding; its Supabase secret is configured in Cloudflare, never in the APK or Git. Supabase migrations live in `supabase/migrations/`.

See [architecture](docs/ARCHITECTURE.md), [content pipeline](docs/CONTENT_PIPELINE.md), and [Telegram drafts](docs/TELEGRAM_COPY.md). The question/media corpus is private and excluded from this repository.

## Verification boundary

Automated policy tests and Android build checks do not replace a real-device test of registration, owner MFA, trial approval, tutor/exam media and answers, paid access, expiry/revocation, and cross-device sync. A signed APK still requires real-device acceptance testing; automated checks do not establish that every device flow has passed. Admin operations require server-verified owner rights and MFA. Keep release signing credentials separate from NEO-QBANK and outside Git.

