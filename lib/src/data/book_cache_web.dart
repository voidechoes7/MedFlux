import 'dart:js_interop';
import 'dart:typed_data';

@JS('mfRead')
external JSPromise<JSUint8Array> _read(
  JSString account,
  JSNumber offset,
  JSNumber length,
);
@JS('mfSave')
external JSPromise<JSAny?> _save(JSString account, JSString url);
@JS('mfForget')
external JSPromise<JSAny?> _forget(JSString account);

Future<Uint8List> read(String account, int offset, int length) async =>
    (await _read(account.toJS, offset.toJS, length.toJS).toDart).toDart;
Future<void> save(String account, String url) async {
  await _save(account.toJS, url.toJS).toDart;
}

Future<void> forget(String account) async {
  await _forget(account.toJS).toDart;
}
