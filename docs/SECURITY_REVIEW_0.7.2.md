# QYNX 0.7.2 security review

Scope: active Flutter client, permanent Android packaging/signing, QYNX Worker, production Supabase grants/RLS/functions, private question/media delivery and owner subscription controls. This is a source/configuration review with automated regression and transaction-scoped database tests, not an independent penetration test or a physical-device attestation.

## Controls checked and strengthened

- All 13 public QYNX tables have RLS enabled. Anonymous and authenticated client roles have no direct table/view privileges. All public privileged RPCs deny both roles; the Worker holds the server credential.
- The client contains a Supabase **publishable** key, which identifies the public Auth API. It is not an administrator credential and must never be used as authorization. No server secret, owner password, authenticator seed or signing private key belongs in the APK.
- The Worker validates each bearer token using Supabase Auth, then checks the exact `session_id` against a live, owned, unexpired session and a non-deleted/non-banned Auth user. Signed-out tokens therefore cannot continue using QYNX until JWT expiry. The new minimal session RPC is service-role-only and returns a boolean, never session details.
- Student-controlled user metadata/body fields cannot assign owner status. User administration requires the configured owner identity, an active server-side admin record and verified MFA assurance from the same accepted JWT.
- Every question, prefetch, explanation and media request checks the authenticated account, block ownership and current access. Expired/revoked accounts cannot borrow another account's block. No public R2 object URLs are returned.
- Initial questions/prefetch omit solutions, correct answer identifiers and diagnostic topic titles. Explanation-only media remains locked until an authorized tutor answer or finished exam. Case history excludes preceding choices/solutions and now excludes preceding item prompts.
- HTTPS only; no-store responses, bounded media reads/ranges, sanitized errors and per-user request limits. HSTS added.
- Existing sessions migrate from plain shared preferences to Keystore-backed secure storage. The old copy is removed only after encrypted write/read-back verification. No question JSON or media cache is persisted by QYNX; short-lived RAM caches clear on background, expiry and study exit.
- Personal password changes require an email verification code. Passwords are never displayed. Global sign-out is available. Logout closes nested private routes, and the owner directory clears its in-memory list when backgrounded.
- Android disables app backup and cleartext traffic. Release builds use Dart obfuscation; symbol files stay outside the distributed APK. The application ID and permanent signing certificate remain unchanged and version code increases to 13.

## Database verification

The rollback-scoped `supabase/tests/security_release_072.sql` passed against QYNX production: a new non-owner gets a single 72-hour trial, appears in the owner directory, repeat sign-in does not extend the trial, only the owner can grant 1/3/6 calendar months or revoke, and invalid/borrowed/expired/deleted sessions are denied. Fixtures were rolled back; no real account's access/progress was changed.

The earlier `timed_trial_policy.sql` also covers automatic expiry, no block quotas and custom five-minute access. Server time controls expiry; client clocks do not grant access.

## Residual limitations and configuration finding

- No APK can be made impossible to inspect. Obfuscation raises effort but is not encryption or authorization. A legitimate user on a compromised/rooted device can capture content delivered for that user's authorized study. Temporary screenshot permission remains enabled for the owner's requested testing. It is not a confidentiality guarantee.
- Server secrets remain server-side. A public project URL and publishable key will be discoverable and are expected to be public; security relies on Auth, private database privileges, ownership checks and server-side access grants.
- The Supabase advisor still reports **leaked-password protection disabled**. This pre-existing Auth dashboard setting cannot be changed with the connected project's available database tools. Enable it in Authentication password settings when supported by the project's plan: https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection . The review does not claim it is enabled.
- RLS-with-no-policy informational notices are intentional: these tables are closed to client roles, and accessed only by the trusted Worker. Do not add permissive client policies merely to silence the notice.
- No on-device install, screen recording, root/jailbreak test, hardware-keystore attestation, SMTP end-to-end delivery test, or external penetration test was performed by the agent. Automated client tests exercise the relevant study/storage/UI behavior with fixtures; the signed release identity is verified separately.


## Release verification evidence

- Worker: 42 policy/HTTP/security tests passed, including the final metadata-minimization assertion.
- Flutter client: all 24 active-client tests passed for the final source, including the guarded-route logout regression, exam/tutor flow, clock, private media, account-session storage migration, subject/system filters, exhibits and reading styles.
- Python content conversion: 3 tests passed.
- Production database: all rollback-scoped trial, directory, plan, revocation and session tests passed. A subsequent inspection confirmed 13 private tables have RLS and zero public privileged RPCs are callable by client roles; the fixture accounts did not persist.
- Production API 9 is deployed. Anonymous owner-directory requests return 401.
- OSV queried all 109 resolved hosted-package versions / Git dependency commits from the reviewed lockfile; no known advisories matched at review time. This does not prove dependencies contain no vulnerabilities.
- The final signed build 13 APK contains no private content database/media bank, privileged key/token patterns or private signing material; Android backup, cleartext and debug mode are disabled. The final signed APK passed the same inventory, credential-pattern and manifest checks. The compiler's external debug-info warning was investigated: the packaged application ELF has no DWARF debug sections.
