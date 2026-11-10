# QYNX independent PWA hosting — preparation, not cutover

Recommended target: a separate Cloudflare Workers Static Assets project named `qynx-pwa-web`. The existing `qynx-medical-qbank` Worker remains the authenticated API. Supabase remains the identity/progress store and R2 remains private content storage. Vercel static hosting is also possible, but it does not inherently strengthen API authorization or fix iOS touch handling.

## Prepared

- `deploy/pwa/wrangler.jsonc`: static frontend only, separate name, no R2 or database bindings and no backend secrets.
- `tools/check_pwa_public_release.py`: reject known database/media/backup/source-map artifacts, privileged Supabase secret formats and service-role JWTs; check immutable release coherence. It never echoes key values. This is a guard against known mistakes, not proof that every possible secret or embedded question can be detected.
- Five synthetic guard regression tests pass. The guard also passes on the currently published web-16 output. This is not a full penetration test or a physical-iPhone acceptance result.

## Source findings as of 2026-11-10

- API authenticates with Supabase and checks the exact live session.
- Owner authorization checks exact owner ID, signed AAL2 and active server admin record; a client-provided role or visible menu cannot grant access.
- Admin user listing explicitly selects allowed fields and excludes password/hash/token records. It currently includes email, IP/country and session metadata; minimize that collection and visibility as part of the privacy audit.
- CORS accepts only the existing Sites origin. Passkey RP ID, request origin and client-data verification are also hardcoded to that origin. A new host must NOT be authorized with wildcard origins or by trusting the incoming Origin dynamically.
- Passwords are handled by Supabase Auth. Normal admin UI must not return plaintext passwords or their hashes. A site owner controls deployed code, so this is not a guarantee against a malicious future frontend change.

## Migration sequence

1. Choose a stable HTTPS origin controlled by the business. Do not invent or purchase a domain during preparation. Connect the Cloudflare business account through a supported integration or authenticated Wrangler session; never paste API tokens in chat.
2. Build the tested release with the existing web workflow and run `python tools/check_pwa_public_release.py build/web`. Retain previous immutable `qynx-builds/` directories when updating an existing host.
3. Stage the static output in the separate frontend project using this explicit config. Never deploy the repository root and never use the backend's root `wrangler.jsonc` for frontend publication.
4. Introduce explicit, tested production-origin configuration in API CORS and passkeys; record challenge origin/RP if supporting both origins during cutover. Configure any Supabase redirect URLs actually used by the auth flow. Keep all admin/MFA/session checks intact.
5. Test signed-out access, student versus owner endpoints, cross-user IDs, expired/revoked sessions, challenge replay/cross-origin passkeys and content enumeration/rate limits. Verify actual deployed headers and private R2 access. CORS alone is not authorization and rate limits cannot stop all copying by authorized users.
6. Test on a physical installed iPhone: keyboard dismissal, repeated taps, scrolling, dialogs, background/resume, media, lock/passkey and an update while studying. Retain password fallback and recent MFA for new owner passkeys.
7. Share the new stable URL only after acceptance. Users add the NEW origin to Home Screen once; the existing Sites icon cannot change its origin. Browser storage/sign-in and passkeys do not automatically transfer between unrelated domains. Cloud progress follows the same account; preserve any unsynced work before switching.
8. Retire Sites only after acceptance and a rollback window. No live origin, DNS, authentication or backend configuration was changed by this preparation.

## Security acceptance boundary

Never promise that source code cannot be analyzed, that a visible question cannot be copied, or that an APK/PWA is theft-proof. Keep question banks and privileged credentials off public bundles; enforce owner/tenant/session/subscription rules on every server request; use restrictive cache policy for private responses and narrowly scoped deployment credentials. Evaluate CSP against Flutter/Wasm and media before enforcement; do not claim an untested policy is safe or compatible. Use a reviewable/pinned release pipeline and abuse controls, with privacy-preserving monitoring, rather than treating obfuscation as authorization.

Read-only database verification: all 22 current public qynx_* tables have RLS enabled and deny direct SELECT privileges to anon and authenticated. This does not by itself audit RPC/function authorization or every write path; those adversarial tests remain an acceptance requirement.
