import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/domain/content_models.dart';

void main() {
  test('blocking integrity result rejects orphan answers', () {
    const summary = ContentIntegritySummary(
      integrityCheck: 'ok',
      missingRequiredTableCount: 0,
      questionCount: 3659,
      answerCount: 19551,
      subjectCount: 13,
      systemCount: 169,
      orphanAnswerCount: 1,
      missingCorrectAnswerCount: 0,
      missingStemCount: 0,
      missingExplanationCount: 0,
      missingAnswerTextCount: 0,
    );
    expect(summary.isBlockingValid, isFalse);
  });
}
