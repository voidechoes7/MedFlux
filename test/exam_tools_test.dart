import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/domain/lab_reference.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';

void main() {
  test('timed exam blocks allocate ninety seconds per question', () {
    expect(examTimeLimit(10), const Duration(minutes: 15));
    expect(examTimeLimit(20), const Duration(minutes: 30));
    expect(examTimeLimit(40), const Duration(minutes: 60));
  });

  test('lab reference search covers names, abbreviations and ranges', () {
    expect(labReferenceCategories, hasLength(5));
    expect(labReferenceValues.length, greaterThan(70));

    final tsh = searchLabReferenceValues(query: 'TSH');
    expect(tsh, hasLength(1));
    expect(tsh.single.conventional, '0.4–4.0 μU/mL');

    final sodium = searchLabReferenceValues(
      query: '136–146',
      category: 'Chemistry',
    );
    expect(sodium.any((value) => value.test == 'Sodium (Na+)'), isTrue);
    expect(
      searchLabReferenceValues(query: 'platelet').single.si,
      '150–400 × 10⁹/L',
    );
  });
}
