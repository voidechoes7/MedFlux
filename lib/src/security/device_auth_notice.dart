import 'package:local_auth/local_auth.dart';

/// Do not confuse a cancelled prompt with missing hardware or enrollment.
/// These messages contain no account data, OS exception text or credentials.
String deviceAuthNotice(LocalAuthExceptionCode code) => switch (code) {
  LocalAuthExceptionCode.userCanceled => 'Authentication cancelled. Try again when you are ready.',
  LocalAuthExceptionCode.systemCanceled => 'The system interrupted authentication. Return to QYNX and retry.',
  LocalAuthExceptionCode.timeout => 'Authentication timed out. Please retry.',
  LocalAuthExceptionCode.authInProgress => 'Another authentication is still open. Finish or cancel it, then retry.',
  LocalAuthExceptionCode.noBiometricsEnrolled => 'No biometrics are enrolled for apps. Add a fingerprint in device Settings, or use your device screen lock.',
  LocalAuthExceptionCode.noCredentialsSet => 'No device screen lock is configured. Set up a PIN, password or fingerprint in device Settings.',
  LocalAuthExceptionCode.noBiometricHardware => 'This device does not provide supported biometrics. Use its screen lock or your QYNX password.',
  LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable => 'The biometric sensor is temporarily unavailable. Unlock the phone normally, then retry or use its screen lock.',
  LocalAuthExceptionCode.temporaryLockout => 'Biometrics are temporarily locked after unsuccessful attempts. Wait or use your device screen lock.',
  LocalAuthExceptionCode.biometricLockout => 'Unlock your device with its PIN or password to reactivate biometrics. You can also use your QYNX password.',
  LocalAuthExceptionCode.uiUnavailable => 'The device could not open authentication. Keep QYNX in the foreground and retry.',
  LocalAuthExceptionCode.userRequestedFallback => 'Use your device screen lock or your QYNX password to continue.',
  _ => 'The device could not complete authentication. Unlock it normally, then retry or use your QYNX password.',
};
