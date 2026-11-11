# Dedicated QYNX PWA deployment

Status: migration staging is prepared; no Cloudflare deployment or API-origin cutover has occurred.

This config targets only `qynx-pwa-web`, never `qynx-medical-qbank`. It has no R2, Supabase, database or service bindings. Its public output is `build/web`, not the repository root.

`QYNX PWA Cloudflare staging` is a manual workflow. Default behavior builds and validates an artifact without publishing. It needs to be registered on the repository default branch before manual dispatch is available. Select the reviewed migration source ref so all existing PWA fixes are included. Publishing the frontend requires the GitHub environment `qynx-pwa-frontend`, an account ID variable and a narrowly scoped Cloudflare frontend deployment token stored directly in GitHub Secrets. Never paste a token into chat. Configure environment protection/review appropriate to the account.

The frontend can initially use its assigned workers.dev address; no domain purchase is required. A successful static deployment is not a completed migration: the API currently accepts only the Sites origin, and passkeys are bound to that old RP. Keep these checks restrictive until the exact new origin exists, then implement/test the explicit transition.

Keep Sites operational during staging and iPhone acceptance. After acceptance, restrict it to owner-private access if retained briefly for rollback, or retire it. Do not maintain a permanently independent admin application with weaker authorization. Normal administration should use the stable production PWA and the existing owner/MFA protections.

First publication is a new origin: sign-in and passkey enrollment are required there. Subscription checks remain server-side. Sharing the URL must never confer access to private questions or admin endpoints.
