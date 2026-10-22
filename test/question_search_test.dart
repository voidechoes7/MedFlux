import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/legacy_content_database.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('offline search matches text and treats SQL wildcards literally', () {
    final directory = Directory.systemTemp.createTempSync('neo-search-');
    final path = '${directory.path}${Platform.pathSeparator}content.db';
    final writable = sqlite3.open(path);
    try {
      writable.execute('''
        CREATE TABLE Questions (
          id INTEGER, title TEXT, subId INTEGER, sysId INTEGER,
          question TEXT, explanation TEXT
        )
      ''');
      writable.execute("INSERT INTO Questions VALUES (1, 'Heart', 2, 3, 'Mitral stenosis', '')");
      writable.execute("INSERT INTO Questions VALUES (2, 'Lungs', 2, 3, '', 'Ground glass opacity')");
      writable.execute("INSERT INTO Questions VALUES (3, '50% oxygen', 2, 3, '', '')");
      writable.execute("INSERT INTO Questions VALUES (4, '50 percent', 2, 3, '', '')");
    } finally {
      writable.dispose();
    }

    final content = LegacyContentDatabase.openReadOnly(path);
    try {
      expect(content.searchQuestionBriefs('MITRAL').map((e) => e.id), [1]);
      expect(content.searchQuestionBriefs('glass').map((e) => e.id), [2]);
      expect(content.searchQuestionBriefs('50%').map((e) => e.id), [3]);
      expect(content.searchQuestionBriefs('50').map((e) => e.id), [3, 4]);
      expect(content.searchQuestionBriefs('50', limit: 1).length, 1);
      expect(content.searchQuestionBriefs('a'), isEmpty);
    } finally {
      content.close();
      directory.deleteSync(recursive: true);
    }
  });
}
