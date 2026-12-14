import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:qynx_qbank/src/data/offline_study_library.dart';

enum ReferenceCollection {
  topics('Health topics'),
  conditions('Genetic conditions'),
  genes('Genes and chromosomes');

  const ReferenceCollection(this.label);
  final String label;
}

final _accentGroups = {
  RegExp('[áàäâ]'): 'a',
  RegExp('[éèëê]'): 'e',
  RegExp('[íìïî]'): 'i',
  RegExp('[óòöô]'): 'o',
  RegExp('[úùüû]'): 'u',
  RegExp('ñ'): 'n',
};

String _fold(String text) => _accentGroups.entries.fold(
  text.toLowerCase(),
  (value, pair) => value.replaceAll(pair.key, pair.value),
);

String _initialFor(String title) {
  final first = _fold(title).codeUnitAt(0);
  return first >= 97 && first <= 122 ? String.fromCharCode(first - 32) : '#';
}

Map<String, dynamic> _inflateReference(Uint8List bytes) =>
    jsonDecode(utf8.decode(GZipDecoder().decodeBytes(bytes, verify: true)))
        as Map<String, dynamic>;

class ReferenceEntry {
  ReferenceEntry.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      title = json['t'] as String,
      language = json['l'] as String,
      source = json['u'] as String,
      collection = ReferenceCollection.values.byName(json['c'] as String),
      systems = List<String>.from(json['s'] as List),
      translation = json['x'] as String?,
      part = json['p'] as int,
      aliases = List<String>.from(json['a'] as List),
      _search = _fold([json['t'], ...json['a'] as List].join(' '));

  final String id, title, language, source, _search;
  final List<String> aliases;
  final ReferenceCollection collection;
  final List<String> systems;
  final String? translation;
  final int part;

  late final String initial = _initialFor(title);
}

class ClinicalReference {
  ClinicalReference({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  static const _path = 'assets/study/reference';
  static const attribution =
      'Source: MedlinePlus, National Library of Medicine.';
  final AssetBundle _bundle;
  int? _cachedPart;
  Map<String, dynamic>? _cachedSections;

  Future<Map<String, dynamic>> _load(String name) async {
    final data = await _bundle.load('$_path/$name.bin');
    return compute(
      _inflateReference,
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }

  Future<ReferenceIndex> loadIndex() async {
    final json = await _load('index');
    return ReferenceIndex(
      date: json['date'] as String,
      entries: [
        for (final row in json['entries'] as List)
          ReferenceEntry.fromJson(row as Map<String, dynamic>),
      ],
    );
  }

  Future<StudyArticle> article(ReferenceEntry entry) async {
    final rows = _cachedPart == entry.part && _cachedSections != null
        ? _cachedSections!
        : await _load('part-${entry.part.toString().padLeft(2, '0')}');
    _cachedPart = entry.part;
    _cachedSections = rows;
    return StudyArticle(
      id: entry.id,
      title: entry.title,
      category: entry.systems.join(' · '),
      exams: const [],
      summary: entry.collection.label,
      source: entry.source,
      sourceCredit: attribution,
      sections: [
        for (final row in rows[entry.id] as List)
          (title: row[0] as String, text: row[1] as String),
      ],
    );
  }
}

class ReferenceIndex {
  ReferenceIndex({required this.date, required this.entries})
    : byId = {for (final entry in entries) entry.id: entry};

  final String date;
  final List<ReferenceEntry> entries;
  final Map<String, ReferenceEntry> byId;
  late final systems = entries.expand((entry) => entry.systems).toSet().toList()
    ..sort();
  late final initials = entries.map((entry) => entry.initial).toSet().toList()
    ..sort();

  List<ReferenceEntry> search({
    String query = '',
    String? language,
    String? system,
    ReferenceCollection? collection,
    String? initial,
  }) {
    final terms = _fold(query.trim()).split(RegExp(r'\s+'));
    return entries
        .where(
          (entry) =>
              (language == null || entry.language == language) &&
              (system == null || entry.systems.contains(system)) &&
              (collection == null || entry.collection == collection) &&
              (initial == null || entry.initial == initial) &&
              terms.every(entry._search.contains),
        )
        .toList(growable: false);
  }
}
