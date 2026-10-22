import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:qynx_qbank/src/data/video_library.dart';
import 'package:qynx_qbank/src/domain/video_catalog.dart';
import 'package:path/path.dart' as p;

/// A private, provider-independent HTTPS catalog. No object-store credentials
/// or video URLs are bundled into the application.
class RemoteVideoLibrary {
  RemoteVideoLibrary({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _endpointKey = 'video_cloud_endpoint_v1';
  static const _tokenKey = 'video_cloud_token_v1';
  final FlutterSecureStorage _storage;

  Future<Uri?> endpoint() async {
    final value = await _storage.read(key: _endpointKey);
    return value == null ? null : Uri.tryParse(value);
  }

  Future<void> configure(String endpoint, String token) async {
    final uri = Uri.tryParse(endpoint.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      throw const FormatException('Enter an HTTPS URL without a query or password.');
    }
    if (token.trim().isEmpty) throw const FormatException('Enter your access token.');
    await _storage.write(key: _tokenKey, value: token.trim());
    await _storage.write(key: _endpointKey,
        value: uri.toString().replaceFirst(RegExp(r'/$'), ''));
  }

  Future<void> disconnect() async {
    await _storage.delete(key: _endpointKey);
    await _storage.delete(key: _tokenKey);
  }

  Future<List<RemoteVideo>> catalog() async {
    final response = await _get('/catalog');
    final items = (jsonDecode(response) as Map<String, dynamic>)['videos'] as List;
    return parseCatalog(items);
  }

  Future<Uri> ticket(String key) async {
    final response = await _get('/ticket?key=${Uri.encodeQueryComponent(key)}');
    final value = (jsonDecode(response) as Map<String, dynamic>)['url'] as String;
    final url = Uri.parse(value);
    final base = await endpoint();
    if (base == null || url.scheme != 'https' || url.origin != base.origin) {
      throw const FormatException('Cloud returned an unexpected playback host.');
    }
    return url;
  }

  Future<String> _get(String path) async {
    final base = await endpoint();
    final token = await _storage.read(key: _tokenKey);
    if (base == null || token == null) {
      throw StateError('Connect a private video library first.');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(base.resolve(path));
      request.followRedirects = false;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException('Cloud request failed (${response.statusCode}).');
      }
      return await utf8.decoder.bind(response).join();
    } finally {
      client.close();
    }
  }

  /// Source names and the relative path use the same IDs as local imports.
  static List<RemoteVideo> parseCatalog(List<dynamic> items) {
    final result = <RemoteVideo>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final key = raw['key'];
      final size = raw['size'];
      if (key is! String || size is! num || size < 0) continue;
      final parts = key.split('/');
      if (parts.any((part) => part == '..' || part.isEmpty)) continue;
      VideoSource? source;
      List<String> relativeParts;
      if (parts.length >= 3 && parts.first == 'videos') {
        source = VideoSource.values.where((v) => v.name == parts[1]).firstOrNull;
        relativeParts = parts.skip(2).toList();
      } else if (parts.length >= 2 && parts.first == 'Sketchy') {
        // Accept the folder created in the R2 dashboard. Its Pharm subfolder
        // maps to Sketchy Pharm; otherwise it is treated as Sketchy Micro.
        final firstFolder = parts.length > 2 ? parts[1].toLowerCase() : '';
        source = const {'pharm', 'pharmacology', 'sketchy pharm'}
                .contains(firstFolder)
            ? VideoSource.sketchyPharm
            : VideoSource.sketchyMicro;
        relativeParts = parts.skip(1).toList();
      } else if (parts.length >= 2 && parts.first == 'Pathoma') {
        source = VideoSource.pathoma;
        relativeParts = parts.skip(1).toList();
      } else if (parts.length >= 2 &&
          const {'Boards and Beyond', 'Boards & Beyond'}.contains(parts.first)) {
        source = VideoSource.boardsBeyond;
        relativeParts = parts.skip(1).toList();
      } else if (parts.length >= 3 && parts.first == 'My') {
        source = VideoSource.personal;
        relativeParts = parts.skip(1).toList();
      } else {
        continue;
      }
      if (source == null) continue;
      if (source == VideoSource.personal && relativeParts.length < 2) continue;
      final relative = p.posix.joinAll(relativeParts);
      if (!const ['.mp4', '.m4v', '.mov', '.webm']
          .contains(p.extension(relative).toLowerCase())) {
        continue;
      }
      result.add(RemoteVideo(
        key: key,
        video: LibraryVideo(
          id: LibraryVideo.idFor(source, relative),
          source: source,
          section: VideoCatalog.classify(source, relative),
          title: VideoCatalog.title(p.posix.basename(relative)),
          originalPath: relative,
          filename: '',
          size: size.toInt(),
        ),
      ));
    }
    return result;
  }
}

class RemoteVideo {
  const RemoteVideo({required this.key, required this.video});
  final String key;
  final LibraryVideo video;
}
