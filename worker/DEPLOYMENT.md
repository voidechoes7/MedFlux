# QYNX development Worker deployment

The connected repository is `voidechoes7/QYNX-Medical-Qbank`, with Cloudflare Builds rooted at `/worker`. The current development deployment follows `codex/qynx-secure-foundation`. Cloudflare build IDs and Worker version IDs differ from Git commit IDs; open a build to see its source commit.

## Cloudflare build settings

In Cloudflare **Settings > Builds**, keep both **Production** and **Previews Base** rooted at `/worker`. The production command is `npx wrangler deploy`; the Preview command is `npx wrangler preview`. The Worker configuration is `worker/wrangler.jsonc`, not a file at the repository root. The Preview root directory is a separate dashboard setting and must be saved there even when the Production root already shows `/worker`.

A successful production deployment does not prove the PR Preview build succeeded. Check the latest PR Preview build separately after changing Preview settings; its log should detect `worker/package.json` and must no longer report a missing `previews` block.

## Runtime configuration

`wrangler.jsonc` defines the public QYNX Supabase project URL and a private R2 binding named `CONTENT` to `qynx-content-dev`. Previews have their own explicit URL and development R2 binding. Do not place question objects in a preview-accessible bucket until preview access and storage isolation have been reviewed.

Add the following runtime bindings through the Worker's **Settings > Variables and Secrets** section, as Cloudflare **Secret** values where applicable:

- `SUPABASE_PUBLISHABLE_KEY`: QYNX Supabase publishable key. It is public by design but may be configured as a runtime variable.
- `SUPABASE_SECRET_KEY`: a dedicated QYNX server-only Supabase secret key. Store this as a Secret. It bypasses row-level security; keep it out of source control, APKs, and build variables.
- `OWNER_USER_ID`: the QYNX owner's Supabase Auth user UUID once created; the database must also explicitly designate that user as an active admin.

The public `SUPABASE_URL` lives in `wrangler.jsonc`; it is not a credential. Cloudflare **Build variables** are available to the build process, not automatically to the deployed Worker's runtime. Never place server keys in Build variables.

## Verification

Run `npm test` in `worker/` before deploying. After deployment:

1. `GET /health` returns `200` with `{"status":"ok"}`.
2. Unsupported content and block routes return `404`; there is no public R2 object listing or question download route.
3. Once runtime keys are configured, unauthenticated `GET /v1/me` and `GET /v1/catalog` return `401`; valid QYNX user access must be checked against QYNX Supabase only.
4. A `503` from an authenticated route before secrets are configured is the intended fail-closed state. A successful health response alone does not mean login, subscriptions, questions, or progress are working.

This development Worker deliberately does not implement question delivery, trial block creation, answer revelation, payments, or administration yet. Do not upload a full question database to R2 or announce the application as ready.
