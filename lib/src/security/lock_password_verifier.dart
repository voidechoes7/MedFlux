import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

/// Verify without constructing an Auth client: on web even a temporary client
/// joins the primary client's BroadcastChannel and can replace its AAL2 session.
/// The fresh AAL1 token is never persisted, broadcast or returned to the caller.
Future<bool> verifyLockPassword({
  required Uri supabaseUrl, required String publishableKey,
  required String userId, required String email, required String password,
  required String primaryAccessToken, http.Client? httpClient,
}) async {
  if(password.isEmpty||supabaseUrl.scheme!='https')return false;
  final client=httpClient??http.Client();
  String? transientToken;
  try {
    final response=await client.post(
      supabaseUrl.resolve('/auth/v1/token').replace(queryParameters:{'grant_type':'password'}),
      headers:{'apikey':publishableKey,'Content-Type':'application/json'},
      body:jsonEncode({'email':email,'password':password}),
    ).timeout(const Duration(seconds:15));
    if(response.statusCode==400||response.statusCode==401)return false;
    if(response.statusCode!=200)throw StateError('Password verification unavailable');
    final data=jsonDecode(response.body);
    final token=data is Map?data['access_token']:null;
    if(token is! String||token.isEmpty)throw StateError('Invalid verification response');
    // A misconfigured response must never cause revocation of the primary JWT.
    if(token==primaryAccessToken)throw StateError('Verification session is not isolated');
    transientToken=token;
    return data['user'] is Map&&data['user']['id']==userId;
  } finally {
    try {
      if(transientToken!=null){
        final response=await client.post(
          supabaseUrl.resolve('/auth/v1/logout').replace(queryParameters:{'scope':'local'}),
          headers:{'apikey':publishableKey,'Authorization':'Bearer $transientToken'},
        ).timeout(const Duration(seconds:15));
        if(response.statusCode!=200&&response.statusCode!=204&&response.statusCode!=401)
          {throw StateError('Could not close verification session');}
      }
    } finally {if(httpClient==null)client.close();}
  }
}
