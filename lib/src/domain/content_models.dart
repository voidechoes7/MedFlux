class Question {
  const Question({
    required this.id,
    required this.stemHtml,
    required this.explanationHtml,
    required this.correctAnswerId,
    required this.subjectId,
    required this.systemId,
    required this.title,
    required this.questionType,
    required this.questionFormatType,
    required this.mediaName,
    required this.otherMediaNames,
    required this.parentQuestionId,
    required this.answers,
  });

  final int id;
  final String stemHtml;
  final String explanationHtml;
  final int correctAnswerId;
  final int subjectId;
  final int systemId;
  final String title;
  final int questionType;
  final int questionFormatType;
  final String? mediaName;
  final List<String> otherMediaNames;
  final int? parentQuestionId;
  final List<AnswerChoice> answers;
}

class TaxonomyItem {
  const TaxonomyItem(
      {required this.id, required this.label, required this.count});

  final int id;
  final String label;
  final int count;
}

class QuestionBrief {
  const QuestionBrief({
    required this.id,
    required this.title,
    required this.subjectId,
    required this.systemId,
  });

  final int id;
  final String title;
  final int subjectId;
  final int systemId;
}

class QuestionTaxonomy {
  const QuestionTaxonomy({
    required this.questionId,
    required this.subjectId,
    required this.systemId,
  });

  final int questionId;
  final int subjectId;
  final int systemId;
}

class AnswerChoice {
  const AnswerChoice({
    required this.answerId,
    required this.html,
    required this.correctPercentage,
  });

  final int answerId;
  final String html;
  final int? correctPercentage;
}

class ContentIntegritySummary {
  const ContentIntegritySummary({
    required this.integrityCheck,
    required this.missingRequiredTableCount,
    required this.questionCount,
    required this.answerCount,
    required this.subjectCount,
    required this.systemCount,
    required this.orphanAnswerCount,
    required this.missingCorrectAnswerCount,
    required this.missingStemCount,
    required this.missingExplanationCount,
    required this.missingAnswerTextCount,
  });

  final String integrityCheck;
  final int missingRequiredTableCount;
  final int questionCount;
  final int answerCount;
  final int subjectCount;
  final int systemCount;
  final int orphanAnswerCount;
  final int missingCorrectAnswerCount;
  final int missingStemCount;
  final int missingExplanationCount;
  final int missingAnswerTextCount;

  bool get isBlockingValid =>
      integrityCheck.toLowerCase() == 'ok' &&
      missingRequiredTableCount == 0 &&
      questionCount > 0 &&
      answerCount > 0 &&
      orphanAnswerCount == 0 &&
      missingCorrectAnswerCount == 0 &&
      missingStemCount == 0 &&
      missingExplanationCount == 0 &&
      missingAnswerTextCount == 0;
}
