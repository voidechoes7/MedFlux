import 'dart:convert';

import 'package:http/http.dart' as http;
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
    final response = await http.get(uri, headers: {
      'Authorization': 'Bearer ${session.accessToken}',
      'Accept': 'application/json',
    });
    if (response.statusCode == 401) {
      throw const QynxApiException('Your session expired. Sign in again.');
    }
    if (response.statusCode == 503) {
      throw const QynxApiException('The question service is being configured.');
    }
    if (response.statusCode != 200) {
      throw const QynxApiException('The QYNX service is unavailable.');
    }
    try {
      final data = jsonDecode(response.body);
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
