# QYNX QBank

Independent Android USMLE Step 1 study app. This is a private development repository. The active Flutter entry point uses QYNX email/password accounts and a separate Cloudflare Worker and Supabase project. NEO-QBANK production is not modified.

## Current development build

- QYNX-branded dashboard, study library, block builder, tutor/exam review, previous tests, progress, notes, markers, account and owner access controls.
- Complete catalog counts are visible while question content is requested one item at a time from the private R2-backed Worker. The APK contains no question database or media package. Answers and explanations are sent only after the server permits feedback for the block mode.
- Server-owned access decisions, manually approved trial and subscriptions, and synchronized answers, notes, and markers are implemented for the QYNX project. Trial limits and idempotent block creation are enforced on the server.
- Independent Android package `com.qynx.qynx_qbank`; secure Android window. The development APK is built in [QYNX Android development APK](.github/workflows/qynx-android-dev.yml) with an ephemeral debug signature. It cannot be updated in place across differently signed builds.
- The old local import, personal activation, video library, and offline question cache remain only as unreachable migration reference files. Do not run the NEO SQL files or its deployment templates against QYNX.

## Build and deployment

The Android workflow generates the platform files with Flutter 3.47.2, runs Worker policy tests and Flutter analysis, checks the APK archive for a bundled database/media folder, and uploads an arm64 debug APK. The Worker lives in `worker/` and uses the private `qynx-content-dev` R2 binding; its Supabase secret is configured in Cloudflare, never in the APK or Git. Supabase migrations live in `supabase/migrations/`.

See [architecture](docs/ARCHITECTURE.md), [content pipeline](docs/CONTENT_PIPELINE.md), and [Telegram drafts](docs/TELEGRAM_COPY.md). The question/media corpus is private and excluded from this repository.

## Verification boundary

Automated policy tests and Android build checks do not replace a real-device test of registration, owner MFA, trial approval, tutor/exam media and answers, paid access, expiry/revocation, and cross-device sync. This debug APK is for personal testing, not a signed release or an assertion that the full flow has passed. Admin operations require server-verified owner rights and MFA. Keep release signing credentials separate from NEO-QBANK and outside Git.
