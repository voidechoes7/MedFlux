# QYNX Cloudflare PWA migration

End-user URL: https://qynx-pwa-web.voidrunner-812.workers.dev/

## Deployment

The frontend is a separate, assets-only Worker, `qynx-pwa-web`. It has no database, R2, secret or API service bindings. Preview URLs are disabled. No domain purchase is required for its workers.dev URL.

Copied the exact static output from Sites source commit b804185f8827f73f07cb8063d3b3de56c5b7dc74 (version 16), revision 75cfab56eedf0d9b. No Flutter rebuild or UI redesign. Manifest, service workers, immutable release files and iOS touch repair were preserved. Registered 102 files / 62149455 bytes with Workers Assets, uploaded missing hash buckets using a short-lived upload session, and deployed through the authenticated Cloudflare connector. No account token was placed in source, files or chat.

Final frontend deployment: 6691531dee6a4ff1867b14d873d8b766. Direct upload requires the _headers contents in assets.config._headers; merely uploading a file of that name does not apply it. Final metadata restores cache policy and adds HSTS, MIME-sniffing/frame protections, no-referrer, restrictive device permissions and a frame/object/base CSP. The exact headers are tracked in deploy/pwa/_headers; pass them in asset metadata or copy the file to the build root for Wrangler releases.

API deployment: 630359d4c1d54e6c98979eb1377a01cd. Previous API version for rollback: 0561089b-c282-4f9a-8483-94982d384c35. The API's existing bindings, rate limiter, secrets and compatibility date were retained. Patched only the compiled passkey module and exact CORS allowlist, with before/after SHA-256 guards and syntax/runtime tests. Corresponding source changes are included in this commit. The source map was removed from the patched upload to avoid stale mappings.

## Passkeys

Both exact frontend origins are temporarily allowed. Passkey RP IDs remain exact hostnames, never workers.dev or a wildcard. The additive `qynx_passkeys_origin_scope` database migration adds rp_id to credentials and challenges. Existing rows default to the original Sites hostname. New records and all credential/challenge queries are scoped to the request's allowlisted hostname. Existing Sites passkeys remain usable there; register a new passkey after signing in with MFA on the Cloudflare origin. Private keys and biometric data are not sent to QYNX.

## Security evidence and limits

- Public output guard passed: no known private database/media/archive formats or privileged key formats found. This is not a complete secret scanner.
- All 26 PWA shell, cache, update and iOS touch-repair tests passed.
- 10 existing CORS/WebAuthn tests passed, including real RSA and ES256 signature checks, wrong origins/signatures/UV, replay and owner/MFA enforcement.
- 3 new origin-isolation tests passed against source and again against the exact patched deployed module (6 executions).
- Live database: all 22 QYNX public tables have RLS enabled; zero allow anon/authenticated SELECT. All 31 QYNX RPC signatures inspected deny anon/authenticated EXECUTE.
- Live R2 content bucket: r2.dev disabled; zero public custom domains.
- The existing API retains Supabase user verification, live session checks, subscription/trial checks, fixed-owner identity, AAL2 and active-admin checks. These were not relaxed for hosting migration.
- Supabase advisor reports breached-password protection disabled. This remains open; see https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection . The 22 RLS-with-no-policy INFO notices match the intentional server-only model.
- Live HTTP checks: frontend HTML/manifest/revision/service worker/main bundle returned 200; main bundle SHA-256 matches the source artifact. Both allowed origins received 204 preflight; requests without a session returned 401. Attacker origin returned 403; admin/passkey/catalog/block endpoints returned 401 without authentication. API responses are no-store.
- Cloud browser rendered the deployed sign-in screen. Physical iPhone Home Screen, authenticated account/subscription flows and Face ID were not exercised in this environment. Do not describe these as verified end-to-end or claim absolute extraction prevention. Authorized displayed questions can still be copied.

## Installation and cutover

Open the Cloudflare URL in Safari, sign in with the existing account, and add this origin to Home Screen. The old Sites icon cannot change origin or transfer its local session/passkey. Check synced progress before removing it. Sites remains available unchanged as a temporary fallback; restrict or retire it after iPhone acceptance. It is not yet owner-private.

The prior manual GitHub Actions deployment workflow is prepared, but has not been registered on the default branch or configured with deployment credentials. This connector-based publication does not establish automatic deployments on every push. Future releases must be explicitly published to this same Worker until CI is configured.
