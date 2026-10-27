import 'dart:typed_data';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
String create(Uint8List bytes, String mime) => web.URL.createObjectURL(web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime)));
void revoke(String url) => web.URL.revokeObjectURL(url);
