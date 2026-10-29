import 'dart:js_interop';

@JS('qynxPasskeys.supported')
external JSBoolean _supported();
@JS('qynxPasskeys.create')
external JSPromise<JSString> _create(JSString options);
@JS('qynxPasskeys.get')
external JSPromise<JSString> _authenticate(JSString options);

bool supported(){try{return _supported().toDart;}catch(_){return false;}}
Future<String> create(String options)async=>(await _create(options.toJS).toDart).toDart;
Future<String> authenticate(String options)async=>(await _authenticate(options.toJS).toDart).toDart;
