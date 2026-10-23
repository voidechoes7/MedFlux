import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Owner operations are still checked by the Worker (verified JWT, AAL2,
/// owner ID and active admin row) and committed to an immutable audit trail.
class AdminPage extends StatefulWidget {
  const AdminPage({super.key});
  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> with WidgetsBindingObserver {
  List<dynamic> _users=[];
  String _search='';
  String _filter='all';
  int _offset=0;
  int _total=0;
  bool _trialReady=false;
  late final _api = QynxApi(Supabase.instance.client);
  bool _busy = false;
  String? _message;
  bool _mfaReady = false;
  bool _mfaChecked = false;
  String? _factorId;
  String? _enrollmentSecret;
  final _totp = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkMfa();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _totp.clear();
      if (mounted) {
        setState(() => _enrollmentSecret = null);
      }
    }
  }

  bool _sessionHasAal2() {
    try {
      final token = Supabase.instance.client.auth.currentSession!.accessToken;
      final claims = jsonDecode(utf8.decode(base64Url.decode(
        base64Url.normalize(token.split('.')[1])))) as Map<String, dynamic>;
      return claims['aal'] == 'aal2';
    } catch (_) {
      return false;
    }
  }

  Future<void> _checkMfa() async {
    try {
      if (_sessionHasAal2()) {
        if (mounted) {
          setState(() { _mfaReady = true; _mfaChecked = true; });
          await _loadUsers();
        }
        return;
      }
      final factors = await Supabase.instance.client.auth.mfa.listFactors();
      final dynamic result = factors;
      final List<dynamic> totp = result.totp as List<dynamic>;
      if (mounted) {
        setState(() {
          _factorId = totp.isEmpty ? null : totp.first.id as String;
          _mfaChecked = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _mfaChecked = true;
          _message = 'Could not check owner MFA. Retry after signing in.';
        });
      }
    }
  }

  Future<void> _enrollMfa() async {
    setState(() { _busy = true; _message = null; });
    try {
      final dynamic result = await Supabase.instance.client.auth.mfa.enroll(
        factorType: FactorType.totp);
      if (mounted) {
        setState(() {
          _factorId = result.id as String;
          _enrollmentSecret = result.totp.secret as String;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Could not enroll your authenticator.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _verifyMfa() async {
    final factor = _factorId;
    if (factor == null || !RegExp(r'^[0-9]{6}$').hasMatch(_totp.text.trim())) {
      setState(() => _message = 'Enter the 6-digit authenticator code.');
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      await Supabase.instance.client.auth.mfa.challengeAndVerify(
        factorId: factor, code: _totp.text.trim());
      if (mounted) {
        setState(() {
          _enrollmentSecret = null;
          _totp.clear();
          _mfaReady = _sessionHasAal2();
          if (!_mfaReady) {
            _message = 'MFA session was not established.';
          }
        });
        if(_mfaReady) await _loadUsers();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Code rejected. Try the current code.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _totp.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    setState(() { _busy=true; _message=null; });
    try {
      final result=await _api.users(search:_search,offset:_offset);
      if(mounted) setState(() { _users=result['users'] as List? ?? []; _total=result['total'] as int? ?? 0; _trialReady=result['trialPolicyReady']==true; });
    } on QynxApiException catch(e) { if(mounted) setState(()=>_message=e.message); }
    catch (_) { if(mounted) setState(()=>_message='Could not load users. Refresh to retry.'); }
    finally { if(mounted) setState(()=>_busy=false); }
  }

  String _date(dynamic value) {
    final date=DateTime.tryParse('$value');
    if(date==null) return 'Not available';
    final d=date.toLocal();
    return '${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')} ${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';
  }

  Future<void> _change(Map user,String action,int months) async {
    final granted=['grant','renew'].contains(action);
    final confirmed=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
      title:Text('${granted?'${action=='renew'?'Renew':'Grant'} $months month plan':action=='revoke'?'Revoke study access':action=='suspend'?'Suspend study access':'Resume access'}?'),
      content:Text('${user['email']}\nThis takes effect on all devices and is recorded in the audit log.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('Confirm'))]));
    if(confirmed!=true || !mounted) return;
    setState(()=>_busy=true);
    try {
      await _api.changeUserAccess(userId:user['userId'] as String,action:action,
        months:granted?months:null,reference:granted?'Manual owner authorization':null);
      if(mounted) await _loadUsers();
    } on QynxApiException catch(e) { if(mounted) setState(()=>_message=e.message); }
    catch (_) { if(mounted) setState(()=>_message='Could not confirm the change. Refresh before retrying.'); }
    finally { if(mounted) setState(()=>_busy=false); }
  }

  Future<void> _details(Map user) async {
    final action=await showModalBottomSheet<String>(context:context,isScrollControlled:true,
      builder:(sheet)=>SafeArea(child:FractionallySizedBox(heightFactor:.85,child:ListView(
        padding:const EdgeInsets.all(22),children:[
          Text('${user['email'] ?? 'No email'}',style:Theme.of(sheet).textTheme.titleLarge),
          const SizedBox(height:14),
          Text('Access: ${user['access']}'),
          Text('Plan: ${user['planMonths'] ?? '—'} months'),
          Text('Access expires: ${_date(user['expiresAt'])}'),
          const Divider(height:28),
          Text('Registered: ${_date(user['createdAt'])}'),
          Text('Email confirmed: ${user['confirmed']==true?'Yes':'No'}'),
          Text('Last sign-in: ${_date(user['lastSignIn'])}'),
          Text('Last app activity: ${_date(user['lastSeen'])}'),
          Text('Sign-in sessions: ${user['sessionCount'] ?? 0}'),
          const SizedBox(height:12),
          SelectableText('First app IP: ${user['firstIp'] ?? 'Not recorded'}'),
          Text('First app country: ${user['firstCountry'] ?? 'Not recorded'}'),
          SelectableText('Latest IP: ${user['lastIp'] ?? 'Not recorded'}'),
          Text('Latest app country: ${user['lastCountry'] ?? 'Not recorded'}'),
          const SizedBox(height:8),
          const Text('Network location is approximate and may reflect a VPN. First app visit is recorded from this version onward.',style:TextStyle(fontSize:12)),
          const Divider(height:28),
          if(user['access']!='owner') ...[
            const Text('Manual subscription',style:TextStyle(fontWeight:FontWeight.w700)),
            for(final months in [1,3,6]) Padding(padding:const EdgeInsets.only(top:8),
              child:FilledButton(onPressed:()=>Navigator.pop(sheet,'${user['access']=='paid'?'renew':'grant'}:$months'),
                child:Text('${user['access']=='paid'?'Renew for':'Grant'} $months ${months==1?'month':'months'}'))),
            const SizedBox(height:12),
            if(user['access']=='suspended') OutlinedButton(onPressed:()=>Navigator.pop(sheet,'resume:0'),child:const Text('Resume access')),
            if(['paid','trial'].contains(user['access'])) OutlinedButton(onPressed:()=>Navigator.pop(sheet,'suspend:0'),child:const Text('Suspend access')),
            OutlinedButton(onPressed:()=>Navigator.pop(sheet,'revoke:0'),child:const Text('Revoke study access')),
          ],
        ]))));
    if(action!=null && mounted) {
      final parts=action.split(':'); await _change(user,parts[0],int.parse(parts[1]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible=_users.where((u)=>u is Map && (_filter=='all'||u['access']==_filter));
    return Scaffold(appBar:AppBar(title:const Text('Users · Owner workspace'),actions:[
      if(_mfaReady) IconButton(tooltip:'Refresh users',onPressed:_busy?null:_loadUsers,icon:const Icon(Icons.refresh))]),
      body:SafeArea(child:ListView(padding:const EdgeInsets.all(20),children:[
        if(!_mfaReady) ...[
          const Text('Verify your authenticator to manage users. Passwords are never displayed.'),
          if(!_mfaChecked) const LinearProgressIndicator(),
          if(_mfaChecked && _factorId==null) FilledButton(onPressed:_busy?null:_enrollMfa,child:const Text('Set up authenticator')),
          if(_enrollmentSecret!=null) SelectableText('Add this secret to your authenticator: $_enrollmentSecret'),
          if(_factorId!=null) ...[
            TextField(controller:_totp,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'6-digit authenticator code')),
            FilledButton(onPressed:_busy?null:_verifyMfa,child:const Text('Verify MFA'))],
        ] else ...[
          Text('$_total registered users',style:Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height:8),
          Text(_trialReady?'New accounts receive one three-day trial after their first confirmed sign-in. Paid access is authorized manually. Your owner account has full access.':'Three-day automatic trials are prepared but await activation of the new trial policy. Manual paid plans and owner study access are available.'),
          const SizedBox(height:16),
          TextField(onChanged:(v)=>_search=v,onSubmitted:(_){_offset=0;_loadUsers();},
            decoration:InputDecoration(labelText:'Search by email',prefixIcon:const Icon(Icons.search),
              suffixIcon:IconButton(onPressed:_busy?null:(){_offset=0;_loadUsers();},icon:const Icon(Icons.arrow_forward)))),
          const SizedBox(height:12),
          Wrap(spacing:6,children:[for(final f in ['all','paid','trial','expired','revoked','suspended','free'])
            ChoiceChip(label:Text(f=='paid'?'Active subscription':f=='trial'?'Free trial':f),selected:_filter==f,onSelected:(_)=>setState(()=>_filter=f))]),
          const SizedBox(height:8),
          if(_filter!='all') const Text('Filter applies to this page; use email search or Next for more users.',style:TextStyle(fontSize:12)),
          for(final u in visible) Card(child:ListTile(
            leading:Icon(u['onlineRecently']==true?Icons.circle:Icons.person_outline,
              size:u['onlineRecently']==true?16:24,color:u['onlineRecently']==true?Colors.green:null),
            title:Text('${u['email'] ?? 'No email'}'),
            subtitle:Text('${u['access']} · ${u['onlineRecently']==true?'Active in the last 90 seconds':'Last activity: ${_date(u['lastSeen'])}'}'),
            trailing:const Icon(Icons.chevron_right),onTap:_busy?null:()=>_details(u as Map))),
          if(visible.isEmpty && !_busy) const Padding(padding:EdgeInsets.all(20),child:Text('No users match this page/filter.')),
          Row(children:[TextButton(onPressed:_busy || _offset==0?null:(){_offset=(_offset-50).clamp(0,100000);_loadUsers();},child:const Text('Previous')),
            const Spacer(),Text('${_offset+1}–${(_offset+_users.length).clamp(0,_total)} / $_total'),const Spacer(),
            TextButton(onPressed:_busy || _offset+50>=_total?null:(){_offset+=50;_loadUsers();},child:const Text('Next'))]),
          const Text('Green activity indicators are recent app heartbeats, not a guarantee that a device is currently connected.',style:TextStyle(fontSize:12)),
        ],
        if(_busy) const LinearProgressIndicator(),
        if(_message!=null) Padding(padding:const EdgeInsets.only(top:12),child:Text(_message!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      ])));
  }
}
