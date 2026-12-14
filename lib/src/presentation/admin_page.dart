import 'package:qynx_qbank/src/presentation/trial_requests_page.dart';
import 'package:qynx_qbank/src/presentation/general_backup_page.dart';
import 'dart:convert';
import 'package:qynx_qbank/src/presentation/app_lock_gate.dart';
import 'dart:async';
import 'package:qynx_qbank/src/presentation/owner_recovery_page.dart';
import 'package:qynx_qbank/src/domain/access_deadline.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qynx_qbank/src/presentation/qynx_design.dart';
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
  int _pendingTrials=0;
  Set<String>? _knownRequests;
  final AccessClock _clock=AccessClock();
  Timer? _refreshTimer;
  bool _visible=true,_loadingUsers=false;
  int _usersEpoch=0;
  int _visibilityEpoch = 0;
  late final String? _initialAccount;

  bool _current(int ticket) => mounted && _visible &&
      ticket == _visibilityEpoch && _initialAccount != null &&
      Supabase.instance.client.auth.currentUser?.id == _initialAccount;

  bool _canConfirm(int ticket) =>
      _current(ticket) && _mfaReady && _sessionHasAal2();
  late final _api = QynxApi(Supabase.instance.client);
  bool _busy = false;
  String? _message;
  bool _mfaReady = false;
  bool _pendingEnrollment=false;
  bool _mfaChecked = false;
  String? _factorId;
  String? _enrollmentSecret;
  final _totp = TextEditingController();

  @override
  void initState() {
    super.initState();
    _initialAccount = Supabase.instance.client.auth.currentUser?.id;
    WidgetsBinding.instance.addObserver(this);
    _checkMfa();
    _refreshTimer=Timer.periodic(const Duration(seconds:15),(_){if(_visible&&_mfaReady&&!_busy) unawaited(_loadUsers(silent:true));});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible=state==AppLifecycleState.resumed;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden || state == AppLifecycleState.detached) {
      _visibilityEpoch++;
      _usersEpoch++;
      _loadingUsers = false;
      _totp.clear();
      if (mounted) {
        setState(() { _enrollmentSecret=null; _users=[]; _mfaReady=false; _mfaChecked=false;
          _search=''; _offset=0; _total=0; _pendingTrials=0; _knownRequests=null;
          _message=null; _busy=false; });
      }
    } else if(state==AppLifecycleState.resumed) {
      _checkMfa();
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
    final ticket = _visibilityEpoch;
    if (!_current(ticket)) return;
    try {
      if (_sessionHasAal2()) {
        if (_current(ticket)) {
          setState(() { _mfaReady = true; _mfaChecked = true; });
          await _loadUsers();
        }
        return;
      }
      final factors = await Supabase.instance.client.auth.mfa.listFactors();
      final dynamic result = factors;
      final List<dynamic> totp = result.totp as List<dynamic>;
      if (_current(ticket)) {
        setState(() {
          _factorId = totp.isEmpty ? null : totp.first.id as String;
          _mfaChecked = true;
        });
      }
    } catch (_) {
      if (_current(ticket)) {
        setState(() {
          _mfaChecked = true;
          _message = 'Could not check owner MFA. Retry after signing in.';
        });
      }
    }
  }

  Future<void> _enrollMfa() async {
    final ticket = _visibilityEpoch;
    if (!_current(ticket)) return;
    setState(() { _busy = true; _message = null; });
    try {
      final dynamic result = await Supabase.instance.client.auth.mfa.enroll(
        factorType: FactorType.totp);
      if (_current(ticket)) {
        setState(() {
          _pendingEnrollment=true;
          _factorId = result.id as String;
          _enrollmentSecret = result.totp.secret as String;
        });
      }
    } catch (_) {
      if (_current(ticket)) {
        setState(() => _message = 'Could not enroll your authenticator.');
      }
    } finally {
      if (_current(ticket)) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _restartSetup() async {
    final ticket = _visibilityEpoch;
    if (!_current(ticket)) return;
    if(!_pendingEnrollment || _factorId==null) return;
    setState(()=>_busy=true);
    try {
      await Supabase.instance.client.auth.mfa.unenroll(_factorId!);
      if(!_current(ticket)) return;
      setState(() { _factorId=null; _pendingEnrollment=false; _enrollmentSecret=null; });
      await _enrollMfa();
    } catch(_) { if(_current(ticket)) setState(()=>_message='Could not restart setup. Sign in again and retry.'); }
    finally { if(_current(ticket)) setState(()=>_busy=false); }
  }

  Future<void> _verifyMfa() async {
    final ticket = _visibilityEpoch;
    if (!_current(ticket)) return;
    final factor = _factorId;
    if (factor == null || !RegExp(r'^[0-9]{6}$').hasMatch(_totp.text.trim())) {
      setState(() => _message = 'Enter the 6-digit authenticator code.');
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      await Supabase.instance.client.auth.mfa.challengeAndVerify(
        factorId: factor, code: _totp.text.trim());
      if (_current(ticket)) {
        setState(() {
          _enrollmentSecret = null;
          _pendingEnrollment=false;
          _totp.clear();
          _mfaReady = _sessionHasAal2();
          if (!_mfaReady) {
            _message = 'MFA session was not established.';
          }
        });
        if(_mfaReady) await _loadUsers();
      }
    } catch (_) {
      if (_current(ticket)) {
        setState(() => _message = 'Code rejected. Try the current code.');
      }
    } finally {
      if (_current(ticket)) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();_clock.dispose();
    _api.close();
    _totp.dispose();
    super.dispose();
  }

  Future<void> _loadUsers({bool silent=false,bool force=false}) async {
    if((_loadingUsers&&!force)||!mounted||!_visible||!_mfaReady) return;
    final ticket = _visibilityEpoch;
    if (!_canConfirm(ticket)) {
      setState(() { _users=[]; _total=0; _pendingTrials=0; _mfaReady=false; _mfaChecked=false; });
      return;
    }
    final epoch=++_usersEpoch;
    _loadingUsers=true;
    if(!silent) setState(() { _busy=true; _message=null; });
    try {
      final result=await _api.users(search:_search,offset:_offset);
      if (!_canConfirm(ticket) || epoch != _usersEpoch) return;
      final trials=await _api.trialRequests();
      if(!_canConfirm(ticket)||epoch!=_usersEpoch) return;
      _clock.sync(result['serverTime']);
      if(mounted) setState(() { _users=result['users'] as List? ?? []; _total=result['total'] as int? ?? 0; _pendingTrials=(trials['requests'] as List? ?? []).length; });
      final ids=(trials['requests'] as List? ?? []).whereType<Map>().map((r)=>'${r['userId']}').toSet();
      if(_knownRequests!=null&&ids.difference(_knownRequests!).isNotEmpty&&mounted){
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('New trial request. Open Trial requests to review it.')));
      }
      _knownRequests=ids;
    } on QynxApiException catch(e) { if(mounted&&!silent) setState(()=>_message=e.message); }
    catch (_) { if(mounted&&!silent) setState(()=>_message='Could not load users. Refresh to retry.'); }
    finally { if(epoch==_usersEpoch) {_loadingUsers=false;if(mounted&&!silent) setState(()=>_busy=false);} }
  }

  String _date(dynamic value) {
    final date=DateTime.tryParse('$value');
    if(date==null) return 'Not available';
    final d=date.toLocal();
    return '${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')} ${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';
  }

  Future<void> _change(Map user,String action,int months) async {
    final ticket = _visibilityEpoch;
    final granted=['grant','renew'].contains(action);
    final confirmed=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
      title:Text('${granted?'${action=='renew'?'Renew':'Grant'} $months month plan':action=='revoke'?'Revoke study access':action=='suspend'?'Suspend study access':'Resume access'}?'),
      content:Text('${user['email']}\nThis takes effect on all devices and is recorded in the audit log.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('Confirm'))]));
    if(confirmed!=true || !mounted || !_canConfirm(ticket)) return;
    setState(()=>_busy=true);
    try {
      await _api.changeUserAccess(userId:user['userId'] as String,action:action,
        months:granted?months:null,reference:granted?'Manual owner authorization':null);
      if(mounted) await _loadUsers(force:true);
    } on QynxApiException catch(e) { if(mounted) setState(()=>_message=e.message); }
    catch (_) { if(mounted) setState(()=>_message='Could not confirm the change. Refresh before retrying.'); }
    finally { if(mounted) setState(()=>_busy=false); }
  }

  Future<void> _timedAccess(Map user) async {
    final ticket = _visibilityEpoch;
    var amount='30',unit='minutes';String? error;
    final choice=await showDialog<Map<String,int>>(context:context,builder:(dialog)=>StatefulBuilder(builder:(dialog,update)=>AlertDialog(
      title:const Text('Set custom access'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Replaces the current trial or subscription. The new period starts now; unused trial time will not be added.'),
        const SizedBox(height:16),Wrap(spacing:6,runSpacing:6,children:[
          for(final preset in [(1800,'30 min'),(3600,'1 hour'),(86400,'1 day')])
            ActionChip(label:Text(preset.$2),onPressed:()=>Navigator.pop(dialog,{'seconds':preset.$1})),
        ]),const SizedBox(height:12),
        TextFormField(initialValue:amount,keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly],
          onChanged:(v)=>amount=v,decoration:InputDecoration(labelText:'Custom duration',errorText:error)),
        const SizedBox(height:10),DropdownButtonFormField<String>(initialValue:unit,decoration:const InputDecoration(labelText:'Unit'),items:const[
          DropdownMenuItem(value:'minutes',child:Text('Minutes')),DropdownMenuItem(value:'hours',child:Text('Hours')),
          DropdownMenuItem(value:'days',child:Text('Days')),DropdownMenuItem(value:'months',child:Text('Calendar months'))],onChanged:(v)=>update(()=>unit=v??'minutes')),
        const SizedBox(height:10),const Text('From 1 minute to 120 calendar months. Standard 1, 3 and 6 month plans remain available.',style:TextStyle(fontSize:12)),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(dialog),child:const Text('Cancel')),
        FilledButton(onPressed:(){
          final parsed=parseOwnerDuration(amount,unit);
          if(parsed==null) {update(()=>error='Enter a valid duration within the allowed range.');return;}
          Navigator.pop(dialog,parsed);
        },child:const Text('Continue'))])));
    if(choice==null||!mounted||!_canConfirm(ticket)) return;
    final months=choice['months'],seconds=choice['seconds'];
    final description=months!=null?'$months calendar months from now':'${Duration(seconds:seconds!).inMinutes} minutes from now';
    final ok=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(title:const Text('Replace access period?'),
      content:Text('${user['email']}\n$description. This replaces any remaining trial or subscription and is recorded in the audit log.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('Set access'))]));
    if(ok!=true||!mounted||!_canConfirm(ticket)) return;
    setState(()=>_busy=true);
    try {await _api.changeUserAccess(userId:user['userId'] as String,action:'set_custom',months:months,durationSeconds:seconds);if(mounted) await _loadUsers(force:true);}
    on QynxApiException catch(e){if(mounted) setState(()=>_message=e.message);}
    catch(_){if(mounted) setState(()=>_message='Could not set the expiry. Refresh before retrying.');}
    finally{if(mounted) setState(()=>_busy=false);}
  }

  bool _mayBeInactive(Map user) {
    if (user['access'] == 'owner' || user['access'] == 'paid' ||
        user['access'] == 'trial') {
      return false;
    }
    final created = DateTime.tryParse('${user['createdAt']}');
    if (created == null) return false;
    final cutoff = DateTime.now().subtract(const Duration(days: 90));
    return [created, DateTime.tryParse('${user['lastSeen']}'),
      DateTime.tryParse('${user['lastSignIn']}')]
      .whereType<DateTime>().every((date) => !date.isAfter(cutoff));
  }

  Future<void> _deleteInactive(Map user) async {
    if (_busy || !_mfaReady || !_mayBeInactive(user)) return;
    final ticket = _visibilityEpoch;
    var code = '';
    final confirmed = await showDialog<bool>(context: context,
      builder: (dialog) => StatefulBuilder(builder: (context, update) =>
        AlertDialog(
          scrollable: true,
          title: const Text('Permanently delete this account?'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${user['email']}\n\nThis removes sign-in access, study history, '
              'notes, flashcards and MedFlux access records. The server checks for '
              '90 days of inactivity and remaining access before deleting.'),
            TextField(
              autofocus: true, keyboardType: TextInputType.number,
              obscureText: true, enableSuggestions: false, autocorrect: false,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6)],
              decoration: const InputDecoration(labelText: 'Authenticator code'),
              onChanged: (value) => update(() => code = value),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
            FilledButton(onPressed: code.length == 6 ? () => Navigator.pop(dialog, true) : null,
              child: const Text('Delete account')),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted || !_visible || !_mfaReady) return;
    if (!_canConfirm(ticket)) return;
    setState(() { _busy = true; _message = null; });
    try {
      final auth = Supabase.instance.client.auth;
      final factors = await auth.mfa.listFactors();
      if (!_canConfirm(ticket)) return;
      if (factors.totp.isEmpty) {
        throw const QynxApiException('Set up your owner authenticator first.');
      }
      await auth.mfa.challengeAndVerify(factorId: factors.totp.first.id, code: code);
      code = '';
      if (!mounted || !_visible) return;
      if (!_canConfirm(ticket)) return;
      await _api.deleteInactiveUser(user['userId'] as String);
      if (!mounted) return;
      if (_users.length == 1 && _offset >= 50) _offset -= 50;
      await _loadUsers(force: true);
      if (mounted) setState(() => _message = 'Inactive account deleted.');
    } on QynxApiException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } on AuthException {
      if (mounted) setState(() => _message = 'Authenticator verification failed.');
    } catch (_) {
      if (mounted) setState(() => _message = 'Could not confirm deletion. Refresh before retrying.');
    } finally {
      code = '';
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _details(Map user) async {
    final action=await showModalBottomSheet<String>(context:context,isScrollControlled:true,
      builder:(sheet)=>SafeArea(child:FractionallySizedBox(heightFactor:.85,child:ListView(
        padding:const EdgeInsets.all(22),children:[
          Text('${user['email'] ?? 'No email'}',style:Theme.of(sheet).textTheme.titleLarge),
          const SizedBox(height:14),
          Text('Access: ${user['access']}'),
          Text(user['planMonths']==null?'Plan: Custom access':'Plan: ${user['planMonths']} months'),
          AnimatedBuilder(animation:_clock,builder:(context,_) {
            final live=_users.whereType<Map>().where((u)=>u['userId']==user['userId']).firstOrNull??user;
            return Text(accessRemaining(live,_clock),style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.w800));
          }),
          Text('Access expires: ${_date(user['expiresAt'])}'),
          const Divider(height:28),
          Text('Registered: ${_date(user['createdAt'])}'),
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
          FilledButton.icon(onPressed:()=>Navigator.pop(sheet,'recovery:0'),icon:const Icon(Icons.restore_outlined),label:const Text('Study progress & recovery')),
          const SizedBox(height:12),
          if(user['access']!='owner') ...[
            OutlinedButton.icon(onPressed:()=>Navigator.pop(sheet,'invite:0'),icon:const Icon(Icons.key_outlined),label:const Text('Generate personal trial code')),
            const SizedBox(height:12),
            FilledButton.icon(onPressed:()=>Navigator.pop(sheet,'timed:0'),icon:const Icon(Icons.timer_outlined),label:const Text('Set custom access · replace expiry')),
            const SizedBox(height:12),
            const Text('Manual subscription',style:TextStyle(fontWeight:FontWeight.w700)),
            for(final months in [1,3,6]) Padding(padding:const EdgeInsets.only(top:8),
              child:FilledButton(onPressed:()=>Navigator.pop(sheet,'${user['access']=='paid'?'renew':'grant'}:$months'),
                child:Text('${user['access']=='paid'?'Renew for':'Grant'} $months ${months==1?'month':'months'}'))),
            const SizedBox(height:12),
            if(user['access']=='suspended') OutlinedButton(onPressed:()=>Navigator.pop(sheet,'resume:0'),child:const Text('Resume access')),
            if(['paid','trial'].contains(user['access'])) OutlinedButton(onPressed:()=>Navigator.pop(sheet,'suspend:0'),child:const Text('Suspend access')),
            OutlinedButton(onPressed:()=>Navigator.pop(sheet,'revoke:0'),child:const Text('Revoke study access')),
            if (_mayBeInactive(user)) TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Theme.of(sheet).colorScheme.error),
              onPressed: () => Navigator.pop(sheet, 'delete:0'),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete inactive account'),
            ),
          ],
        ]))));
    if(action!=null && mounted) {
      if (action == 'delete:0') {
        await _deleteInactive(user);
      } else if(action=='recovery:0') {
        await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>OwnerRecoveryPage(api:_api,userId:user['userId'] as String,label:'${user['email']}')));
      } else if(action=='invite:0') { await issueTrialCode(context,_api,user['userId'] as String,'${user['email']}'); } else if(action=='timed:0') { await _timedAccess(user); } else { final parts=action.split(':'); await _change(user,parts[0],int.parse(parts[1])); }
    }
  }

  @override
  Widget build(BuildContext context) {
    final gate = AppLockScope.maybeOf(context);
    if (!_current(_visibilityEpoch)) {
      return const Scaffold(body: Center(child: Text('Owner workspace hidden')));
    }
    final visible=_users.where((u)=>u is Map && (_filter=='all'||u['access']==_filter));
    return Scaffold(appBar:AppBar(title:const Text('Users · Owner workspace'),actions:[
      if (gate != null) IconButton(tooltip: 'Lock MedFlux', onPressed: gate.lock,
          icon: const Icon(Icons.lock_outline)),
      if(_mfaReady) IconButton(tooltip:'Refresh users',onPressed:_busy?null:_loadUsers,icon:const Icon(Icons.refresh))]),
      body:SafeArea(child:ListView(padding:const EdgeInsets.all(20),children:[
        if(!_mfaReady) ...[
          QynxPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Icon(Icons.admin_panel_settings_outlined,size:36,color:Theme.of(context).colorScheme.primary),
            const SizedBox(height:14),Text('Protect your owner workspace',style:Theme.of(context).textTheme.titleLarge),
            const SizedBox(height:10),const Text('Only your owner account can open this panel. The authenticator adds a six-digit code before you can view users or change access.'),
            const SizedBox(height:14),const Text('1  Open your authenticator app and add a TOTP account manually.\n\n2  Name it MedFlux Owner and enter the setup key shown below. Save the key privately before leaving this screen.\n\n3  Return here and enter the current six-digit code. Codes change every 30 seconds.'),
            const SizedBox(height:12),const Text('After setup, use the same authenticator whenever owner verification is requested. Student accounts do not need this owner verification. Passwords are never displayed.',style:TextStyle(fontSize:12)),
          ])),const SizedBox(height:16),
          if(!_mfaChecked) const LinearProgressIndicator(),
          if(_mfaChecked && _factorId==null) FilledButton(onPressed:_busy?null:_enrollMfa,child:const Text('Set up authenticator')),
          if(_enrollmentSecret!=null) ...[SelectableText('Setup key: $_enrollmentSecret'),
            TextButton.icon(onPressed:() async {await Clipboard.setData(ClipboardData(text:_enrollmentSecret!));},icon:const Icon(Icons.copy),label:const Text('Copy setup key')),],
          if(_pendingEnrollment && _enrollmentSecret==null) TextButton(onPressed:_busy?null:_restartSetup,child:const Text('Start setup again · key was not saved')),
          if(_factorId!=null) ...[
            TextField(controller:_totp,obscureText:true,autocorrect:false,enableSuggestions:false,keyboardType:TextInputType.number,maxLength:6,inputFormatters:[FilteringTextInputFormatter.digitsOnly],decoration:const InputDecoration(labelText:'6-digit authenticator code')),
            FilledButton(onPressed:_busy?null:_verifyMfa,child:const Text('Verify MFA'))],
        ] else ...[
          FilledButton.icon(onPressed:_busy?null:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>GeneralBackupPage(api:_api))),icon:const Icon(Icons.enhanced_encryption_outlined),label:const Text('Encrypted general backup')),
          OutlinedButton.icon(onPressed:_busy?null:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>OwnerRecoveryPage(api:_api,userId:Supabase.instance.client.auth.currentUser!.id,label:'My owner study account'))),icon:const Icon(Icons.restore_outlined),label:const Text('My study progress & recovery')),
          const SizedBox(height:16),
          Text('$_total registered users',style:Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height:8),
          const Text('New accounts await your approval. Generate a personal trial code; the student’s 72 hours start when they redeem it. Existing access and your owner access remain active.'),
          const SizedBox(height:12),
          FilledButton.icon(onPressed:_busy?null:()async{await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>TrialRequestsPage(api:_api)));if(mounted)await _loadUsers();},icon:const Icon(Icons.notifications_active_outlined),label:Text('Trial requests · $_pendingTrials')),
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
            subtitle:AnimatedBuilder(animation:_clock,builder:(context,_)=>Text('${u['access']} · ${accessRemaining(u,_clock)}')),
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
