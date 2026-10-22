import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:qynx_qbank/src/data/app_paths.dart';
import 'package:qynx_qbank/src/data/content_source.dart';
import 'package:qynx_qbank/src/domain/video_catalog.dart';
import 'package:path/path.dart' as p;

class LibraryVideo {
  const LibraryVideo({
    required this.id,
    required this.source,
    required this.section,
    required this.title,
    required this.originalPath,
    required this.filename,
    required this.size,
    this.topicOverride,
  });

  final String id;
  final VideoSource source;
  final String section;
  final String title;
  final String originalPath;
  final String filename;
  final int size;
  final String? topicOverride;
  static String idFor(VideoSource source, String relativePath) => sha256
      .convert(utf8.encode('${source.name}/${p.posix.normalize(relativePath.replaceAll('\\', '/')).toLowerCase()}'))
      .toString();
  String get topic => topicOverride ??
      VideoCatalog.classifyTopic(source, section, originalPath);

  Map<String, Object> toJson() => {
        'id': id, 'source': source.name, 'section': section,
        'title': title, 'originalPath': originalPath,
        'filename': filename, 'size': size,
        if (topicOverride != null) 'topic': topicOverride!,
      };

  static LibraryVideo fromJson(Map<String, dynamic> json) => LibraryVideo(
        id: json['id'] as String,
        source: VideoSource.values.byName(json['source'] as String),
        section: json['section'] as String,
        title: json['title'] as String,
        originalPath: json['originalPath'] as String,
        filename: json['filename'] as String,
        size: (json['size'] as num).toInt(),
        topicOverride: json['topic'] as String?,
      );

  LibraryVideo inSection(String value) => LibraryVideo(
        id: id, source: source, section: value, title: title,
        originalPath: originalPath, filename: filename, size: size,
      );

  LibraryVideo inTopic(String value) => LibraryVideo(
        id: id, source: source, section: section, title: title,
        originalPath: originalPath, filename: filename, size: size,
        topicOverride: value,
      );
}

class VideoImportResult {
  const VideoImportResult(this.added, this.skipped);
  final int added;
  final int skipped;
}

/// The index stores relative filenames only, so iOS container relocation
/// after an update does not invalidate local video paths.
class VideoLibrary {
  VideoLibrary(this.paths);
  final AppPaths paths;
  Future<void> _playbackQueue = Future<void>.value();

  Future<void> _serializePlayback(Future<void> Function() operation) {
    final result = _playbackQueue.then((_) => operation());
    _playbackQueue = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  File get _index => File(p.join(paths.userDirectory.path, 'videos.json'));
  File get _playbackIndex => File(p.join(paths.userDirectory.path, 'video_playback.json'));
  File get _remoteCategories => File(p.join(paths.userDirectory.path, 'remote_video_categories.json'));
  Directory get _media => Directory(p.join(paths.contentDirectory.path, 'videos'));

  Future<List<LibraryVideo>> load() async {
    if (!await _index.exists()) return [];
    final decoded = jsonDecode(await _index.readAsString()) as List<dynamic>;
    final videos = decoded
        .map((row) => LibraryVideo.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
    // A restored index cannot make missing video bytes appear installed.
    final present = <LibraryVideo>[];
    for (final video in videos) {
      if (await fileFor(video).exists()) present.add(video);
    }
    return present;
  }

  File fileFor(LibraryVideo video) =>
      File(p.join(_media.path, video.source.name, video.filename));

  Future<Map<String, dynamic>> playback() async {
    await _playbackQueue;
    return _readPlayback();
  }

  Future<Map<String, dynamic>> _readPlayback() async {
    if (!await _playbackIndex.exists()) return {};
    try {
      return Map<String, dynamic>.from(
          jsonDecode(await _playbackIndex.readAsString()) as Map);
    } catch (_) {
      return {};
    }
  }

  /// Reconcile encrypted cloud progress with the existing local playback file.
  /// A remote record never replaces a newer local seek position.
  Future<void> mergePlayback(Map<String, dynamic> incoming) =>
      _serializePlayback(() async {
    final records = await _readPlayback();
    var changed = false;
    for (final entry in incoming.entries) {
      if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(entry.key) || entry.value is! Map) {
        continue;
      }
      final row = entry.value as Map;
      final time = DateTime.tryParse('${row['updatedAt']}')?.toUtc();
      final position = row['position'];
      final duration = row['duration'];
      if (time == null || position is! num || duration is! num ||
          duration <= 0 || position < 0 || position > duration) {
        continue;
      }
      final old = records[entry.key];
      final oldTime = old is Map
          ? DateTime.tryParse('${old['updatedAt']}')?.toUtc() : null;
      if (oldTime != null && !time.isAfter(oldTime)) continue;
      records[entry.key] = {
        'position': position.toInt(), 'duration': duration.toInt(),
        'updatedAt': time.toIso8601String(),
      };
      changed = true;
    }
    if (changed) await _writePlayback(records);
  });

  Future<void> savePlayback(LibraryVideo video, Duration position,
      Duration duration) => _serializePlayback(() async {
    final records = await _readPlayback();
    records[video.id] = {
      'position': position.inSeconds,
      'duration': duration.inSeconds,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    };
    await _writePlayback(records);
  });

  Future<void> _writePlayback(Map<String, dynamic> records) async {
    await _playbackIndex.parent.create(recursive: true);
    final next = File('${_playbackIndex.path}.tmp');
    await next.writeAsString(jsonEncode(records), flush: true);
    if (await _playbackIndex.exists()) await _playbackIndex.delete();
    await next.rename(_playbackIndex.path);
  }

  Future<void> _save(List<LibraryVideo> videos) async {
    await _index.parent.create(recursive: true);
    final next = File('${_index.path}.tmp');
    await next.writeAsString(jsonEncode(videos.map((e) => e.toJson()).toList()),
        flush: true);
    if (await _index.exists()) await _index.delete();
    await next.rename(_index.path);
  }

  Future<Map<String, Map<String, String>>> remoteCategories() async {
    if (!await _remoteCategories.exists()) return {};
    try {
      final raw = jsonDecode(await _remoteCategories.readAsString()) as Map;
      return raw.map((key, value) => MapEntry('$key',
          Map<String, String>.from(value as Map)));
    } catch (_) {
      return {};
    }
  }

  Future<void> saveRemoteCategory(LibraryVideo video,
      {required String section, String? topic}) async {
    if (!VideoCatalog.sections(video.source).contains(section) ||
        (topic != null && !VideoCatalog.topics(video.source, section).contains(topic))) {
      throw const FormatException('Unknown video category.');
    }
    final categories = await remoteCategories();
    categories[video.id] = {
      'section': section,
      if (topic != null) 'topic': topic,
    };
    await _remoteCategories.parent.create(recursive: true);
    final staging = File('${_remoteCategories.path}.tmp');
    await staging.writeAsString(jsonEncode(categories), flush: true);
    if (await _remoteCategories.exists()) await _remoteCategories.delete();
    await staging.rename(_remoteCategories.path);
  }

  Future<VideoImportResult> import(
    VideoSource source,
    ContentSource folder, {
    String? collection,
    void Function(int current, int total, String label)? onProgress,
  }) async {
    if (collection != null && (source != VideoSource.personal ||
        collection.trim() != collection || collection.isEmpty ||
        collection == '.' || collection == '..' ||
        collection.contains('/') || collection.contains('\\') ||
        collection.contains(':') || collection.contains('\u0000'))) {
      throw const FormatException('Enter a single folder name for the collection.');
    }
    final candidates = (await folder.listFiles())
        .where((f) => const ['.mp4', '.m4v', '.mov', '.webm']
            .contains(p.extension(f.name).toLowerCase()))
        .toList();
    final videos = await load();
    var added = 0;
    var skipped = 0;
    try {
      for (var index = 0; index < candidates.length; index++) {
        final candidate = candidates[index];
        final relative = safeContentPath(collection == null
            ? candidate.relativePath : '$collection/${candidate.relativePath}');
        onProgress?.call(index + 1, candidates.length, candidate.name);
        final id = LibraryVideo.idFor(source, relative);
        final filename = '$id${p.extension(candidate.name).toLowerCase()}';
        final destination = File(p.join(_media.path, source.name, filename));
        final existing = videos.where((v) => v.id == id).firstOrNull;
        if (existing != null &&
            await destination.exists() &&
            (candidate.size < 0 || await destination.length() == candidate.size)) {
          skipped++;
          continue;
        }
        await destination.parent.create(recursive: true);
        final staging = File('${destination.path}.partial');
        try {
          if (await staging.exists()) await staging.delete();
          await folder.copyTo(candidate, staging);
          if (candidate.size >= 0 &&
              await staging.length() != candidate.size) {
            throw StateError('Incomplete copy: ${candidate.name}');
          }
          if (await destination.exists()) await destination.delete();
          await staging.rename(destination.path);
          videos.removeWhere((v) => v.id == id);
          videos.add(LibraryVideo(
            id: id, source: source,
            section: existing?.section ?? VideoCatalog.classify(source, relative),
            title: VideoCatalog.title(candidate.name),
            originalPath: relative.replaceAll('\\', '/'),
            filename: filename, size: await destination.length(),
            topicOverride: existing?.topicOverride,
          ));
          await _save(videos);
          added++;
        } finally {
          if (await staging.exists()) await staging.delete();
        }
      }
    } finally {
      await folder.close();
    }
    return VideoImportResult(added, skipped);
  }

  /// The only path that persists remote video bytes. Streaming never calls it.
  Future<void> downloadRemote(LibraryVideo video, Uri url,
      {void Function(int received, int total)? onProgress}) async {
    if (url.scheme != 'https' || video.size <= 0) {
      throw const FormatException('Invalid private video download.');
    }
    final suffix = p.extension(video.originalPath).toLowerCase();
    if (!const ['.mp4', '.m4v', '.mov', '.webm'].contains(suffix)) {
      throw const FormatException('Unsupported video format.');
    }
    final filename = '${video.id}$suffix';
    final destination = File(p.join(_media.path, video.source.name, filename));
    final staging = File('${destination.path}.partial');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    await destination.parent.create(recursive: true);
    try {
      final request = await client.getUrl(url);
      request.followRedirects = false;
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException('Video download failed (${response.statusCode}).');
      }
      var received = 0;
      final sink = staging.openWrite();
      try {
        await for (final chunk in response) {
          received += chunk.length;
          if (received > video.size) {
            throw const FormatException('Download exceeded the expected size.');
          }
          sink.add(chunk);
          onProgress?.call(received, video.size);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (received != video.size) {
        throw const FormatException('The video download was incomplete.');
      }
      if (await destination.exists()) await destination.delete();
      await staging.rename(destination.path);
      final videos = await load();
      videos.removeWhere((item) => item.id == video.id);
      videos.add(LibraryVideo(
        id: video.id, source: video.source, section: video.section,
        title: video.title, originalPath: video.originalPath,
        filename: filename, size: received,
        topicOverride: video.topicOverride,
      ));
      await _save(videos);
    } finally {
      client.close(force: true);
      if (await staging.exists()) await staging.delete();
    }
  }

  Future<void> moveSection(LibraryVideo video, String section) async {
    if (!VideoCatalog.sections(video.source).contains(section)) {
      throw ArgumentError.value(section, 'section');
    }
    final videos = await load();
    final index = videos.indexWhere((v) => v.id == video.id);
    if (index < 0) return;
    videos[index] = video.inSection(section);
    await _save(videos);
  }

  Future<void> moveTopic(LibraryVideo video, String topic) async {
    if (!VideoCatalog.topics(video.source, video.section).contains(topic)) {
      throw ArgumentError.value(topic, 'topic');
    }
    final videos = await load();
    final index = videos.indexWhere((v) => v.id == video.id);
    if (index < 0) return;
    videos[index] = video.inTopic(topic);
    await _save(videos);
  }

  Future<void> remove(LibraryVideo video, {bool keepPlayback = false}) async {
    await removeCopies([video], keepPlayback: keepPlayback);
  }

  /// Deletes only the copies inside this app's video directory. Imported
  /// source folders and the private cloud catalog are never written to here.
  Future<int> removeCopies(Iterable<LibraryVideo> selection,
      {bool keepPlayback = true}) async {
    final ids = selection.map((video) => video.id).toSet();
    if (ids.isEmpty) return 0;
    final videos = await load();
    final selected = videos.where((video) => ids.contains(video.id)).toList();
    var reclaimed = 0;
    for (final video in selected) {
      final file = fileFor(video);
      if (await file.exists()) {
        reclaimed += await file.length();
        await file.delete();
      }
    }
    videos.removeWhere((video) => ids.contains(video.id));
    await _save(videos);
    if (!keepPlayback) {
      final records = await playback();
      var changed = false;
      for (final id in ids) {
        if (records.remove(id) != null) changed = true;
      }
      if (changed) {
        await _playbackIndex.writeAsString(jsonEncode(records), flush: true);
      }
    }
    return reclaimed;
  }
}
