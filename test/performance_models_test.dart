import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';

void main() {
  test('performance requires a meaningful scored sample', () {
    const small = PerformanceItem(
      id: 1,
      label: 'Small sample',
      correct: 3,
      incorrect: 1,
      omitted: 2,
      uniqueQuestions: 6,
      blocks: 2,
    );
    expect(small.attempts, 6);
    expect(small.scoredAttempts, 4);
    expect(small.accuracy, .75);
    expect(small.hasReliableSample, isFalse);
    expect(small.strengthLabel, 'More data needed');
  });

  test('performance bands identify strong, developing and focus areas', () {
    const strong = PerformanceItem(
      id: 1,
      label: 'Strong',
      correct: 8,
      incorrect: 2,
    );
    const developing = PerformanceItem(
      id: 2,
      label: 'Developing',
      correct: 7,
      incorrect: 3,
    );
    const focus = PerformanceItem(
      id: 3,
      label: 'Focus',
      correct: 3,
      incorrect: 7,
    );
    expect(strong.strengthLabel, 'Strong');
    expect(developing.strengthLabel, 'Developing');
    expect(focus.strengthLabel, 'Focus area');
  });
}
