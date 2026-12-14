import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

typedef StudySection = ({String title, String text});

class StudyArticle {
  const StudyArticle({
    required this.id,
    required this.title,
    required this.category,
    required this.exams,
    required this.summary,
    required this.sections,
    this.source,
    this.sourceCredit,
    this.personal = false,
  });

  factory StudyArticle.fromJson(
    Map<String, dynamic> row, {
    bool personal = false,
  }) {
    return StudyArticle(
      id: row['id'] as String,
      title: row['title'] as String,
      category: row['category'] as String,
      exams: List<String>.from(row['exams'] as List),
      summary: row['summary'] as String,
      sections: [
        for (final item in row['sections'] as List)
          (title: item['title'] as String, text: item['text'] as String),
      ],
      source: row['source'] as String?,
      personal: personal,
    );
  }

  final String id, title, category, summary;
  final List<String> exams;
  final List<StudySection> sections;
  final String? source;
  final String? sourceCredit;
  final bool personal;

  bool matches(String query) {
    final haystack = [
      title,
      summary,
      category,
      for (final s in sections) ...[s.title, s.text],
    ].join(' ').toLowerCase();
    return query
        .toLowerCase()
        .trim()
        .split(RegExp(r'\s+'))
        .every(haystack.contains);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'category': category,
    'exams': exams,
    'summary': summary,
    'sections': [
      for (final s in sections) {'title': s.title, 'text': s.text},
    ],
  };

  static Future<List<StudyArticle>> bundled() async => [
    for (final row in jsonDecode(
      await rootBundle.loadString('assets/study/guide.json'),
    ) as List)
      StudyArticle.fromJson(Map<String, dynamic>.from(row as Map)),
  ];

  static StudyArticle fromText(String name, String text, String? exam) {
    final title = name
        .replaceFirst(RegExp(r'\.(txt|md)$', caseSensitive: false), '')
        .trim();
    final normalized = text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();
    if (title.isEmpty || normalized.isEmpty || normalized.contains('\u0000')) {
      throw const FormatException('Select a nonempty UTF-8 text file.');
    }
    // Headings give imported notes the same accessible section controls as guides.
    final sections = <StudySection>[];
    var heading = 'Notes';
    var lines = <String>[];
    for (final line in normalized.split('\n')) {
      final match = RegExp(r'^#{1,6}\s+(.+)$').firstMatch(line);
      if (match == null || sections.length >= 79) {
        lines.add(line);
      } else {
        if (lines.any((line) => line.trim().isNotEmpty)) {
          sections.add((title: heading, text: lines.join('\n').trim()));
        }
        heading = match[1]!;
        lines = [];
      }
    }
    if (lines.any((line) => line.trim().isNotEmpty)) {
      sections.add((title: heading, text: lines.join('\n').trim()));
    }
    if (sections.every((section) => section.text.isEmpty)) {
      throw const FormatException('The file has no readable text.');
    }
    final rng = Random.secure();
    final id = List.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return StudyArticle(
      id: 'personal-$id',
      title: title,
      category: 'My notes',
      exams: exam == null ? const [] : [exam],
      summary: 'Imported from this device',
      sections: sections,
      personal: true,
    );
  }
}

class LibraryProgress {
  LibraryProgress({
    this.section = 0,
    this.saved = false,
    this.lastOpened = 0,
    Map<int, String>? marks,
  }) : marks = marks ?? {};

  factory LibraryProgress.fromJson(Map<String, dynamic> row) => LibraryProgress(
    section: row['section'] as int? ?? 0,
    saved: row['saved'] == true,
    lastOpened: row['lastOpened'] as int? ?? 0,
    marks: {
      for (final entry in (row['marks'] as Map? ?? {}).entries)
        if (int.tryParse('${entry.key}') != null && entry.value is String)
          int.parse('${entry.key}'): entry.value as String,
    },
  );

  int section, lastOpened;
  bool saved;
  final Map<int, String> marks;

  Map<String, dynamic> toJson() => {
    'section': section,
    'saved': saved,
    'lastOpened': lastOpened,
    'marks': marks.map((key, value) => MapEntry('$key', value)),
  };
}

/// Stores only local reading activity and user-selected text. No question API
/// or bank-cache paths exist in this library.
class OfflineLibraryStore {
  OfflineLibraryStore(String? accountId, {FlutterSecureStorage? storage})
    : _root = 'medflux.library.v1.${accountId ?? 'guest'}',
      canImport = accountId != null,
      _storage = storage ?? const FlutterSecureStorage();

  static const maxImportBytes = 24 * 1024;
  static const maxImports = 15;
  final FlutterSecureStorage _storage;
  final bool canImport;
  final String _root;

  Future<List<StudyArticle>> personalArticles() async {
    if (!canImport) return const [];
    final saved = await _storage.read(key: '$_root.notes');
    if (saved == null) return const [];
    return [
      for (final row in jsonDecode(saved) as List)
        StudyArticle.fromJson(
          Map<String, dynamic>.from(row as Map),
          personal: true,
        ),
    ];
  }

  Future<void> saveArticles(List<StudyArticle> articles) async {
    if (!canImport ||
        articles.length > maxImports ||
        articles.any((a) => !a.personal)) {
      throw StateError('Invalid personal library');
    }
    await _storage.write(
      key: '$_root.notes',
      value: jsonEncode(articles.map((a) => a.toJson()).toList()),
    );
  }

  Future<Map<String, LibraryProgress>> progress() async {
    final saved = await _storage.read(key: '$_root.progress');
    if (saved == null) return {};
    final decoded = jsonDecode(saved) as Map<String, dynamic>;
    return decoded.map(
      (id, raw) => MapEntry(
        id,
        LibraryProgress.fromJson(Map<String, dynamic>.from(raw as Map)),
      ),
    );
  }

  Future<void> saveProgress(Map<String, LibraryProgress> progress) =>
      _storage.write(
        key: '$_root.progress',
        value: jsonEncode(
          progress.map((id, item) => MapEntry(id, item.toJson())),
        ),
      );
}
