# QBank commercial starter (source handoff)

This is a **clean source snapshot** of NEO-QBANK 0.7.11, taken from commit
`aed5a425818927e8b9b1cf6e4fa099b90590563d`. It includes the Flutter
interface and app logic for Android, iOS, and Windows; local SQLite schemas;
Supabase activation and encrypted sync code and SQL; the private R2 video
Worker; tests; native integration; and installer scripts.

It is a starting point for a **different product**. It does not include a
commercial SaaS backend, checkout, subscriptions, signup portal, production
deployment, or rights to third-party question/video content.

## Important separation from the personal app

- The original Supabase URL and publishable key were removed. Supply the URL
  and **publishable** key of a new project using the two `--dart-define`
  parameters in `lib/src/data/cloud_config.dart`. Never ship a `service_role`
  or Supabase secret key in a client application.
- No personal QBank database, questions, answer packages, media, videos,
  progress database, Cloudflare credentials, activation codes, signing files,
  installers, or original Git history are included.
- The workflows are under `ci-templates/`, so publishing this repository
  does not start three installer jobs. Move and adapt them to
  `.github/workflows/` only after your new backend, app IDs, signing keys,
  and billing limits are ready.
- The source still uses NEO-QBANK's provisional display name, logos, Dart
  package name, Android application ID, iOS bundle ID, and Windows installer
  identity. Change **all** of these for your new product before installing it
  alongside the personal app or distributing it. A new Android signing key
  will also be needed for the new app ID; keep that key and password offline.
- The Worker is a personal private-video gateway. Its shared bearer token
  is **not** subscriber authorization. A paid multi-user catalog needs
  per-user entitlements, server-side checks and short-lived playback access.

## Publish to your other GitHub account with GitHub Desktop

1. Download and **extract** the ZIP on your computer. Do not upload the ZIP as
   one file to GitHub: that would not create a usable source repository.
2. Sign in to the intended GitHub account in GitHub Desktop. Select
   **File → Add local repository**, then select the extracted folder. It
   contains one clean initial commit and **no remote** pointing to the
   personal repository.
3. Select **Publish repository**, enter your new repository name, and keep
   **Keep this code private** checked. Verify the destination account before
   publishing.
4. If you prefer the terminal, create an **empty private** repository in the
   new account, then inside this folder run:

   ```bash
   git remote add origin https://github.com/YOUR_NEW_ACCOUNT/YOUR_NEW_REPO.git
   git push -u origin main
   ```

This is a snapshot, not a fork: earlier public/private commit history does
not travel to the new account.

## Development setup

Use the Flutter version in the CI templates (3.47.2) or a compatible stable
version. Run `flutter pub get`, `flutter analyze`, and `flutter test`. The
private video Worker has a separate `node --test cloud/video-worker.test.mjs`
test. No personal backend account is required to inspect the code or run the
local tests.

Before testing cloud activation/sync, create a **separate** Supabase project,
review the SQL in `database/cloud/` and apply it only to that new project.
Enable the required authentication mode, verify RLS and RPC permissions, and
test with synthetic users. The existing SQL represents the personal app's
activation model; do a security review before exposing a commercial service.
Build-time client configuration uses:

```bash
flutter run \
  --dart-define=COMMERCIAL_SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=COMMERCIAL_SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```

The new app also needs its **own** private R2 bucket and Worker secrets if
video streaming is retained. `cloud/wrangler.toml.example` is a template,
not a deployed connection.

## Before a commercial launch

Replace branding and app identifiers; define your content rights and author
or license questions/media; add real accounts, subscriptions and payment
webhooks; enforce entitlements on a trusted backend; test revocation and
expiry; review Supabase RLS and the video gateway; establish privacy terms,
support, backups and recovery; then sign and test each platform. The current
offline content import feature and personal activation system do not by
themselves provide those SaaS controls.
