# QYNX development status (2026-10-21)

This private branch is an Android development candidate, **not a release**.

## Verified
- The supplied SQLite and media ZIP were checked structurally: 3,659 questions, 4,949 uniquely referenced media files, no missing media references, and 8,608 converted R2 objects. The converter preserved IDs across a second version test.
- The separate QYNX Supabase project contains 13 subject rows, 169 system rows and 3,659 question index rows. All question rows have `published=false`. No question text, images or answer keys were inserted into Supabase.
- Server-only SQL functions allocate blocks atomically, enforce one 40-question trial block per mode within an approved 24-hour grant, record immutable selections, finish blocks, and audit owner access changes. Direct anon/authenticated EXECUTE privilege is revoked.
- The Worker validates the bearer session, entitlement, block ownership and R2 object key before serving a single question or bounded media response. Tutor feedback follows a recorded answer; exam feedback requires finishing. Per-user approximate request limits and a 12-block rolling day paid limit are configured.
- 17 local Worker policy/HTTP tests pass. A debug Android APK of the earlier login/catalog shell built and contained no database or corpus. Subsequent study/admin UI builds are under CI verification.

## Still required before study can be called functional
1. On the owner's computer, run `tools/prepare_private_content.py` on the original DB and media folder. Store the private manifest safely for future stable IDs.
2. Upload **only** the converted `r2/` directory to the private `qynx-content-dev` R2 bucket using a bucket-scoped temporary credential. Verify 3,659 question objects and 4,949 media objects before setting any catalog rows published.
3. Add `SUPABASE_SECRET_KEY` as a Cloudflare Worker runtime Secret, not a GitHub secret or APK value. Configure `OWNER_USER_ID` after registering the owner in the separate QYNX Auth project and add that user ID to `qynx_admins` once. Enroll owner TOTP in the app.
4. Test the full registration → link code → trial approval → two 40-question blocks → plan grant → study → expiration/revocation → renewal sequence against real content. Exercise media, interrupted connections, cross-account reads, rate limits and UI on a physical Android device.
5. Complete secure playback of the 66 MP4 files and 7 MP3 files, question selection by subject/system, timer enforcement, bookmarks/analytics, QA of visual parity with useful NEO layouts, release signing, and backup/recovery. The current client displays images in memory but does not claim video/audio playback.
6. Build a release APK signed with a QYNX-only private keystore held by the owner. Record version, APK hash and installation notes. The existing debug artifact is ephemeral and unsuitable as the distributable product.

Question content must be temporarily delivered to an authorized device to display it. The app does not intentionally write stems, answers or media to persistent storage; a modified device or external camera can still capture visible content. Content shared with others or sold must be original or properly licensed.
