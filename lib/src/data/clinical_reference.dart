import 'dart:typed_data';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show compute, kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:qynx_qbank/src/data/offline_study_library.dart';

import 'package:qynx_qbank/src/data/book_cache_stub.dart'
    if (dart.library.js_interop) 'package:qynx_qbank/src/data/book_cache_web.dart'
    as cache;

Map<String, List<int>> reverseItems(Map<String, dynamic> items) {
  final index = <String, List<int>>{};
  items.forEach((key, row) {
    final id = int.parse(key);
    for (final link in (row[2] as List).cast<String>().toSet()) {
      (index[link] ??= []).add(id);
    }
  });
  return index;
}

const _size = 1463875;
const _digest =
    '753e89e0f36d4ec7d075a8e46c0e9a9e2a0bd75312ad892ceee16e54407387ba';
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
      (provider == null || provider == source) &&
      terms.every(_terms.contains);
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
      final topic = BoardTopic(
        key as String,
        row[0] as String,
        providers[row[1] as int],
        [for (final i in row[2] as List) paths[i as int]],
        row[3] as int,
      );
      topics.add(topic);
      byId[topic.id] = topic;
    });
    topics.sort(
      (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    );
    var offset = _size;
    (data['files'] as Map).forEach((name, description) {
      final fields = description as List;
      final length = fields[0] as int;
      _locations[name as String] = (offset, length, fields[1] as String);
      offset += length;
    });
  }

  QynxApi? _remote;
  bool get online => _remote!=null;
  Map<String,dynamic> _counts=const {};
  int countFor(String id)=>online?(_counts[id] as int? ?? 0):forTopic(id).length;
  Future<List<int>> linkedIds(String id) async {
    if(!online || countFor(id)==0) return forTopic(id);
    return _byTopic[id] ??= List<int>.from(_decode(await _remote!.readingEntry('t$id')) as List);
  }

  static Future<BoardLibrary?> open(String? account,QynxApi? api,[Object? item]) async {
    final local=await load(account);
    if(local!=null || account==null || api==null) return local;
    final data=_decode(await api.readingEntry('catalog')) as Map<String,dynamic>;
    data['q']=<String,dynamic>{};
    data['files']=<String,dynamic>{};
    if(item!=null && int.tryParse('$item')!=null){
      try{data['q']['$item']=_decode(await api.readingEntry('q$item'));}catch(_){}
    }
    return BoardLibrary._(null,data).._remote=api.._counts=data['counts'] as Map<String,dynamic>;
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
    if (_attached != null && _account == account) {
      return Future.value(_attached);
    }
    if (kIsWeb && account != null) {
      if (_account != account) {
        _attached = null;
        _account = account;
        _bundled = null;
      }
      return _bundled ??= _restore(account);
    }
    return kIsWeb ? Future.value(null) : (_bundled ??= _local());
  }

  static Future<BoardLibrary?> _restore(String account) async {
    try {
      final book = BoardLibrary._(
        null,
        _index(await cache.read(account, 0, _size)),
      );
      book._stored = account;
      return book;
    } catch (_) {
      return null;
    }
  }

  String? _stored;
  bool get kept => _stored != null;
  Future<void> keep(String account) async {
    if (_account != account || _attached != this) {
      throw StateError('Reopen the file');
    }
    await cache.save(account, _file!.path);
    _stored = account;
  }

  static Future<void> forget(String account) async {
    await cache.forget(account);
    if (_account == account) {
      _attached = null;
      _bundled = null;
      _account = null;
    }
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

  // A remote item describes one question only. Fetch the entire topic separately.
  late final _byTopic = online ? <String, List<int>>{} : reverseItems(_items);
  List<int> forTopic(String id) => _byTopic[id] ?? const <int>[];

  ItemContext? forItem(Object? id) {
    final row = _items[id.toString()];
    return row is List ? ItemContext.fromList(row) : null;
  }

  Future<Uint8List> _read(String key) async {
    if(online) return _remote!.readingEntry(key);
    final (offset, length, hash) = _locations[key]!;
    final file = _file;
    final data = _stored != null
        ? await cache.read(_stored!, offset, length)
        : file == null
        ? await _asset(key)
        : await _slice(file, offset, length);
    if (data.length != length || sha256.convert(data).toString() != hash) {
      throw const FormatException('Library entry did not match its index');
    }
    return data;
  }

  Future<Uint8List> image(String id) => _read('i$id');

  Future<StudyArticle> article(BoardTopic topic) async {
    final rows = _decode(await _read('a${topic.id}')) as List;
    await linkedIds(topic.id);
    return StudyArticle(
      id: topic.progressKey,
      title: topic.title,
      category: topic.source,
      exams: const [],
      summary: topic.paths.join(' · '),
      sourceCredit: 'Q-Arena · ${topic.source} · $date',
      sections: [
        for (final row in rows)
          (title: row[0] as String, text: row[1] as String),
      ],
    );
  }
}

/// Suggestions are alternate topics, never inferred question memberships.
String? sharedTopicGroup(BoardTopic current, BoardTopic other) {
  if (current.title.toLowerCase().trim() == other.title.toLowerCase().trim()) {
    return 'Same title';
  }
  for (final path in current.paths) {
    if (path.contains(' > ') && other.paths.contains(path)) {
      return path;
    }
  }
  return null;
}
