import 'dart:typed_data';

Future<Uint8List> read(String account, int start, int length) =>
    throw UnsupportedError('Web only');
Future<void> save(String account, String url) =>
    throw UnsupportedError('Web only');
Future<void> forget(String account) => throw UnsupportedError('Web only');
