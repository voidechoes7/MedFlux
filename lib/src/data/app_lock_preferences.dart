import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only two non-secret on/off preferences live here; never passwords or tokens.
/// Native settings stay in secure storage. Web settings persist independently
/// of the encrypted auth session and migrate existing secure boolean values.
class AppLockPreferences {
  AppLockPreferences({FlutterSecureStorage? secureStorage,SharedPreferencesAsync? preferences,bool? useWebStorage})
    :_secure=secureStorage??const FlutterSecureStorage(),_providedPreferences=preferences,_web=useWebStorage??kIsWeb;
  final FlutterSecureStorage _secure;
  final SharedPreferencesAsync? _providedPreferences;
  late final SharedPreferencesAsync _preferences=_providedPreferences??SharedPreferencesAsync();
  final bool _web;
  String _key(String key)=>'qynx.web.lock.preferences.$key';
  Future<String?> read({required String key}) async {
    if(!_web)return _secure.read(key:key);
    final stored=await _preferences.getString(_key(key));
    if(stored=='true'||stored=='false')return stored;
    String? legacy;
    try{legacy=await _secure.read(key:key);}catch(_){return 'true';} // Fail closed if legacy state cannot be read.
    if(legacy!=null&&(legacy=='true'||legacy=='false'))await write(key:key,value:legacy);
    return legacy;
  }
  Future<void> write({required String key,required String value}) async {
    if(value!='true'&&value!='false')throw ArgumentError('Only lock booleans may be stored');
    if(_web){await _preferences.setString(_key(key),value);if(await _preferences.getString(_key(key))!=value)throw StateError('Lock setting did not persist');}
    else{await _secure.write(key:key,value:value);if(await _secure.read(key:key)!=value)throw StateError('Lock setting did not persist');}
  }
  Future<void> delete({required String key})async{
    // Persist an explicit false so a migrated manual marker cannot resurrect.
    if(_web){await write(key:key,value:'false');}else{await _secure.delete(key:key);}
  }
}
