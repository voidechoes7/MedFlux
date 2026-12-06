# MedFlux PWA deployment

Deploy the same validated Flutter web output to the branded Worker with `wrangler.medflux.jsonc` and to the existing installation origin with `wrangler.jsonc`. Both workers serve static frontend assets with no database or R2 bindings. The API continues at its established endpoint for compatibility with installed apps.

The existing origin retains its sessions and passkeys. The MedFlux origin has its own web storage and WebAuthn relying-party ID. On that origin, enroll a passkey after normal sign-in and owner MFA. Both origins are explicitly allowed by the API and use the same account data and server-side access controls.

The manual Cloudflare staging workflow still targets the existing compatibility worker. After a validated build, deploy the branded origin with `wrangler deploy --config deploy/pwa/wrangler.medflux.jsonc` using a frontend deployment token scoped to that Worker.