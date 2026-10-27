import 'dart:typed_data';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
String create(Uint8List bytes, String mime) {
  if (bytes.length > 12 && String.fromCharCodes(bytes.sublist(4,8)) == 'ftyp') { mime = mime.startsWith('audio') ? 'audio/mp4' : 'video/mp4'; }
  else if (bytes.length > 3 && (String.fromCharCodes(bytes.sublist(0,3)) == 'ID3' || (bytes[0] == 255 && (bytes[1] & 224) == 224))) { mime = 'audio/mpeg'; }
  else if (bytes.length > 4 && String.fromCharCodes(bytes.sublist(0,4)) == 'RIFF') { mime = 'audio/wav'; }
  return web.URL.createObjectURL(web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime)));
}
void revoke(String url) => web.URL.revokeObjectURL(url);
