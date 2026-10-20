# QYNX QBank

Independent USMLE Step 1 QBank, in an early **foundation build**. The repository is private. The current entry point deliberately shows a development screen and cannot grant access to questions. Do not distribute or advertise an APK as a working QBank yet.

## Source audit (20 October 2026)

This repository was uploaded as one new commit from a NEO-QBANK source snapshot. It contains the Flutter study UI, block and timed-mode code, local SQLite progress, legacy content import, anonymous device activation, a video library (excluded from QYNX), and tests. It does **not** contain the native `android/` project, Gradle wrapper, `.gitignore`, workflow directory, Cloudflare Worker, backend for paid users, or a commercial question corpus. It contains old CI templates and SQL for personal activation that must **not** be applied to QYNX. No working APK can be built from this tree until the Android platform files are regenerated and reviewed. Do not copy the personal app's `.git` folder; this repository already has independent history.

The Dart package is now `qynx_qbank`; the attached QYNX logo is bundled as an image asset. The former local import and activation implementations remain for migration analysis, but the app entry point cannot reach them. Old platform and installer templates are reference material only.

See [architecture and audit](docs/ARCHITECTURE.md) for access rules and migration gates, [content preparation](docs/CONTENT_PIPELINE.md) for the rights and R2 plan, and [Telegram copy](docs/TELEGRAM_COPY.md) for draft announcements.

## Next implementation gates

1. Regenerate only the Android platform with a new QYNX application ID and implement Android secure-window behavior. Keep release signing private and independent.
2. Verify the **QYNX-only** Supabase project connection; implement migrations, RLS, manual administration, and account access with synthetic users. Never apply `database/cloud/*neo*.sql`.
3. Create a separate private R2 bucket and Worker; deliver one authorized question at a time. Remove local-content import, unrestricted search, file backups, and incompatible personal activation paths before enabling study UI.
4. Test the full account → approved trial → manually granted plan → study → expiry → renewal path, followed by signed APK and real Android device verification.

No service-role key, R2 credential, signing secret, question package, or payment reference belongs in this repository or the APK. All application copy is in English.
