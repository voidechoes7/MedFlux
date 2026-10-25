# Account continuity contract (API 13)

Android and a future Windows client use the same Supabase project and HTTPS
Worker. The verified Auth subject is the only study-history partition; OS,
profile name and exam preference never determine identity or permissions.
Keep the same Android package/certificate for updates. A Windows implementation
must store Auth refresh credentials in the OS credential vault and keep question
content/media in bounded, short-lived memory, matching Android.

## Profile and access

`GET /v1/profile` returns `profile: null` or `{displayName, examGoal}`.
`POST /v1/profile` accepts only those two profile fields; goals are `step1`,
`step2ck`, `step3`. A goal does not unlock a future bank or grant permissions.
Use `X-Qynx-Platform` with a generic OS label only. No device fingerprint is used.

`GET /v1/me` supplies serverTime and the fixed expiresAt. Display remaining days
from this response; a sign-in must never create a second trial or move expiresAt.
The root guard checks on foreground and every 15 seconds, retains a known
deadline through connectivity failures, and hides routes before signing out.
An expired trial reports `accessReason: trial_expired`; a revoked device reports
401. A network failure must not render zero progress or erase the last confirmed
totals.

## Study state and devices

All block manifests, attempts, cursor and elapsed time reside on the server.
The SQL answer transaction rejects conflicting submissions and clock updates use
the greatest known elapsed value, so stale clients cannot rewind an exam.
Refresh profile, progress, blocks and availability after returning to foreground
and after study navigation. Do not upload a full local progress copy as truth.

`GET /v1/sessions` lists only the authenticated account's live Auth sessions with
generic platform, timestamps and current-device flag. `POST` with `action` equal
to `revoke`, `others`, or `all` requires `confirmation: SIGN_OUT`; `revoke` also
requires sessionId. QYNX records a permanent deny marker for that session ID and
checks it on every API request, including refreshed JWTs. Clients also call the
official Auth signOut scope for current, other or global sign-out. No client can
read Auth tables, see tokens, or revoke a different account's sessions.

## Recovery

Study checkpoints keep the latest ten snapshots per account. Capture occurs
after completed blocks, every ten additional responses (or after a five-minute
interval on further activity), periodic authenticated visits, and transactionally
before an explicit session deletion, progress reset, or restoration. Recovery
point capture failures before deletion/reset abort that destructive transaction.
After a successful answer, a separate checkpoint failure must not undo the saved
answer; a generic warning is emitted for operations monitoring.

Owner recovery is gated by live owner identity, active admin membership and MFA
at `POST /v1/admin/users/{subject}/recovery`. Supported actions: list, capture,
export, restore. The service-only RPC rechecks the owner/subject boundary.
Restore requires `confirmation: RESTORE_PROGRESS` and exactly one checkpointId
or encrypted backup plus passphrase. It merges missing blocks, item pointers,
attempts and markers, leaves existing responses intact, restores resumed clocks
paused, and never restores or changes Auth, profile or access grants. The whole
restore rolls back on invalid or foreign-account item pointers.

Snapshots contain UUIDs, session settings, selected responses, correctness,
cursor, elapsed time and marker metadata. They exclude passwords, tokens,
email/name, note text, question stems, answer-option text and media. Notes are
not part of this recovery format.

Independent `.qynxbackup` exports use a separate 20+ character passphrase,
PBKDF2-SHA256 (100,000 iterations), random 16-byte salt and AES-256-GCM with a
random 12-byte nonce and fixed format-bound authenticated data. The passphrase
is never persisted; keep a high-entropy multiword phrase in a password manager.
The Android system file picker saves only the encrypted envelope. Import rejects
a changed envelope, incorrect passphrase, malformed format or mismatched account.

Database-local checkpoints do not replace an independent backup against total
project/database loss. Export encrypted recovery files and configure provider
database backups/PITR as appropriate. Restoration of study history requires the
same account UUID and compatible catalogue IDs; it does not recreate an Auth
account or the protected question bank.
