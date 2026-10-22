import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/app_lock.dart';

void main() {
  const service = AppLockService();

  test('passcode and recovery verifiers accept only the correct values',
      () async {
    final setup = await service.create('528491');
    expect(await service.verifyPasscode('528491', setup.record), isTrue);
    expect(await service.verifyPasscode('528492', setup.record), isFalse);
    expect(
      await service.verifyRecoveryCode(setup.recoveryCode, setup.record),
      isTrue,
    );
    expect(
      await service.verifyRecoveryCode('AAAA-BBBB-CCCC-DDDD', setup.record),
      isFalse,
    );
  });

  test('short passcodes are rejected', () async {
    expect(service.create('12345'), throwsFormatException);
  });
}
