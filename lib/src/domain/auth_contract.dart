/// Authentication is intentionally disabled in the offline release.
///
/// A future Supabase or self-hosted implementation can satisfy this interface
/// without changing the local study repositories or requiring a login to open
/// the app.
abstract interface class AuthGateway {
  Future<AuthSession?> restoreOptionalSession();

  Future<AuthSession> signIn({
    required String username,
    required String password,
  });

  Future<void> signOut();
}

class AuthSession {
  const AuthSession({
    required this.userId,
    required this.username,
    required this.expiresAt,
  });

  final String userId;
  final String username;
  final DateTime? expiresAt;
}

/// Used by every local-only build. It performs no I/O and contacts no service.
class DisabledAuthGateway implements AuthGateway {
  const DisabledAuthGateway();

  @override
  Future<AuthSession?> restoreOptionalSession() async => null;

  @override
  Future<AuthSession> signIn({
    required String username,
    required String password,
  }) {
    throw UnsupportedError(
      'Online accounts are not enabled in this offline build.',
    );
  }

  @override
  Future<void> signOut() async {}
}
