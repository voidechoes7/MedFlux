import 'dart:typed_data';
String create(Uint8List bytes, String mime) => throw UnsupportedError('Web media only');
void revoke(String url) {}


Future<String> authenticated(String url,String token) async => throw UnsupportedError('Web only');
void closeAuthenticated(String url) {}
void clearAllAuthenticated() {}
