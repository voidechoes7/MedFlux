# Preparing a QYNX question catalog for private delivery

**No commercial content has been uploaded or inspected in this repository.** The source screenshot shows a folder named `uworld-step-1-...` with `db.db` (~49.8 MB) and `media/` (4,949 items). The filename suggests third-party material. Establish written rights to reproduce and sell every question, explanation and image before migrating that content. Owning a copy or storing it in a private bucket does not itself provide those rights. Use original questions and original/licensed media for the commercial corpus.

## What the NEO reference actually does

The source adapter requires SQLite tables `Questions`, `Answers`, `Subjects`, and `Systems`. It reads stem HTML, explanation, correct answer, choices, subject/system IDs and media names from local `db.db`, then copies that database and media to private app storage. The subsequently supplied `db.db` was verified read-only: 3,659 questions and 19,551 answers, with `quick_check = ok`; see `docs/SOURCE_DATABASE_AUDIT.md` for structural findings without content disclosure. The NEO 0.7.11 APK was inspected as a ZIP: it contains local SQL schema assets and the old icon, **not** `db.db` or `media/`. The read-only structure audit confirms schema and basic answer/taxonomy links; the `media/` files, rendering and rights remain unverified.

## Local media audit before any upload

Run the read-only audit from the QYNX repository on the computer that holds
both files. On Windows (PowerShell, with Python 3 installed):

```powershell
py -3 tools\audit_qynx_media.py --db "C:\path\to\QBank\db.db" --media "C:\path\to\QBank\media" --report "C:\path\to\qynx-media-audit.json"
```

Only aggregate counts go in the report; no question text, answer, image or
filename is exported. Check `sqlite_quick_check = ok`,
`missing_unique_references = 0`, `duplicate_casefolded_basenames = 0`
and `unsafe_or_remote_references = 0`. The supplied database alone has
3,659 questions and 4,949 unique media references. The reported media
directory should contain the corresponding 4,949 files. Send only this
aggregate report for review, never R2 credentials.

Cloudflare's eventual destination is **R2 Object Storage > qynx-content-dev >
Objects**, with public bucket access disabled. Upload individual, converted
private question objects and controlled media objects after conversion. Do
not upload the raw SQLite database or a ZIP as a runtime object. For thousands
of files use a bucket-scoped R2 S3 credential and a local bulk uploader
(e.g. rclone), then verify object counts before enabling question routes.

## Conversion plan for content with commercial rights

1. Keep the source corpus offline on your own computer in an encrypted working directory. Make a separate working copy. Do not upload `db.db`, a ZIP, a full JSON export or the media folder to GitHub, this chat, the Android APK or a public bucket.
2. Inspect the working copy locally for tables, counts, missing explanations, answer consistency, HTML media references and orphan/missing media. Record a content version, an item count and integrity report without copying question text into logs. Verify provenance and rights for each item.
3. Convert each question into a small, versioned private R2 object with stem, choices, solution, explanation and *opaque* media references. Store media as separate private objects, with controlled file types and safe HTML/media rewriting. Do not preserve original filenames or paths in the client. Keep a private catalog in Supabase mapping opaque IDs, taxonomy and version to object keys. Generate a separate **aggregate-only** public catalog with all subjects, topics and counts.
4. Test conversion with original synthetic questions and a few licensed images first. Check all explanations, choice order, media orientation, duplicate IDs, broken HTML and missing resources. A Worker reads a single question internally from R2 only after account and entitlement checks. For media, serve bounded bytes through a Worker route authorized for that user's current question; no public bucket URL or long-lived signed URL.
5. After a verified converter and R2 bucket are ready, upload only the converted objects and authorized media to the private bucket using a local bulk tool such as `rclone` or an S3-compatible CLI. Credentials stay locally in a private configuration or short-lived environment, never in GitHub, APK or chat. Compare per-object counts/checksums, test retrieval through the Worker with synthetic users, then publish the new content version. Keep the previous content version available for in-progress sessions until safe retirement.

R2 dashboard upload is suitable for a few test objects. For thousands of media files use a CLI with resumable/retry behavior and local verification. A direct upload of `db.db` would create one large object that an incorrectly authorized route could leak wholesale and would not provide efficient one-question delivery. An R2 object being private does **not** stop an authorized user from copying visible content.

## Local conversion validated against the supplied personal package

The four uploaded parts formed one complete ZIP with 4,949 media files.
Their ZIP CRC checks pass. Every unique database media reference, including
answer-choice HTML, resolves to exactly one archive member; there are no
unreferenced archive members. The converter identified 17 PNG images named
`.jpg`, one JPEG named `.png`, and two references to a missing parent
question. It uses actual file signatures for media MIME types and keeps the
two orphaned questions as independent items.

Run `tools/prepare_private_content.py` on your computer with Python 3:

```powershell
py -3 tools\prepare_private_content.py --db "C:\path\to\QBank\db.db" --media "C:\path\to\QBank\media" --out "C:\path\to\qynx-private-staging" --version 1
```

The output has exactly 3,659 private question JSON files and 4,949 private
media files under `r2/private/v1/`. The CSV catalog and private manifest stay
**outside** the `r2/` directory, and must never be copied to the bucket
alongside public assets or sent in chat. A future conversion must pass
`--previous-manifest` so question IDs remain stable for synchronized progress.
The converter is not an app-facing importer: the admin app will publish
approved content after server-side validation. Do not expose raw upload routes
to students. The development Worker has authenticated block, question and media routes. The catalog metadata is loaded in QYNX Supabase with all 3,659 questions unpublished. No R2 objects have been uploaded or published. Upload only the converted `r2/` objects after creating a bucket-scoped credential; verify every object before setting `published=true`. There is not yet a content publishing route in the app.

## UX and network behavior

The Android app can show the **entire catalog** (topics and aggregate question counts) to a registered trial or unpaid account. Creating a block, obtaining a question and revealing a solution always require online authorization. On paid plans, all licensed questions can be selected by the server across blocks, subject to reasonable request limits. During trial the server permits exactly two blocks of 40: one tutor, one exam, within 24 hours from approval. Locally cache non-sensitive catalog counts and aggregate progress if useful; do not persist stems, explanations, answer keys or images. Hold one displayed question and its bounded media in memory, clear on background/sign-out, and re-fetch after a network interruption.

This file describes the ingestion process. Upload and testing in the private development bucket precede publication. Distribution to others requires rights to the content.
