import 'dart:math';

import 'package:qynx_qbank/src/domain/content_models.dart';
import 'package:sqlite3/sqlite3.dart';

/// Read-only adapter for the supplied legacy QBank database.
///
/// Mutable study data must never be written through this class.
class LegacyContentDatabase {
  LegacyContentDatabase._(this._db);

  final Database _db;

  static LegacyContentDatabase openReadOnly(String path) {
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    return LegacyContentDatabase._(db);
  }

  ContentIntegritySummary inspect() {
    int scalar(String sql) =>
        (_db.select(sql).first.values.first as num).toInt();

    const requiredTables = {'Questions', 'Answers', 'Subjects', 'Systems'};
    final tables = _db
        .select("SELECT name FROM sqlite_master WHERE type = 'table'")
        .map((row) => row['name'] as String)
        .toSet();
    final missingTables = requiredTables.difference(tables);
    if (missingTables.isNotEmpty) {
      return ContentIntegritySummary(
        integrityCheck: 'schema incomplete',
        missingRequiredTableCount: missingTables.length,
        questionCount: 0,
        answerCount: 0,
        subjectCount: 0,
        systemCount: 0,
        orphanAnswerCount: 0,
        missingCorrectAnswerCount: 0,
        missingStemCount: 0,
        missingExplanationCount: 0,
        missingAnswerTextCount: 0,
      );
    }

    return ContentIntegritySummary(
      integrityCheck:
          _db.select('PRAGMA integrity_check').first.values.first.toString(),
      missingRequiredTableCount: 0,
      questionCount: scalar('SELECT COUNT(*) FROM Questions'),
      answerCount: scalar('SELECT COUNT(*) FROM Answers'),
      subjectCount: scalar('SELECT COUNT(*) FROM Subjects'),
      systemCount: scalar('SELECT COUNT(*) FROM Systems'),
      orphanAnswerCount: scalar('''
        SELECT COUNT(*)
        FROM Answers a
        LEFT JOIN Questions q ON q.id = a.qId
        WHERE q.id IS NULL
      '''),
      missingCorrectAnswerCount: scalar('''
        SELECT COUNT(*)
        FROM Questions q
        WHERE NOT EXISTS (
          SELECT 1 FROM Answers a
          WHERE a.qId = q.id AND a.answerId = q.corrAns
        )
      '''),
      missingStemCount: scalar('''
        SELECT COUNT(*) FROM Questions
        WHERE question IS NULL OR trim(question) = ''
      '''),
      missingExplanationCount: scalar('''
        SELECT COUNT(*) FROM Questions
        WHERE explanation IS NULL OR trim(explanation) = ''
      '''),
      missingAnswerTextCount: scalar('''
        SELECT COUNT(*) FROM Answers
        WHERE answerText IS NULL OR trim(answerText) = ''
      '''),
    );
  }

  Question getQuestion(int id) {
    final rows = _db.select('''
      SELECT id, question, explanation, corrAns, subId, sysId, title,
             questionType, questionFormatType, mediaName, otherMedias, parentQId
      FROM Questions WHERE id = ?
    ''', [id]);
    if (rows.isEmpty) {
      throw StateError('Question $id does not exist in active content.');
    }
    final row = rows.single;
    final answers = _db.select('''
      SELECT answerId, answerText, correctPercentage
      FROM Answers WHERE qId = ? ORDER BY answerId
    ''', [id]);

    final parent = (row['parentQId'] as num?)?.toInt() ?? 0;
    final media = row['mediaName'] as String? ?? '';
    final others = row['otherMedias'] as String? ?? '';
    return Question(
      id: (row['id'] as num).toInt(),
      stemHtml: row['question'] as String? ?? '',
      explanationHtml: row['explanation'] as String? ?? '',
      correctAnswerId: (row['corrAns'] as num).toInt(),
      subjectId: (row['subId'] as num).toInt(),
      systemId: (row['sysId'] as num).toInt(),
      title: row['title'] as String? ?? 'Question $id',
      questionType: (row['questionType'] as num?)?.toInt() ?? 0,
      questionFormatType: (row['questionFormatType'] as num?)?.toInt() ?? 0,
      mediaName: media.trim().isEmpty ? null : media.trim(),
      otherMediaNames: others
          .split(',')
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList(growable: false),
      parentQuestionId: parent == 0 ? null : parent,
      answers: [
        for (final answer in answers)
          AnswerChoice(
            answerId: (answer['answerId'] as num).toInt(),
            html: answer['answerText'] as String? ?? '',
            correctPercentage: (answer['correctPercentage'] as num?)?.toInt(),
          ),
      ],
    );
  }

  List<int> questionIds({
    int? subjectId,
    int? systemId,
    Iterable<int> systemIds = const [],
  }) {
    final clauses = <String>[];
    final values = <Object?>[];
    if (subjectId != null) {
      clauses.add('subId = ?');
      values.add(subjectId);
    }
    final selectedSystems = systemIds.toSet().toList(growable: false);
    if (selectedSystems.isNotEmpty) {
      clauses.add(
        'sysId IN (${List.filled(selectedSystems.length, '?').join(',')})',
      );
      values.addAll(selectedSystems);
    } else if (systemId != null) {
      clauses.add('sysId = ?');
      values.add(systemId);
    }
    final where = clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}';
    return _db
        .select('SELECT id FROM Questions $where ORDER BY id', values)
        .map((row) => (row['id'] as num).toInt())
        .toList(growable: false);
  }

  List<QuestionTaxonomy> questionTaxonomy() => [
        for (final row in _db.select('SELECT id, subId, sysId FROM Questions'))
          QuestionTaxonomy(
            questionId: (row['id'] as num).toInt(),
            subjectId: (row['subId'] as num).toInt(),
            systemId: (row['sysId'] as num).toInt(),
          ),
      ];

  /// Finds questions in the installed bank without loading every explanation
  /// or changing study history. LIKE metacharacters are treated as text.
  List<QuestionBrief> searchQuestionBriefs(String query, {int limit = 80}) {
    final text = query.trim();
    if (text.length < 2) return const [];
    final escaped = text
        .replaceAll('\\', '\\\\')
        .replaceAll('%', '\\%')
        .replaceAll('_', '\\_');
    final pattern = '%$escaped%';
    final rows = _db.select(r'''
      SELECT id, title, subId, sysId FROM Questions
      WHERE title LIKE ? ESCAPE '\'
         OR question LIKE ? ESCAPE '\'
         OR explanation LIKE ? ESCAPE '\'
      ORDER BY id LIMIT ?
    ''', [pattern, pattern, pattern, limit.clamp(1, 100)]);
    return [
      for (final row in rows)
        QuestionBrief(
          id: (row['id'] as num).toInt(),
          title: row['title'] as String? ??
              'Question ${(row['id'] as num).toInt()}',
          subjectId: (row['subId'] as num).toInt(),
          systemId: (row['sysId'] as num).toInt(),
        ),
    ];
  }

  List<QuestionBrief> questionBriefs(
    Iterable<int> ids, {
    int limit = 200,
  }) {
    final selected = ids.take(limit).toList(growable: false);
    if (selected.isEmpty) return const [];
    final placeholders = List.filled(selected.length, '?').join(',');
    final rows = _db.select('''
      SELECT id, title, subId, sysId
      FROM Questions WHERE id IN ($placeholders)
    ''', selected);
    final byId = {
      for (final row in rows)
        (row['id'] as num).toInt(): QuestionBrief(
          id: (row['id'] as num).toInt(),
          title: row['title'] as String? ??
              'Question ${(row['id'] as num).toInt()}',
          subjectId: (row['subId'] as num).toInt(),
          systemId: (row['sysId'] as num).toInt(),
        ),
    };
    return [
      for (final id in selected)
        if (byId[id] != null) byId[id]!
    ];
  }

  List<TaxonomyItem> subjects() => _taxonomy('Subjects', 'subId');

  List<TaxonomyItem> systems({int? subjectId}) {
    if (subjectId == null) return _taxonomy('Systems', 'sysId');
    final ids = _db
        .select(
          'SELECT DISTINCT sysId FROM Questions WHERE subId = ? ORDER BY sysId',
          [subjectId],
        )
        .map((row) => (row['sysId'] as num).toInt())
        .toSet();
    return _taxonomy('Systems', 'sysId')
        .where((item) => ids.contains(item.id))
        .toList(growable: false);
  }

  List<TaxonomyItem> _taxonomy(String table, String preferredId) {
    final columns = _db
        .select('PRAGMA table_info($table)')
        .map((row) => row['name'] as String)
        .toList(growable: false);
    final idColumn = columns.contains(preferredId)
        ? preferredId
        : columns.firstWhere((column) => column.toLowerCase().endsWith('id'));
    final countColumn = columns.contains('count') ? 'count' : null;
    const preferredLabels = [
      'name',
      'title',
      'subjectName',
      'systemName',
      'subName',
      'sysName',
      'subject',
      'system',
    ];
    String? labelColumn;
    for (final preferred in preferredLabels) {
      for (final column in columns) {
        if (column.toLowerCase() == preferred.toLowerCase()) {
          labelColumn = column;
          break;
        }
      }
      if (labelColumn != null) break;
    }
    final resolvedLabelColumn = labelColumn ??
        columns.firstWhere(
          (column) =>
              column != idColumn &&
              column != countColumn &&
              !column.toLowerCase().endsWith('id'),
        );
    final rows =
        _db.select('SELECT * FROM $table ORDER BY $resolvedLabelColumn');
    return [
      for (final row in rows)
        TaxonomyItem(
          id: (row[idColumn] as num).toInt(),
          label: row[resolvedLabelColumn]?.toString() ?? 'Unknown',
          count: countColumn == null
              ? _taxonomyQuestionCount(table, (row[idColumn] as num).toInt())
              : (row[countColumn] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  int _taxonomyQuestionCount(String table, int id) {
    final column = table == 'Subjects' ? 'subId' : 'sysId';
    return (_db.select(
            'SELECT COUNT(*) AS total FROM Questions WHERE $column = ?',
            [id]).single['total'] as num)
        .toInt();
  }

  List<int> randomizedQuestionIds({
    int? subjectId,
    int? systemId,
    int? seed,
  }) {
    final ids = questionIds(subjectId: subjectId, systemId: systemId);
    ids.shuffle(Random(seed));
    return ids;
  }

  void close() => _db.dispose();
}
