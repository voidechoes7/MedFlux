# QYNX user email flows

Students use QYNX email/password only. They never access a Supabase dashboard.
The owner configures these Auth email templates once, keeping Confirm email enabled.

## Confirm signup
Subject: Verify your QYNX account

```html
<h2>Verify your QYNX account</h2>
<p>Enter this six-digit code in the QYNX app:</p>
<p style="font-size:28px;letter-spacing:6px"><strong>{{ .Token }}</strong></p>
<p>If you did not request this, ignore this email. Never share this code.</p>
```

Set Email OTP length to 6. Keep provider expiry/rate limits enabled. No localhost links.
The client calls verifyOTP with type email; this never grants an admin role.

## Reset password
Subject: Reset your QYNX password

```html
<h2>Reset your QYNX password</h2>
<p>You requested a new password for QYNX.</p>
<p><a href="https://qynx-medical-qbank.voidrunner-812.workers.dev/auth/reset#token_hash={{ .TokenHash }}">Choose a new password</a></p>
<p>If you did not request this, ignore this email. Never share this link.</p>
```

The public HTTPS page strips the fragment immediately and keeps the recovery
session in memory. Supabase validates the single-use recovery token before a
password can change; no server secret is delivered to the browser. An email
scanner visiting the link cannot consume it merely by making a GET request.
Password updates retain Supabase MFA requirements. Users with enrolled MFA may
need the existing additional verification flow; never disable MFA to bypass it.

Required live acceptance: send a real confirmation email, verify its six-digit
code in QYNX, request recovery, open its link and let the account holder set their
password. Confirm expired/used tokens fail. Automated tests use synthetic tokens
and cannot certify production email delivery or provider templates.
