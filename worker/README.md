# QYNX private study API v5

Questions and media live in private R2. All endpoints verify the Supabase bearer identity and scope blocks, attempts, notes and markers to that identity. Question and media responses are `no-store`.

`GET /v1/blocks/:id/prefetch` returns at most the authorized block's 40 stems and options, never solutions or answer keys. The client keeps this data only in RAM under a 60-second renewable access lease and clears it on background, exit, expiry or failed authorization. Image memory is bounded to 30 MB; there is no on-disk question package. Foreground access is rechecked at most every 45 seconds. This reduces waiting; client memory cannot provide absolute copy prevention.

`POST /v1/blocks/:id/position` optionally stores elapsed active seconds and paused state. Exam practice uses 90 seconds per question. The app excludes pauses and loading from the active stopwatch and persists only study metadata locally as a recovery fallback.

`GET /v1/admin/users` is restricted to the configured owner, an active admin row and a verified AAL2 session. It returns a paginated directory with email, registration/sign-in times and approximate network/activity metadata. Password hashes, credentials and MFA secrets are never returned. `/v1/admin/access` supports a user UUID or a private link code; all changes are audited.

The 0.5 migration prepares the requested single three-day trial with flexible blocks and the existing daily allocation guard. **Production trial constraint changes remain pending explicit user approval after automatic review rejected removal of the old trial-size/mode restrictions.** The independently deployed directory, clock and access-management functions do not remove these restrictions. `qynx_register_visit` in production currently records metadata only; automatic three-day enrollment remains pending with the trial policy.

Run `node --test test/*.test.mjs` for authorization and API regression tests. No credentials or question source content should be committed.
