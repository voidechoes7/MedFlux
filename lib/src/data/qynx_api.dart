import 'dart:convert';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Only the account and aggregate catalog endpoints are available today.
/// Question and answer routes must be implemented and authorized by the Worker.
class QynxApi {
  QynxApi(this._client);

  final SupabaseClient _client;

  static const String workerUrl = String.fromEnvironment(
    'QYNX_WORKER_URL',
    defaultValue: 'https://qynx-medical-qbank.voidrunner-812.workers.dev',
  );

  Future<Map<String, dynamic>> me() => _get('/v1/me');
  Future<Map<String, dynamic>> catalog() => _get('/v1/catalog');

  Future<Map<String, dynamic>> _get(String path) async {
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
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.authorizationHeader,
          'Bearer ${session.accessToken}');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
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
    if (status != 200) {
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
