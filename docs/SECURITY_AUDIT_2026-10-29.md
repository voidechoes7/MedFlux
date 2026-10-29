# QYNX distributed-client and authorization audit — 2026-10-29

Scope: delivered Android 0.8.3+24 (SHA-256 7f2f33b0d34e93466a52358b88f4b2a7a9906c74fb2c48a5db71e53f959d2dea), Windows release pipeline/bundle, main 2acdcf34e48182d8ade06c5ffad218e6c682d302, deployed Worker branch 7cba1c55bbf4691a5ff88afe08ef6b9a87318842, live database grants/RLS/admin roster and PWA session3.

## Verified before this change
- Android package com.qynx.qbank, code24/name0.8.3, APK v2 signature, expected retained certificate cb097aff2cafbcbb8c4f1d91346c088fb52e2a9fff6473cea2bf69eda8be2462.
- APK inventory has no bank database, question/media archive, signing key or server credential. Credential/JWT pattern scan of all ZIP entries found no privileged tokens. Binary manifest: backups false, fullBackupContent false, cleartext false; debuggable not enabled. Non-launcher exported profile receiver requires android.permission.DUMP.
- Windows compiled bundle inventory/credential scan passed tools/audit_windows_release.py. Its prior installer artifact name still said0.8.2; corrected release labels to0.8.3.
- Live database: one administrator, matching configured owner; all20 QYNX tables have RLS enabled and no direct anon/authenticated table grants. Public SECURITY DEFINER routines are not executable by those roles. No Supabase Storage buckets.
- Existing99 Worker authorization/media/session tests passed locally. Owner routes enforce verified Auth identity, live auth.sessions session, exact configured owner, active admin record and signed aal2 claim. User-editable metadata is not used for authorization.
- Content is fetched only through user/block/item access checks. Media membership and tutor/exam feedback gates run before private R2 reads. Full-bank source/archive has no client endpoint. Client study caches are bounded in-memory; session credentials use secure storage.

## Changes
- Owner-only WebAuthn passkeys for local PWA unlock, preserving existing Supabase session and MFA. Enrollment requires recent signed TOTP amr (10min); each ceremony has a120s database-backed, atomically consumed challenge bound to exact user/session/kind. Exact HTTPS origin/RP, user verification, signature and counter checks use pinned SimpleWebAuthn14.0.3. No biometric templates, password, private passkey key or auth tokens are stored in the passkey tables. No login/MFA bypass is introduced.
- New tables deny direct client access with RLS and grants restricted to service_role. Existing owner and student authentication/entitlements unchanged.
- Cache only public compiled PWA code/engine/assets for subsequent launches; API, media, arbitrary files and Authorization requests excluded. Release-specific cache and hash-versioned bootstrap/main retained. Loading phase text is more explicit.
- Windows artifact and installer labels aligned to0.8.3. Native authentication/media regression remains required in CI.

## Material limits and remaining findings
- This is a source/configuration/static-binary audit with targeted automated tests, not proof of absence of every exploit or a full independent penetration test. Pattern scans are not exhaustive secret detection. Physical iPhone Face ID acceptance and real-user cross-device login/progress must be checked separately; synthetic tests do not substitute for those.
- Authorized recipients can save individual questions/media they receive and automate enough legitimate requests to accumulate content.240requests/min/user is an abuse limit, not DRM or a durable daily extraction budget. Do not claim authorized bulk collection is impossible or that media cannot be downloaded because it streams.
- A published APK/EXE/PWA can be decompiled/analyzed by anyone, including AI. Endpoints and the publishable Supabase key are intentionally public and confer no server/admin privileges. Protection must remain server-side.
- Local locks and obfuscation do not protect a compromised/rooted device, an active stolen owner session or XSS. PWA encrypted local storage does not create a zero-knowledge boundary from scripts on its own origin.
- Windows installer currently lacks an Authenticode signing certificate; obtain one before promising publisher-verified Windows distribution. Android signature was checked.
- Supabase advisor reports leaked-password checking disabled; no paid setting/provider purchase was made. RLS-with-no-policy info findings are intentional deny-by-default for Worker-only tables. Performance advisor has pre-existing unindexed FKs; unrelated indexes were not changed.
- Direct probes from the executor reached Cloudflare error1010, so that response is not evidence of Worker authorization behavior. Public GitHub smoke checks independently validate deployed health and anonymous denial.

No Android replacement APK is required by a discovered bundled-secret or admin-authorization defect in this audit. PWA passkeys are an added feature, not a claim that all threats have been eliminated.

Additional local verification: actual P256/ES256 (the default iPhone passkey algorithm) registration/assertion verification passed in addition to RSA tests. These cryptographic fixtures are not a physical Face ID test.
