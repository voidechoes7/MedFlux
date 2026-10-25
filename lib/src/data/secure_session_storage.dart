import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Keystore-backed session persistence. The migration removes the plaintext
/// session only after the encrypted copy has been written and read back.
class QynxSessionStorage extends LocalStorage {
  QynxSessionStorage({required String projectRef,
    FlutterSecureStorage? storage, LocalStorage? legacy})
    : _storage=storage ?? const FlutterSecureStorage(),
      _legacy=legacy ?? SharedPreferencesLocalStorage(
        persistSessionKey:'sb-$projectRef-auth-token');

  static const sessionKey='qynx.secure.session.v1';
  final FlutterSecureStorage _storage;
  final LocalStorage _legacy;

  @override Future<void> initialize() async {
    await _legacy.initialize();
    final encrypted=await _storage.read(key:sessionKey);
    if(encrypted==null) {
      final old=await _legacy.accessToken();
      if(old!=null) {
        await _storage.write(key:sessionKey,value:old);
        if(await _storage.read(key:sessionKey)!=old) {
          throw StateError('Secure session migration could not be verified');
        }
      }
    }
    await _legacy.removePersistedSession();
  }
  @override Future<bool> hasAccessToken() async =>
    await _storage.read(key:sessionKey)!=null;
  @override Future<String?> accessToken()=>_storage.read(key:sessionKey);
  @override Future<void> persistSession(String persistSessionString)=>
    _storage.write(key:sessionKey,value:persistSessionString);
  @override Future<void> removePersistedSession() async {
    await _storage.delete(key:sessionKey);
    await _legacy.removePersistedSession();
  }
}
