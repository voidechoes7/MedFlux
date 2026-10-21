# QYNX development Worker deployment

The connected repository is `voidechoes7/QYNX-Medical-Qbank`, with Cloudflare Builds rooted at `/worker`. The current development deployment follows `codex/qynx-secure-foundation`. Cloudflare build IDs and Worker version IDs differ from Git commit IDs; open a build to see its source commit.

## Cloudflare build settings

In Cloudflare **Settings > Builds**, keep both **Production** and **Previews Base** rooted at `/worker`. The production command is `npx wrangler deploy`; the Preview command is `npx wrangler preview`. The canonical Worker configuration is `worker/wrangler.jsonc`. A fallback `wrangler.jsonc` at the repository root points at the same Worker source and development bucket because Cloudflare preview builds were observed to start at the repository root even while the dashboard showed `/worker`. Keep both configurations aligned until that build behavior is resolved.

The preview build for commit `80ac3c4` succeeded (Cloudflare build `09c3fe79`); production and preview must still be checked separately after future changes. Preview success verifies deployment configuration only, not account authorization, question delivery, or Android behavior.

## Runtime configuration

`wrangler.jsonc` defines the public QYNX Supabase project URL and a private R2 binding named `CONTENT` to `qynx-content-dev`. Previews have their own explicit URL and development R2 binding. Do not place question objects in a preview-accessible bucket until preview access and storage isolation have been reviewed.

The QYNX public Supabase URL and active `sb_publishable_` key are in the Wrangler runtime vars and Android config. They are public identifiers, not an access policy. Add the following runtime bindings through the Worker's **Settings > Variables and Secrets** section:

- `SUPABASE_SECRET_KEY`: a dedicated QYNX server-only Supabase secret key. Store this as a Cloudflare **Secret**. It bypasses row-level security; keep it out of source control, APKs, and build variables.
- `OWNER_USER_ID`: the QYNX owner's Supabase Auth user UUID once created; the database must also explicitly designate that user as an active admin.

The public `SUPABASE_URL` lives in `wrangler.jsonc`; it is not a credential. Cloudflare **Build variables** are available to the build process, not automatically to the deployed Worker's runtime. Never place server keys in Build variables.

## Verification

Run `npm test` in `worker/` before deploying. After deployment:

1. `GET /health` returns `200` with `{"status":"ok"}`.
2. Unsupported content and block routes return `404`; there is no public R2 object listing or question download route.
3. Once runtime keys are configured, unauthenticated `GET /v1/me` and `GET /v1/catalog` return `401`; valid QYNX user access must be checked against QYNX Supabase only.
4. A `503` from an authenticated route before secrets are configured is the intended fail-closed state. A successful health response alone does not mean login, subscriptions, questions, or progress are working.

This development Worker deliberately does not implement question delivery, trial block creation, answer revelation, payments, or administration yet. Do not upload a full question database to R2 or announce the application as ready.
