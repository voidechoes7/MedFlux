import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// A document handle is not necessarily a filesystem path (Android SAF).
class ContentFile {
  const ContentFile(
      {required this.id, required this.relativePath, required this.size});
  final String id;
  final String relativePath;

  /// -1 when the document provider does not know its size.
  final int size;

  String get name => p.posix.basename(relativePath);
}

abstract class ContentSource {
  Future<List<ContentFile>> listFiles();
  Future<void> copyTo(ContentFile file, File destination);
  Future<void> close() async {}
}

/// Reject provider-controlled paths that could escape the private staging area.
String safeContentPath(String relativePath) {
  final parts = relativePath.split('/');
  if (parts.any((part) =>
      part.isEmpty ||
      part == '.' ||
      part == '..' ||
      part.contains('\\') ||
      part.contains(':') ||
      part.contains('\u0000'))) {
    throw StateError('The selected folder contains an unsafe filename.');
  }
  return p.joinAll(parts);
}

class LocalContentSource extends ContentSource {
  LocalContentSource(this.directory);
  final Directory directory;

  @override
  Future<List<ContentFile>> listFiles() async {
    if (!await directory.exists()) {
      throw StateError('The selected folder is no longer available.');
    }
    final result = <ContentFile>[];
    await for (final file
        in directory.list(recursive: true, followLinks: false)) {
      if (file is File) {
        result.add(ContentFile(
          id: file.path,
          relativePath:
              p.split(p.relative(file.path, from: directory.path)).join('/'),
          size: await file.length(),
        ));
      }
    }
    return result;
  }

  @override
  Future<void> copyTo(ContentFile file, File destination) async {
    await destination.parent.create(recursive: true);
    await File(file.id).copy(destination.path);
  }
}

class AndroidContentSource extends ContentSource {
  AndroidContentSource._(this._sourceId);
  static const channel = MethodChannel('app.neoqbank.next/content_tree');
  final String _sourceId;

  static Future<AndroidContentSource?> pick() async {
    final id = await channel.invokeMethod<String>('pickDirectory');
    return id == null ? null : AndroidContentSource._(id);
  }

  @override
  Future<List<ContentFile>> listFiles() async {
    final rows = await channel.invokeListMethod<dynamic>(
      'listFiles',
      {'sourceId': _sourceId},
    );
    if (rows == null) {
      throw StateError('Android could not read the selected folder.');
    }
    return rows.map((row) {
      final values = Map<String, dynamic>.from(row as Map);
      return ContentFile(
        id: values['id'] as String,
        relativePath: values['relativePath'] as String,
        size: (values['size'] as num).toInt(),
      );
    }).toList(growable: false);
  }

  @override
  Future<void> copyTo(ContentFile file, File destination) async {
    await channel.invokeMethod<void>('copyFile', {
      'sourceId': _sourceId,
      'fileId': file.id,
      'destination': destination.path,
    });
  }

  @override
  Future<void> close() =>
      channel.invokeMethod<void>('close', {'sourceId': _sourceId});
}

/// Keeps an iOS security-scoped directory grant alive for the entire import.
class IosContentSource extends ContentSource {
  IosContentSource._(this._sourceId, String path)
      : _local = LocalContentSource(Directory(path));

  static const channel = MethodChannel('app.neoqbank.next/content_tree');
  final String _sourceId;
  final LocalContentSource _local;

  static Future<IosContentSource?> pick() async {
    final values = await channel.invokeMapMethod<String, dynamic>(
      'pickDirectory',
    );
    if (values == null) return null;
    final sourceId = values['sourceId'];
    final path = values['path'];
    if (sourceId is! String ||
        sourceId.isEmpty ||
        path is! String ||
        path.isEmpty) {
      throw PlatformException(
        code: 'invalid_folder_result',
        message: 'iPhone did not return a readable folder.',
      );
    }
    return IosContentSource._(sourceId, path);
  }

  @override
  Future<List<ContentFile>> listFiles() => _local.listFiles();

  @override
  Future<void> copyTo(ContentFile file, File destination) =>
      _local.copyTo(file, destination);

  @override
  Future<void> close() =>
      channel.invokeMethod<void>('close', {'sourceId': _sourceId});
}
