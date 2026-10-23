import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Short-lived HTTPS transport. No question JSON or media is written to disk.
class QynxApi {
  QynxApi(this._client);

  final SupabaseClient _client;

  static const String workerUrl = String.fromEnvironment(
    'QYNX_WORKER_URL',
    defaultValue: 'https://qynx-medical-qbank.voidrunner-812.workers.dev',
  );

  Future<Map<String, dynamic>> me() => _get('/v1/me');
  Future<Map<String, dynamic>> catalog() => _get('/v1/catalog');
  Future<Map<String, dynamic>> progress() => _get('/v1/progress');
  Future<Map<String, dynamic>> resetProgress() =>
      _request('POST', '/v1/progress/reset', {'confirmation': 'RESET'});
  Future<Map<String, dynamic>> deleteBlock(String blockId) =>
      _request('POST', '/v1/blocks/$blockId/delete', {'confirmation': 'DELETE'});
  Future<Map<String, dynamic>> review(String kind) {
    if (!['marked', 'incorrect', 'unused', 'notes'].contains(kind)) {
      throw const QynxApiException('Invalid review type.');
    }
    return _get('/v1/review/$kind');
  }
  Future<Map<String, dynamic>> findQuestion(int sourceId) {
    if (sourceId < 1 || sourceId > 999999) {
      throw const QynxApiException('Enter a valid question ID.');
    }
    return _get('/v1/find/$sourceId');
  }
  Future<Map<String, dynamic>> linkCode() => _request('POST', '/v1/link-code');
  Future<Map<String, dynamic>> createBlock({
    required String mode,
    required int size,
    required String idempotencyKey,
    List<int>? subjectIds,
    List<int>? systemIds,
  }) => _request('POST', '/v1/blocks', {
    'mode': mode, 'size': size, 'idempotencyKey': idempotencyKey,
    if (subjectIds != null) 'subjectIds': subjectIds,
    if (systemIds != null) 'systemIds': systemIds,
  });
  Future<Map<String, dynamic>> question(String blockId, int position) =>
      _get('/v1/blocks/$blockId/items/$position');
  Future<Map<String, dynamic>> blocks() => _get('/v1/blocks');
  Future<Map<String, dynamic>> block(String blockId) =>
      _get('/v1/blocks/$blockId');
  Future<Map<String, dynamic>> savePosition(String blockId, int position) =>
      _request('POST', '/v1/blocks/$blockId/position',
        {'position': position});
  Future<Map<String, dynamic>> solution(String blockId, int position) =>
      _get('/v1/blocks/$blockId/items/$position/solution');
  Future<Map<String, dynamic>> finish(String blockId) =>
      _request('POST', '/v1/blocks/$blockId/finish');
  Future<Map<String, dynamic>> lookupOrder(String code) =>
      _get('/v1/admin/order/$code');
  Future<Map<String, dynamic>> changeAccess({
    required String code, required String action,
    int? months, String? reference,
  }) => _request('POST', '/v1/admin/access', {
    'code': code, 'action': action,
    if (months != null) 'months': months,
    if (reference != null) 'reference': reference,
  });

  Future<Uint8List> media(
    String blockId, int position, String mediaId, {int? start}
  ) async {
    final session = _client.auth.currentSession;
    if (session == null) throw const QynxApiException('Sign in to continue.');
    final uri = mediaUri(blockId, position, mediaId);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.authorizationHeader,
          'Bearer ${session.accessToken}');
      if (start != null) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-');
      }
      final response = await request.close().timeout(
        const Duration(seconds: 20));
      if (response.statusCode != 200 && response.statusCode != 206) {
        throw const QynxApiException('The media is not available.');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        bytes.add(chunk);
        if (bytes.length > 5000000) {
          throw const QynxApiException('The media response is too large.');
        }
      }
      return bytes.takeBytes();
    } finally {
      client.close(force: true);
    }
  }

  /// A Worker URL, never a bucket URL. The Android media player uses bounded
  /// authenticated HTTP ranges and is disposed when the question is hidden.
  Uri mediaUri(String blockId, int position, String mediaId) {
    final uri = Uri.parse(workerUrl).resolve(
      '/v1/blocks/$blockId/items/$position/media/$mediaId');
    if (uri.scheme != 'https') {
      throw const QynxApiException('The QYNX server address is invalid.');
    }
    return uri;
  }

  Map<String, String> mediaHeaders() {
    final session = _client.auth.currentSession;
    if (session == null) throw const QynxApiException('Sign in to continue.');
    return {'Authorization': 'Bearer ${session.accessToken}'};
  }
  Future<Map<String, dynamic>> answer(
    String blockId, int position, int selectedAnswer,
  ) => _request('POST', '/v1/blocks/$blockId/items/$position/answer', {
    'selectedAnswer': selectedAnswer,
  });
  Future<Map<String, dynamic>> setBookmark(
      String blockId, int position, bool bookmarked) =>
    _request('POST', '/v1/blocks/$blockId/items/$position/bookmark',
      {'bookmarked': bookmarked});
  Future<Map<String, dynamic>> saveNote(
      String blockId, int position, String note) =>
    _request('POST', '/v1/blocks/$blockId/items/$position/note',
      {'note': note});

  Future<Map<String, dynamic>> _get(String path) =>
      _request('GET', path);

  Future<Map<String, dynamic>> _request(
    String method, String path, [Map<String, dynamic>? payload]
  ) async {
    final session = _client.auth.currentSession;
    if (session == null) throw const QynxApiException('Sign in to continue.');
    final uri = Uri.parse(workerUrl).resolve(path);
    if (uri.scheme != 'https') {
      throw const QynxApiException('The QYNX server address is invalid.');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    int status;
    String body;
    try {
      final request = await client.openUrl(method, uri);
      request.headers.set(HttpHeaders.authorizationHeader,
          'Bearer ${session.accessToken}');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (payload != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(payload));
      }
      final response = await request.close().timeout(const Duration(seconds: 15));
      status = response.statusCode;
      body = await utf8.decoder.bind(response).join().timeout(
          const Duration(seconds: 15));
    } finally {
      client.close(force: true);
    }
    if (status == 401) {
      throw const QynxApiException('Your session expired. Sign in again.');
    }
    if (status == 503) {
      throw const QynxApiException('The question service is being configured.');
    }
    if (status == 403) {
      throw const QynxApiException(
        'Access is pending, expired, or unavailable for this block.');
    }
    if (status == 409) {
      if (body.contains('NOT_ENOUGH_QUESTIONS')) {
        throw const QynxApiException(
          'There are not enough questions for these filters. Choose more topics.');
      }
      throw const QynxApiException(
        'This request conflicts with an earlier action. Refresh your account.');
    }
    if (status == 404) {
      throw const QynxApiException(
        'This item was not found in your available blocks.');
    }
    if (status == 429) {
      throw const QynxApiException(
        'You reached the block limit for the past 24 hours.');
    }
    if (status != 200 && status != 201) {
      throw const QynxApiException('The QYNX service is unavailable.');
    }
    try {
      final data = jsonDecode(body);
      if (data is Map<String, dynamic>) return data;
    } on FormatException {
      // Ignore upstream details: they can contain sensitive diagnostics.
    }
    throw const QynxApiException('The QYNX service returned invalid data.');
  }
}

class QynxApiException implements Exception {
  const QynxApiException(this.message);
  final String message;
}
