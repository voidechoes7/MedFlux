# Permanent Android identity

The owner approved one migration on 2026-10-24. Earlier `review050` and
`review060` installs used lost ephemeral debug keys and cannot be replaced
in place. Do not produce another versioned application ID.

The canonical application is `com.qynx.qbank`, label `QYNX QBank`.
Its first permanent release is 0.7.0, versionCode 10. The certificate is pinned
in `android-release.json`. Increase versionCode for every subsequent release;
keep the application ID and certificate unchanged. No per-version activities
or launcher aliases are generated. Screenshots and supported screen recording are blocked with FLAG_SECURE from 0.7.9 onward, including owner screens.

## Signing and recovery

The workflow builds an **unsigned release**, with no signing credential, debug
signature, question database or media corpus. Its artifact is not installable.
Sign it outside CI with the owner's permanent PKCS12 identity. The owner's
private recovery file is named `QYNX-Signing-Recovery-PRIVATE.zip` and is kept
separately from the APK. It contains the keystore, its password, certificate,
and restoration instructions. Treat it as a private credential, never share
it with students or commit it to Git. Keep a second private offline backup.
Never generate a replacement key when this backup is unavailable.

Run `tools/sign_android_release.py --help`. For the first release only, use
`--initial-migration`. Every later release requires `--previous-apk`; the
signer rejects a different package, non-increasing versionCode, wrong
certificate, debug build, failed signature or failed 16 KB ZIP alignment.
This keeps private signing material out of GitHub logs and artifacts.

## One-time phone migration

1. In the old app, connect to the internet, leave the active question block,
   and confirm no "position has not synced" warning remains. Note the session
   position and time. Do not reset progress or delete sessions.
2. Install the permanent app and sign in with the **same existing account**.
   Do not create another account. Verify recent sessions, question position,
   answered questions, notes, bookmarks and owner access. Keep your existing
   authenticator enrollment; it belongs to the account.
3. Only after verification, uninstall old QYNX Review copies or remove obsolete
   launcher shortcuts. The permanent app will use normal Android updates.

The new package requires one sign-in. Cloud-synced account and study records
are retained; unsynced local elapsed-time metadata and cosmetic preferences
cannot be transferred from the old sandbox. Subsequent same-package,
same-signature updates retain the app's login and local preferences too.
No migration endpoint deletes or resets user data.
