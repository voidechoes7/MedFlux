import 'dart:convert';
import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Short-lived HTTPS transport. No question JSON or media is written to disk.
class QynxApi {
  QynxApi(this._client);

  final SupabaseClient _client;
  final http.Client _http = http.Client();
  final _questions = <String, Map<String,dynamic>>{};
  final _images = <String,Uint8List>{};
  DateTime? _leaseUntil;
  DateTime? accessExpiresAt;
  String? _memoryUser;
  int _generation=0;
  int _imageBytes=0;
  Future<Session?>? _refreshing;

  Future<Session?> _refreshSession() async {
    final pending=_refreshing;
    if(pending!=null) return pending;
    final task=_client.auth.refreshSession().then((result)=>result.session);
    _refreshing=task;
    try { return await task; } finally { if(identical(_refreshing,task)) _refreshing=null; }
  }

  Future<Session> _authorizedSession() async {
    var session=_client.auth.currentSession;
    if(session==null) throw const QynxApiException('Sign in to continue.');
    final expiry=session.expiresAt;
    if(expiry!=null && expiry<=DateTime.now().millisecondsSinceEpoch~/1000+30) {
      try { session=await _refreshSession(); }
      on AuthException { throw const QynxApiException('Your session expired. Sign in again.'); }
      catch (_) { throw const QynxApiException('Unable to renew your session. Reconnect and retry.',retryable:true); }
    }
    if(session==null) throw const QynxApiException('Your session expired. Sign in again.');
    return session;
  }

  void clearStudyMemory() {
    _generation++;
    _questions.clear(); _images.clear(); _imageBytes=0; _leaseUntil=null;
  }
  void close() { clearStudyMemory(); _http.close(); }
  bool get _memoryLive {
    final user=_client.auth.currentUser?.id;
    if(user==null || user!=_memoryUser || _leaseUntil==null || !DateTime.now().isBefore(_leaseUntil!)) {
      clearStudyMemory(); _memoryUser=user; return false;
    }
    return true;
  }
  void _setLease(Map<String,dynamic> access) {
    var until=DateTime.now().add(const Duration(seconds:60));
    final expiry=DateTime.tryParse('${access['expiresAt'] ?? ''}');
    accessExpiresAt=expiry;
    if(expiry!=null && expiry.isBefore(until)) until=expiry;
    _memoryUser=_client.auth.currentUser?.id;
    _leaseUntil=until;
  }
  Future<void> renewStudyLease() async {
    final access=await me();
    if(!['owner','paid','trial'].contains(access['access'])) {
      clearStudyMemory(); throw const QynxApiException('Your study access is no longer active.');
    }
    _setLease(access);
  }
  Future<void> warmBlock(String blockId) async {
    final epoch=_generation;
    final data=await _get('/v1/blocks/$blockId/prefetch');
    if(epoch!=_generation) return;
    _memoryUser=_client.auth.currentUser?.id;
    _setLease(data);
    for(final q in data['questions'] as List? ?? const []) {
      if(q is Map<String,dynamic> && q['position'] is int) _questions['$blockId/${q['position']}']=q;
    }
  }
  Future<void> preloadImages(String blockId,int position) async {
    final q=_questions['$blockId/$position'];
    for(final m in q?['media'] as List? ?? const []) {
      if(m is Map && '${m['mime']}'.startsWith('image/')) {
        try { await media(blockId,position,m['id'] as String); } catch (_) { /* Visible image has retry. */ }
      }
    }
  }
  Future<Map<String,dynamic>> users({String search='',int offset=0}) =>
    _get('/v1/admin/users?${Uri(queryParameters:{'search':search,'offset':'$offset'}).query}');
  Future<void> deleteInactiveUser(String userId) async {
    await _request('POST', '/v1/admin/users/$userId/delete',
      {'confirmation': 'DELETE_INACTIVE_ACCOUNT'});
  }
  Future<Map<String,dynamic>> changeUserAccess({required String userId,required String action,int? months,String? reference,int? durationSeconds}) =>
    _request('POST','/v1/admin/access',{'userId':userId,'action':action,
      if(months!=null) 'months':months,if(reference!=null) 'reference':reference,
      if(durationSeconds!=null) 'durationSeconds':durationSeconds});

  Future<Map<String,dynamic>> ownerPasskeyStatus() => _get('/v1/admin/passkeys/status');
  Future<Map<String,dynamic>> ownerPasskey(String action,Map<String,dynamic> body) =>
    _request('POST','/v1/admin/passkeys/$action',body);

  static const String workerUrl = String.fromEnvironment(
    'QYNX_WORKER_URL',
    defaultValue: 'https://qynx-medical-qbank.voidrunner-812.workers.dev',
  );

  Future<Map<String,dynamic>> trialRequests()=>_get('/v1/admin/trials');
  Future<Map<String,dynamic>> trialInvitation(String userId,String action)=>_request('POST','/v1/admin/trials',{'userId':userId,'action':action});
  Future<Map<String,dynamic>> redeemTrial(String code)=>_request('POST','/v1/trial/redeem',{'code':code});
  Future<Map<String,dynamic>> recoveryKeyStatus()=>_get('/v1/recovery-key');
  Future<Map<String,dynamic>> issueRecoveryKey(String password)=>_request('POST','/v1/recovery-key',{'action':'issue','password':password});
  Future<Map<String,dynamic>> acknowledgeRecoveryKey(String key)=>_request('POST','/v1/recovery-key',{'action':'ack','key':key});
  Future<Map<String,dynamic>> recoverPassword(String login,String key,String password) =>
    _request('POST','/v1/auth/recover',{
      (login.contains('@')?'email':'username'):login,'key':key,'password':password},false);

  Future<void> enterUsername(String username, String password, {required bool creating}) async {
    final path = creating ? 'register' : 'login';
    final data = await _request('POST', '/v1/auth/username/$path',
      {'username':username,'password':password}, false);
    final token = data['refreshToken'];
    if (token is! String || token.isEmpty) {
      throw const QynxApiException('Unable to establish a session. Try signing in again.');
    }
    await _client.auth.setSession(token);
  }

  Future<Map<String,dynamic>> username() => _get('/v1/username');
  Future<Map<String,dynamic>> saveUsername(String value) =>
    _request('POST', '/v1/username', {'username':value});
  Future<Map<String,dynamic>> flashcards() => _get('/v1/flashcards');
  Future<Map<String,dynamic>> changeFlashcard(Map<String,dynamic> action) =>
    _request('POST', '/v1/flashcards', action);

  Future<Map<String, dynamic>> me() => _get('/v1/me');
  Future<Map<String,dynamic>> backupStatus()=>_get('/v1/admin/backups');
  Future<Map<String,dynamic>> generalBackup(String action)=>_request('POST','/v1/admin/backups',{'action':action,'confirmation':'OWNER_BACKUP'});
  Future<Map<String, dynamic>> profile() => _get('/v1/profile');
  Future<Map<String, dynamic>> saveProfile(String name,String exam) =>
    _request('POST','/v1/profile',{'displayName':name,'examGoal':exam});
  Future<Map<String, dynamic>> sessions() => _get('/v1/sessions');
  Future<Map<String, dynamic>> closeSessions(String action,{String? sessionId}) =>
    _request('POST','/v1/sessions',{'action':action,'confirmation':'SIGN_OUT',if(sessionId!=null)'sessionId':sessionId});
  Future<Map<String, dynamic>> recovery(String userId,String action,{String? checkpointId,String? passphrase,Map<String,dynamic>? backup}) =>
    _request('POST','/v1/admin/users/$userId/recovery',{'action':action,if(checkpointId!=null)'checkpointId':checkpointId,
      if(passphrase!=null)'passphrase':passphrase,if(backup!=null)'backup':backup,if(action=='restore')'confirmation':'RESTORE_PROGRESS'});
  Future<Map<String, dynamic>> catalog() => _get('/v1/catalog');
  Future<Map<String, dynamic>> progress() => _get('/v1/progress');
  Future<Map<String, dynamic>> resetProgress() =>
      _request('POST', '/v1/progress/reset', {'confirmation': 'RESET'});
  Future<Map<String, dynamic>> deleteBlock(String blockId) =>
      _request('POST', '/v1/blocks/$blockId/delete', {'confirmation': 'DELETE'});
  Future<Map<String, dynamic>> review(String kind) {
    if (!['marked', 'incorrect', 'unused', 'notes'].contains(kind)) {
      throw const QynxApiException('Invalid review type.');
    }
    return _get('/v1/review/$kind');
  }
  Future<Map<String, dynamic>> findQuestion(int sourceId) {
    if (sourceId < 1 || sourceId > 999999) {
      throw const QynxApiException('Enter a valid question ID.');
    }
    return _get('/v1/find/$sourceId');
  }
  Future<Map<String, dynamic>> linkCode() => _request('POST', '/v1/link-code');
  Future<Map<String, dynamic>> personalCollections() => _get('/v1/collections');

  Future<Map<String, dynamic>> personalCatalog(String collectionId) =>
      _get('/v1/collections?id=${Uri.encodeQueryComponent(collectionId)}');

  Future<Map<String, dynamic>> createPersonalBlock({
    required String collectionId,
    required String mode,
    required int size,
    required String idempotencyKey,
    List<int>? subjectIds,
    List<int>? systemIds,
  }) => _request('POST', '/v1/blocks', {
    'collectionId': collectionId, 'mode': mode, 'size': size,
    'idempotencyKey': idempotencyKey,
    if (subjectIds != null) 'subjectIds': subjectIds,
    if (systemIds != null) 'systemIds': systemIds,
  });

  Future<Map<String, dynamic>> topicPractice(Map<String,dynamic> filters) =>
      _request('POST', '/v1/topic', filters);

  Future<Map<String, dynamic>> createBlock({
    required String mode,
    required int size,
    required String idempotencyKey,
    List<int>? subjectIds,
    List<int>? systemIds,
  }) => _request('POST', '/v1/blocks', {
    'mode': mode, 'size': size, 'idempotencyKey': idempotencyKey,
    if (subjectIds != null) 'subjectIds': subjectIds,
    if (systemIds != null) 'systemIds': systemIds,
  });
  Future<Map<String, dynamic>> question(String blockId, int position) async {
    if(_memoryLive && _questions.containsKey('$blockId/$position')) return _questions['$blockId/$position']!;
    return _get('/v1/blocks/$blockId/items/$position');
  }
  Future<Map<String, dynamic>> blocks() => _get('/v1/blocks');
  Future<Map<String, dynamic>> block(String blockId) =>
      _get('/v1/blocks/$blockId');
  Future<Map<String, dynamic>> savePosition(String blockId, int position) =>
      _request('POST', '/v1/blocks/$blockId/position',
        {'position': position});
  Future<Map<String,dynamic>> saveClock(String blockId,int position,int elapsed,bool paused) =>
    _request('POST','/v1/blocks/$blockId/position',{'position':position,'elapsedSeconds':elapsed,'paused':paused});
  Future<Map<String, dynamic>> solution(String blockId, int position) =>
      _get('/v1/blocks/$blockId/items/$position/solution');
  Future<Map<String, dynamic>> finish(String blockId) =>
      _request('POST', '/v1/blocks/$blockId/finish');
  Future<Map<String, dynamic>> lookupOrder(String code) =>
      _get('/v1/admin/order/$code');
  Future<Map<String, dynamic>> changeAccess({
    required String code, required String action,
    int? months, String? reference,
  }) => _request('POST', '/v1/admin/access', {
    'code': code, 'action': action,
    if (months != null) 'months': months,
    if (reference != null) 'reference': reference,
  });

  Future<Uint8List> readingEntry(String key) async {
    if (!RegExp(r'^(catalog|[atq][0-9]{1,9}|i[a-zA-Z0-9]{1,40})$').hasMatch(key)) {
      throw const FormatException();
    }
    final session=await _authorizedSession();
    final uri=Uri.parse(workerUrl).resolve('/v1/reading/$key');
    if(uri.scheme!='https') throw const FormatException();
    final req=http.Request('GET',uri);
    req.headers['Authorization']='Bearer ${session.accessToken}';
    final r=await _http.send(req).timeout(const Duration(seconds:25));
    if(r.statusCode!=200) {
      await r.stream.drain<void>();
      throw const QynxApiException('Library access is unavailable. Check your plan or connection.');
    }
    return r.stream.toBytes().timeout(const Duration(seconds:25));
  }

  Future<Uint8List> media(
    String blockId, int position, String mediaId, {int? start}
  ) async {
    final cacheKey='$blockId/$position/$mediaId';
    if(start==null && _memoryLive && _images.containsKey(cacheKey)) return _images[cacheKey]!;
    final epoch=_generation;
    final session = await _authorizedSession();
    final uri = mediaUri(blockId, position, mediaId);
    final client = _http;
    try {
      final request = http.Request('GET', uri);
      request.headers['Authorization'] = 'Bearer ${session.accessToken}';
      if (start != null) {
        request.headers['Range'] = 'bytes=$start-';
      }
      final response = await client.send(request).timeout(
        const Duration(seconds: 20));
      if (response.statusCode != 200 && response.statusCode != 206) {
        throw const QynxApiException('The media is not available.');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(const Duration(seconds: 30))) {
        bytes.add(chunk);
        if (bytes.length > 5000000) {
          throw const QynxApiException('The media response is too large.');
        }
      }
      final result=bytes.takeBytes();
      if(start==null && epoch==_generation && _memoryLive && _imageBytes+result.length<=30000000) {
        _images[cacheKey]=result; _imageBytes+=result.length;
      }
      return result;
    } finally {
      // Reuse authenticated HTTPS connections; no HTTP disk cache is used.
    }
  }

  /// A Worker URL, never a bucket URL. The Android media player uses bounded
  /// authenticated HTTP ranges and is disposed when the question is hidden.
  Uri mediaUri(String blockId, int position, String mediaId) {
    final uri = Uri.parse(workerUrl).resolve(
      '/v1/blocks/$blockId/items/$position/media/$mediaId');
    if (uri.scheme != 'https') {
      throw const QynxApiException('The MedFlux server address is invalid.');
    }
    return uri;
  }

  Map<String, String> mediaHeaders() {
    final session = _client.auth.currentSession;
    if (session == null) throw const QynxApiException('Sign in to continue.');
    return {'Authorization': 'Bearer ${session.accessToken}',
      if (!kIsWeb) 'X-Qynx-Native-Media': '1'};
  }
  Future<Map<String, dynamic>> answer(
    String blockId, int position, int selectedAnswer,
  ) => _request('POST', '/v1/blocks/$blockId/items/$position/answer', {
    'selectedAnswer': selectedAnswer,
  });
  Future<Map<String, dynamic>> setBookmark(String blockId,int position,bool bookmarked) async {
    final result=await _request('POST','/v1/blocks/$blockId/items/$position/bookmark',{'bookmarked':bookmarked});
    _questions['$blockId/$position']?['bookmarked']=bookmarked; return result;
  }
  Future<Map<String, dynamic>> saveNote(String blockId,int position,String note) async {
    final result=await _request('POST','/v1/blocks/$blockId/items/$position/note',{'note':note});
    _questions['$blockId/$position']?['note']=result['note'] ?? ''; return result;
  }

  Future<Map<String, dynamic>> _get(String path) async {
    // Retry only reads. Answers and administrative mutations are never replayed.
    for(var attempt=0;;attempt++) {
      try { return await _request('GET',path); }
      on QynxApiException catch(error) {
        if(!error.retryable || attempt>=1) rethrow;
      } on http.ClientException { if(attempt>=1) rethrow; }
      on TimeoutException { if(attempt>=1) rethrow; }
      await Future<void>.delayed(const Duration(milliseconds:350));
    }
  }

  Future<Map<String, dynamic>> _request(
    String method, String path, [Map<String, dynamic>? payload,bool authenticated=true]
  ) async {
    final session = authenticated ? await _authorizedSession() : null;
    final uri = Uri.parse(workerUrl).resolve(path);
    if (uri.scheme != 'https') {
      throw const QynxApiException('The MedFlux server address is invalid.');
    }
    final client = _http;
    int status;
    String body;
    try {
      final request = http.Request(method, uri);
      if(session!=null) {
        request.headers['Authorization'] = 'Bearer ${session.accessToken}';
      }
      request.headers['Accept'] = 'application/json';
      request.headers['X-Qynx-Platform'] = kIsWeb ? 'web' : defaultTargetPlatform.name;
      if (payload != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(payload);
      }
      final response = await client.send(request).timeout(const Duration(seconds: 15));
      status = response.statusCode;
      body = await utf8.decoder.bind(response.stream).join().timeout(
          const Duration(seconds: 15));
    } finally {
      // Reuse authenticated HTTPS connections; no HTTP disk cache is used.
    }
    if(status==400) {
      final String error;
      try {error='${(jsonDecode(body) as Map)['error']}';}catch(_){throw const QynxApiException('The request could not be completed.');}
      throw QynxApiException(switch(error){
        'INVALID_TRIAL_CODE'=>'This trial code is invalid, expired, already used, or belongs to another account.',
        'TRIAL_UNAVAILABLE'=>'This account is not eligible for a new trial.',
        'INVALID_RECOVERY_KEY'=>'Check your account and recovery key. If a recovery was interrupted, wait five minutes before retrying.',
        'INVALID_USERNAME'=>'Use 3–24 characters: letters, numbers, periods, hyphens or underscores. Start with a letter or number.',
        'USERNAME_UNAVAILABLE'=>'That username is unavailable. Choose another one.',
        'USERNAME_ALREADY_SET'=>'Your account already has a username. Sign in with that username.',
        'LOGIN_REJECTED'=>'Check your username and password, then try again.',
        'SIGN_IN_AFTER_REGISTRATION'=>'Account created. Switch to Sign in and enter your username and password.',
        'FLASHCARD_CHANGED'=>'This card changed on another device. Refresh your deck and try again.',
        'FLASHCARD_LIMIT'=>'This deck has reached 250 cards. Remove a card before adding another.',
        'INVALID_PASSWORD'=>'Use at least 12 characters. If the password is very long, shorten it.',
        'PASSWORD_REJECTED'=>'Your current password was not accepted.',
        'RECOVERY_UNAVAILABLE'=>'This account uses a separate recovery method.',
        'RECOVERY_IN_PROGRESS'=>'A recovery is in progress. Wait five minutes and retry with your recovery key.',
        _=>'The request could not be completed. Refresh and retry.',
      });
    }
    if (status == 401) {
      clearStudyMemory();
      throw const QynxApiException('Your session expired or was signed out. Sign in again.',sessionEnded:true);
    }
    if (status >= 500) {
      throw const QynxApiException('The service could not confirm this request. Check your last change before retrying.',retryable:true);
    }
    if(status == 422) {
      throw const QynxApiException('The clinical context for this item is unavailable. Return using the question navigator.');
    }
    if(status==403&&body.contains('MFA_REVERIFY_REQUIRED')) {throw const QynxApiException('Verify your authenticator again to continue.', code: 'MFA_REVERIFY_REQUIRED');}
    if (status == 403) {
      throw const QynxApiException(
        'Access is pending, expired, or unavailable for this block.');
    }
    if (status == 409) {
      if (body.contains('"ACCOUNT_NOT_INACTIVE"')) {
        throw const QynxApiException('The account has recent activity, remaining access or an unused trial code.');
      }
      if (body.contains('"PROTECTED_ACCOUNT"')) {
        throw const QynxApiException('Owner and administrator accounts are protected from deletion.');
      }
      if (body.contains('TOPIC_CHANGED')) {
        throw const QynxApiException('Availability changed. Choose a smaller set or refresh.');
      }
      if (body.contains('NOT_ENOUGH_QUESTIONS')) {
        throw const QynxApiException(
          'There are not enough unused questions for these filters. Counts have been refreshed. Choose more categories or resume an open session.');
      }
      throw const QynxApiException(
        'This request conflicts with an earlier action. Refresh your account.');
    }
    if (status == 404) {
      throw const QynxApiException(
        'This item was not found in your available blocks.');
    }
    if (status == 429 && body.contains('BLOCK_RATE_LIMIT')) {
      throw const QynxApiException('Personal question limit reached for the last 24 hours.');
    }
    if (status == 429) {
      throw const QynxApiException(
        'Too many requests at once. Wait a moment, then retry.');
    }
    if (status != 200 && status != 201) {
      throw const QynxApiException('The MedFlux service is unavailable.');
    }
    try {
      final data = jsonDecode(body);
      if (data is Map<String, dynamic>) return data;
    } on FormatException {
      // Ignore upstream details: they can contain sensitive diagnostics.
    }
    throw const QynxApiException('The MedFlux service returned invalid data.');
  }
}

class QynxApiException implements Exception {
  const QynxApiException(this.message,{this.retryable=false,this.sessionEnded=false,this.code});
  final String message;
  final String? code;
  final bool retryable;
  final bool sessionEnded;
}


