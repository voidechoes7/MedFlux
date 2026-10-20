enum StudyMode { tutor, test }

enum QuestionPool { all, unused, incorrect, marked, answered }

const examSecondsPerQuestion = 90;

Duration examTimeLimit(int questionCount) =>
    Duration(seconds: questionCount * examSecondsPerQuestion);

class TestConfiguration {
  const TestConfiguration({
    this.mode = StudyMode.tutor,
    this.pool = QuestionPool.unused,
    this.subjectId,
    this.systemId,
    this.systemIds = const [],
    this.questionCount = 20,
    this.randomize = true,
    this.packageSlot,
  });

  final StudyMode mode;
  final QuestionPool pool;
  final int? subjectId;
  final int? systemId;
  final List<int> systemIds;
  final int questionCount;
  final bool randomize;
  /// The installed package slot used for this block. Null keeps the active package.
  final int? packageSlot;

  TestConfiguration copyWith({
    StudyMode? mode,
    QuestionPool? pool,
    int? subjectId,
    bool clearSubject = false,
    int? systemId,
    bool clearSystem = false,
    List<int>? systemIds,
    bool clearSystems = false,
    int? questionCount,
    bool? randomize,
    int? packageSlot,
  }) {
    return TestConfiguration(
      mode: mode ?? this.mode,
      pool: pool ?? this.pool,
      subjectId: clearSubject ? null : subjectId ?? this.subjectId,
      systemId: clearSystem ? null : systemId ?? this.systemId,
      systemIds: clearSystems ? const [] : systemIds ?? this.systemIds,
      questionCount: questionCount ?? this.questionCount,
      randomize: randomize ?? this.randomize,
      packageSlot: packageSlot ?? this.packageSlot,
    );
  }

  Map<String, Object?> toJson() => {
        'mode': mode.name,
        'pool': pool.name,
        'subjectId': subjectId,
        'systemId': systemId,
        'systemIds': systemIds,
        'questionCount': questionCount,
        'randomize': randomize,
        'packageSlot': packageSlot,
      };
}

class DashboardStats {
  const DashboardStats({
    required this.totalQuestions,
    required this.answered,
    required this.correct,
    required this.incorrect,
    required this.omitted,
    required this.marked,
    required this.sessions,
  });

  const DashboardStats.empty({this.totalQuestions = 0})
      : answered = 0,
        correct = 0,
        incorrect = 0,
        omitted = 0,
        marked = 0,
        sessions = 0;

  final int totalQuestions;
  final int answered;
  final int correct;
  final int incorrect;
  final int omitted;
  final int marked;
  final int sessions;

  int get unused => (totalQuestions - answered).clamp(0, totalQuestions);
  int get attempts => correct + incorrect + omitted;
  double get percentCorrect =>
      correct + incorrect == 0 ? 0 : correct / (correct + incorrect);
}

class SessionSummary {
  const SessionSummary({
    required this.id,
    required this.mode,
    required this.status,
    required this.startedAt,
    required this.endedAt,
    required this.questionCount,
    required this.correct,
    required this.incorrect,
    required this.omitted,
    required this.currentPosition,
  });

  final String id;
  final StudyMode mode;
  final String status;
  final DateTime startedAt;
  final DateTime? endedAt;
  final int questionCount;
  final int correct;
  final int incorrect;
  final int omitted;
  final int currentPosition;

  int get answered => correct + incorrect + omitted;
  double get percentCorrect =>
      correct + incorrect == 0 ? 0 : correct / (correct + incorrect);
}

class StudySession {
  const StudySession({
    required this.id,
    required this.mode,
    required this.status,
    required this.questionIds,
    required this.currentPosition,
    required this.submittedResults,
    required this.elapsedSeconds,
  });

  final String id;
  final StudyMode mode;
  final String status;
  final List<int> questionIds;
  final int currentPosition;
  final Map<int, String> submittedResults;
  final int elapsedSeconds;

  bool get isComplete => status == 'completed';
  Duration get examLimit => examTimeLimit(questionIds.length);
}

class NoteSummary {
  const NoteSummary({
    required this.questionId,
    required this.body,
    required this.updatedAt,
  });

  final int questionId;
  final String body;
  final DateTime updatedAt;
}

class PerformanceItem {
  const PerformanceItem({
    required this.id,
    required this.label,
    required this.correct,
    required this.incorrect,
    this.omitted = 0,
    this.uniqueQuestions = 0,
    this.blocks = 0,
  });

  final int id;
  final String label;
  final int correct;
  final int incorrect;
  final int omitted;
  final int uniqueQuestions;
  final int blocks;

  int get attempts => correct + incorrect + omitted;
  int get scoredAttempts => correct + incorrect;
  double get accuracy =>
      scoredAttempts == 0 ? 0 : correct / scoredAttempts;

  bool get hasReliableSample => scoredAttempts >= 5;
  String get strengthLabel {
    if (!hasReliableSample) return 'More data needed';
    if (accuracy >= .80) return 'Strong';
    if (accuracy >= .65) return 'Developing';
    return 'Focus area';
  }
}

class AttemptPerformance {
  const AttemptPerformance({
    required this.questionId,
    required this.sessionId,
    required this.result,
  });

  final int questionId;
  final String? sessionId;
  final String result;
}
