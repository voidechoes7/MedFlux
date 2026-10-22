# QYNX private content import

The eight uploaded objects belong in the private R2 bucket `qynx-content-dev`:

- `incoming/db.db`
- `incoming/qynx-media-01.bin` through `incoming/qynx-media-07.bin`

The `.bin` objects are consecutive byte ranges of one media ZIP. They are not
individual media files. R2 does not unzip or interpret them.

The manually dispatched GitHub Actions workflow
`.github/workflows/import-private-content.yml` reads these private objects
through the R2 S3 API. It checks the exact SHA-256 of the SQLite database,
each of the seven chunks, and the reconstructed ZIP, then runs the existing
converter. It checks the stable UUID namespace and output counts against
`tools/manifest.private.json`, uploads 3,659 question JSON objects and 4,949
media objects under `private/v1/`, and verifies each object with a HEAD
request and SHA-256 metadata. If any check fails, it leaves the Supabase catalog
unpublished. A retry may overwrite already-uploaded private objects with the
same content.

The workflow runs on an ephemeral runner. Questions and media do not enter
GitHub commits, artifacts, or logs. The repository records only source hashes,
counts and the stable namespace. Do not use a public bucket URL, share a ZIP,
or put R2/Supabase administrative credentials into Android.

## Owner setup (one step at a time)

1. In Cloudflare, create an R2 API token scoped to this bucket with object
   read and write permission. Store its Access Key ID and Secret Access Key
   somewhere private. Do not send either one in chat.
2. In this private GitHub repository, add Actions secrets
   `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID` and `R2_SECRET_ACCESS_KEY`.
3. After the workflow exists on the default branch, manually run
   **Import private QYNX content**. Inspect the run for
   `Verified 3659 private questions and 4949 private media objects in R2.`
4. Independently check object coverage and the Worker against the QYNX-only
   Supabase catalog before changing `published` to true. The catalog is not
   a content copy. Never enable access based on the workflow log alone.

Separate configuration is required for the live Worker:
`SUPABASE_SECRET_KEY` as a Cloudflare Worker secret and `OWNER_USER_ID`
for the owner's own confirmed Supabase Auth account. Enable MFA for that
account; the admin route requires a verified AAL2 session. Release signing
requires a QYNX-only keystore, held outside the repository.

An Android debug APK can demonstrate the client interface but is not a
working release until sign-up, owner trial approval, private question delivery,
answer feedback, synchronization, expiry/revocation, and a real Android device
have passed end-to-end tests.
