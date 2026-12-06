# MedFlux catalog releases

The app's Bank updates view compares the most recent authorized collection counts with its prior local check. It reads the same catalog used during study. Published questions are available from the Worker independently of the app release. Existing sessions continue to reference their stable question IDs.

## Verify a candidate content release

1. Record the source version and delivery date. Stage only questions and media authorized for the intended MedFlux audience. Keep the original files, IDs and media outside Git and Cloudflare's public web assets.
2. Convert with `tools/prepare_private_content.py` and pass `--previous-manifest` to carry forward the existing question namespace.
3. Run `python3 tools/audit_catalog_revision.py PREVIOUS_STAGING CANDIDATE_STAGING`. The receipt reports added, removed and revised questions, including revisions with no count increase. Review repeated stems and planned retirements before publishing.
4. Stage the verified assets in private R2, validate answer choices and media, and confirm access through the authenticated Worker. Publish catalog metadata only after all referenced objects are present. Retain the previous version's objects for open blocks until they can be retired safely.
5. Verify the available counts using a real account with the intended permissions. Save the aggregate release receipt for the next comparison.

## Q-Arena reference build

The user-supplied Android build `1.20261202` includes an updater and an embedded publisher URL. Its update code expects a signed `updates.json`, lists content sequences per Step and checks package SHA-256 values before applying an update. The reviewed version also supports a configurable source and mirrors. Keep the installed version and the remote content sequence distinct.

The embedded endpoint returned HTTP 522 when checked on December 6, 2026, so a live remote sequence and the publisher's release schedule remain unverified. Keep comparisons metadata-only. An available upstream update signals that a review is due. Publication in MedFlux requires an authorized source and a verified private release.
