import 'package:supabase_flutter/supabase_flutter.dart';

String? validateQynxUsername(String? value) =>
  RegExp(r'^[a-z0-9][a-z0-9_.-]{2,23}$').hasMatch((value ?? '').trim().toLowerCase())
    ? null : 'Enter 3–24 letters, numbers, periods, hyphens or underscores.';

/// A repeated registration may only continue after the password is verified.
Future<void> enterQynxAccount(GoTrueClient auth, {
  required String email, required String password, required bool creating,
}) async {
  if (creating) {
    try {
      final result = await auth.signUp(email: email, password: password);
      if (result.session != null) return;
      // Handles a stale confirmation setting without claiming a successful login.
    } on AuthException catch (error) {
      if (error.code != 'user_already_exists' &&
          error.code != 'email_exists' && error.code != 'user_already_registered') { rethrow; }
    }
  }
  await auth.signInWithPassword(email: email, password: password);
}

String accountEntryError(AuthException error) => switch (error.code) {
  'email_not_confirmed' => 'This older account needs activation by the MedFlux owner. No new confirmation email is required.',
  'invalid_credentials' => 'Unable to continue with these details. If you already registered, use your existing password or recover it with your saved recovery key.',
  'over_request_rate_limit' || 'over_email_send_rate_limit' => 'Too many attempts. Please wait a moment before trying again.',
  'weak_password' => 'Choose a stronger password with at least 12 characters.',
  'signup_disabled' => 'Registration is temporarily closed. Contact the MedFlux owner.',
  _ => 'Unable to continue. Check your details and connection, then try again.',
};

