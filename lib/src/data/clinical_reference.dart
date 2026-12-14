import 'dart:typed_data';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show compute, kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:qynx_qbank/src/data/offline_study_library.dart';

const _size = 1463875;
const _digest = '753e89e0f36d4ec7d075a8e46c0e9a9e2a0bd75312ad892ceee16e54407387ba';
const _folder = 'assets/study/board';

dynamic _decode(Uint8List data) =>
    jsonDecode(utf8.decode(GZipDecoder().decodeBytes(data, verify: true)));

Map<String, dynamic> _index(Uint8List data) {
  if (data.length != _size || sha256.convert(data).toString() != _digest) {
    throw const FormatException('Incompatible library');
  }
  return _decode(data) as Map<String, dynamic>;
}

Future<Uint8List> _asset(String name) async {
  final b = await rootBundle.load('$_folder/$name.bin');
  return b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes);
}

Future<Uint8List> _slice(XFile file, int start, int count) async {
  final bytes = BytesBuilder(copy: false);
  await for (final part in file.openRead(start, start + count)) {
    bytes.add(part);
    if (bytes.length > count) throw const FormatException();
  }
  if (bytes.length != count) throw const FormatException();
  return bytes.takeBytes();
}

class BoardTopic {
  BoardTopic(this.id, this.title, this.source, this.paths, this.mask);
  final String id, title, source;
  final List<String> paths;
  final int mask;
  String get progressKey => 'board-$id';
  late final String _terms = [title, source, ...paths].join(' ').toLowerCase();
  bool matches(List<String> terms, int? exam, String? provider) =>
      (exam == null || (mask & (1 << exam)) != 0) &&
      (provider == null || provider == source) && terms.every(_terms.contains);
}

class ItemContext {
  const ItemContext(this.percentage, this.level, this.links);
  final int? percentage, level;
  final List<String> links;
  factory ItemContext.fromList(List row) {
    final percent = row[0] as int;
    final level = row[1] as int;
    return ItemContext(
      percent >= 0 && percent <= 100 ? percent : null,
      level >= 1 && level <= 5 ? level : null,
      List<String>.from(row[2] as List),
    );
  }
}

class BoardLibrary {
  BoardLibrary._(this._file, Map<String, dynamic> data)
      : date = data['date'] as String,
        providers = List<String>.from(data['sources'] as List),
        _items = data['q'] as Map<String, dynamic> {
    final paths = List<String>.from(data['paths'] as List);
    (data['articles'] as Map).forEach((key, value) {
      final row = value as List;
      final topic = BoardTopic(key as String, row[0] as String,
        providers[row[1] as int],
        [for (final i in row[2] as List) paths[i as int]], row[3] as int);
      topics.add(topic);
      byId[topic.id] = topic;
    });
    topics.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    var offset = _size;
    (data['files'] as Map).forEach((name, description) {
      final fields = description as List;
      final length = fields[0] as int;
      _locations[name as String] = (offset, length, fields[1] as String);
      offset += length;
    });
  }

  static Future<BoardLibrary?>? _bundled;
  static BoardLibrary? _attached;
  static String? _account;

  static Future<BoardLibrary?> _local() async {
    if (kIsWeb) return null;
    try {
      final data = await compute(_index, await _asset('index'));
      return BoardLibrary._(null, data);
    } catch (_) {
      return null;
    }
  }

  static Future<BoardLibrary?> load(String? account) {
    if (_attached != null && _account == account) return Future.value(_attached);
    return _bundled ??= _local();
  }

  static Future<BoardLibrary> attach(XFile file, String account) async {
    if (await file.length() != 258352594) throw const FormatException();
    final data = await compute(_index, await _slice(file, 0, _size));
    final book = BoardLibrary._(file, data);
    _account = account;
    _attached = book;
    return book;
  }

  final XFile? _file;
  final String date;
  final List<String> providers;
  final topics = <BoardTopic>[];
  final byId = <String, BoardTopic>{};
  final _locations = <String, (int, int, String)>{};
  final Map<String, dynamic> _items;

  ItemContext? forItem(Object? id) {
    final row = _items[id.toString()];
    return row is List ? ItemContext.fromList(row) : null;
  }

  Future<Uint8List> _read(String key) async {
    final (offset, length, hash) = _locations[key]!;
    final file = _file;
    final data = file == null ? await _asset(key) : await _slice(file, offset, length);
    if (data.length != length || sha256.convert(data).toString() != hash) {
      throw const FormatException('Library entry did not match its index');
    }
    return data;
  }

  Future<Uint8List> image(String id) => _read('i$id');

  Future<StudyArticle> article(BoardTopic topic) async {
    final rows = _decode(await _read('a${topic.id}')) as List;
    return StudyArticle(
      id: topic.progressKey, title: topic.title, category: topic.source,
      exams: const [], summary: topic.paths.join(' · '),
      sourceCredit: 'Q-Arena · ${topic.source} · $date',
      sections: [for (final row in rows)
        (title: row[0] as String, text: row[1] as String)],
    );
  }
}
