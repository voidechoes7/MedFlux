import 'package:supabase_flutter/supabase_flutter.dart';

class CloudActivationResult {
  const CloudActivationResult({
    required this.licenseId,
    required this.deviceId,
    required this.status,
    required this.verifiedAt,
    required this.nextCheckHours,
    required this.offlineGraceDays,
  });

  final String? licenseId;
  final String deviceId;
  final String status;
  final DateTime verifiedAt;
  final int nextCheckHours;
  final int offlineGraceDays;
}

class CloudSyncRecord {
  const CloudSyncRecord({
    required this.id,
    required this.deviceId,
    required this.nonce,
    required this.ciphertext,
  });

  final String id;
  final String deviceId;
  final String nonce;
  final String ciphertext;
}

class SupabaseGateway {
  SupabaseClient get _client => Supabase.instance.client;

  Future<void> ensureAnonymousSession() async {
    if (_client.auth.currentSession != null) return;
    await _client.auth.signInAnonymously();
  }

  Future<CloudActivationResult> activate({
    required String activationCode,
    required String deviceId,
    required String platform,
  }) async {
    await ensureAnonymousSession();
    final response = await _client.rpc('activate_neo_device', params: {
      'p_activation_code': activationCode,
      'p_device_id': deviceId,
      'p_platform': platform,
      'p_label_ciphertext': null,
    });
    return _activationResult(response, fallbackDeviceId: deviceId);
  }

  Future<CloudActivationResult> checkActivation(String deviceId) async {
    await ensureAnonymousSession();
    final response = await _client.rpc(
      'check_neo_activation',
      params: {'p_device_id': deviceId},
    );
    return _activationResult(response, fallbackDeviceId: deviceId);
  }

  Future<bool> configureSync({
    required String deviceId,
    required String fingerprint,
  }) async {
    final response = await _client.rpc('configure_neo_sync', params: {
      'p_device_id': deviceId,
      'p_sync_key_fingerprint': fingerprint,
    });
    return response == true;
  }

  Future<List<CloudSyncRecord>> pull({required String licenseId}) async {
    const pageSize = 1000;
    final records = <CloudSyncRecord>[];
    for (var offset = 0; ; offset += pageSize) {
      final rows = await _client
          .from('neo_sync_events')
          .select('id,device_id,nonce,ciphertext')
          .eq('license_id', licenseId)
          .order('created_at')
          .order('id')
          .range(offset, offset + pageSize - 1);
      for (final raw in rows) {
        records.add(CloudSyncRecord(
          id: raw['id'] as String,
          deviceId: raw['device_id'] as String,
          nonce: raw['nonce'] as String,
          ciphertext: raw['ciphertext'] as String,
        ));
      }
      if (rows.length < pageSize) return records;
    }
  }

  Future<void> push({
    required String id,
    required String licenseId,
    required String deviceId,
    required int sequence,
    required String nonce,
    required String ciphertext,
    required DateTime clientCreatedAt,
  }) async {
    await _client.from('neo_sync_events').insert({
      'id': id,
      'license_id': licenseId,
      'device_id': deviceId,
      'origin_sequence': sequence,
      'nonce': nonce,
      'ciphertext': ciphertext,
      'client_created_at': clientCreatedAt.toUtc().toIso8601String(),
    });
  }

  CloudActivationResult _activationResult(
    Object? response, {
    required String fallbackDeviceId,
  }) {
    final Object? raw = response is List && response.isNotEmpty
        ? response.first
        : response;
    if (raw is! Map) {
      throw const AuthException('The activation server returned invalid data.');
    }
    final row = Map<String, Object?>.from(raw);
    return CloudActivationResult(
      licenseId: row['license_id'] as String?,
      deviceId: row['device_id'] as String? ?? fallbackDeviceId,
      status: row['activation_status'] as String? ?? 'expired',
      verifiedAt: DateTime.parse(row['verified_at'] as String).toUtc(),
      nextCheckHours: (row['next_check_hours'] as num?)?.toInt() ?? 24,
      offlineGraceDays: (row['offline_grace_days'] as num?)?.toInt() ?? 7,
    );
  }
}
