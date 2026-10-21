# QYNX deployment status — 2026-10-20

## Supabase

- Isolated QYNX business project: `qxmoeeghcjgklwrnnwtp` (`QYNX-qbank`), `us-east-1`, active.
- Initial `public` tables: none. Initial tracked migrations: none.
- The project-created `public.rls_auto_enable()` event-trigger function inherited public execution. Applied migration `restrict_rls_auto_enable_api` and recorded its SQL in `supabase/migrations/20261020215830_restrict_rls_auto_enable_api.sql`.
- Verified `anon` and `authenticated` cannot execute that function. Security advisor: zero findings after the migration.
- Revoked automatic `anon`/`authenticated` default grants for future `public` objects owned by `postgres`; recorded in `supabase/migrations/20261020220017_revoke_postgres_public_api_default_grants.sql`.
- Owner's screenshot shows `Integrations > Data API > Automatically expose new tables` OFF; exposed tables list is empty and exposed functions count is 0/1. The isolated project still has no public tables and the security advisor reports no findings. Internal `supabase_admin` default ACL entries remain visible to SQL, so inspect actual grants and RLS on every new table rather than assuming a toggle alone is sufficient.
- No student records, payment details, question objects or question text have been uploaded.

## Content storage sequence

1. Create an empty private R2 bucket for development. Keep both `r2.dev` and public custom-domain access disabled. Do not upload the photographed `db.db` or `media/` folder.
2. Implement and test the QYNX Worker against synthetic original questions; it must accept a verified Supabase access token, check server-side access, select an active block, and read only authorized object keys through a private R2 binding. Never proxy a whole SQLite file.
3. Prepare and validate an ingestion pipeline for original or commercially licensed content. Convert questions to small objects, replace media references with opaque names, audit counts and hashes, and upload with a bulk S3-compatible client only after content rights and tests are verified.
4. Publish only aggregate topics and counts to unpaid accounts. Trial approval permits one tutor block of 40 and one exam block of 40 within 24 hours, whichever limit occurs first. Preserve the existing NEO study layout while replacing the data source and authorization.

Source folder names do not determine ownership or commercial reuse rights. The reference source was named after a third-party question bank; no conversion or upload of that material is authorized by a rename.

## Next verification gate

Bucket private access, Worker authorization and sample question retrieval must pass before any real corpus upload. The Android app is not a sales-ready QBank at this stage.
