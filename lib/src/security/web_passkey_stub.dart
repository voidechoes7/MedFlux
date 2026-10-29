bool supported()=>false;
Future<String> create(String options)=>Future.error(UnsupportedError('Passkeys require a browser.'));
Future<String> authenticate(String options)=>Future.error(UnsupportedError('Passkeys require a browser.'));
