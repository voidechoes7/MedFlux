enum ActivationStatus {
  notConfigured,
  active,
  grace,
  suspended,
  revoked,
  expired,
}

class ActivationSnapshot {
  const ActivationSnapshot({
    required this.status,
    this.licenseId,
    this.licenseLabel,
    this.deviceId,
    this.lastVerifiedAt,
    this.nextVerificationAt,
    this.graceEndsAt,
  });

  const ActivationSnapshot.notConfigured()
      : status = ActivationStatus.notConfigured,
        licenseLabel = null,
        licenseId = null,
        deviceId = null,
        lastVerifiedAt = null,
        nextVerificationAt = null,
        graceEndsAt = null;

  final ActivationStatus status;
  final String? licenseId;
  final String? licenseLabel;
  final String? deviceId;
  final DateTime? lastVerifiedAt;
  final DateTime? nextVerificationAt;
  final DateTime? graceEndsAt;

  bool get isUsable => status == ActivationStatus.active ||
      status == ActivationStatus.grace;

  String get label => switch (status) {
        ActivationStatus.notConfigured => 'Not connected',
        ActivationStatus.active => 'Active',
        ActivationStatus.grace => 'Offline grace',
        ActivationStatus.suspended => 'Suspended',
        ActivationStatus.revoked => 'Revoked',
        ActivationStatus.expired => 'Expired',
      };
}

class ActivationSetupResult {
  const ActivationSetupResult({
    required this.recoveryKey,
    required this.generatedRecoveryKey,
  });

  final String recoveryKey;
  final bool generatedRecoveryKey;
}
