import 'dart:async';
import 'package:flutter/foundation.dart';

/// Server-synchronised clock; elapsed time uses a monotonic stopwatch.
class AccessClock extends ChangeNotifier {
  AccessClock({bool ticking=true}) {
    if(ticking) _ticker=Timer.periodic(const Duration(seconds:1),(_)=>notifyListeners());
  }
  Timer? _ticker;
  DateTime _origin=DateTime.now().toUtc();
  final Stopwatch _watch=Stopwatch()..start();
  DateTime get now=>_origin.add(_watch.elapsed);
  void sync(dynamic value) {
    final parsed=DateTime.tryParse('$value');
    if(parsed==null) return;
    _origin=parsed.toUtc();_watch.reset();notifyListeners();
  }
  Duration remaining(dynamic expiry) {
    final date=DateTime.tryParse('$expiry');
    if(date==null) return Duration.zero;
    final duration=date.difference(now);
    return duration.isNegative?Duration.zero:duration;
  }
  @override void dispose(){_ticker?.cancel();_watch.stop();super.dispose();}
}

String accessRemaining(Map user,AccessClock clock) {
  if(user['access']=='owner') return 'Owner · unlimited';
  if(!['trial','paid'].contains(user['access'])) return 'No active access';
  final left=clock.remaining(user['expiresAt']);
  if(left==Duration.zero) return 'Expired · approval needed';
  return '${left.inDays}d ${left.inHours%24}h ${left.inMinutes%60}m ${left.inSeconds%60}s remaining';
}

Map<String,int>? parseOwnerDuration(String amount,String unit) {
  final n=int.tryParse(amount);
  if(n==null||n<1) return null;
  if(unit=='months') return n<=120?{'months':n}:null;
  final scale=switch(unit){'minutes'=>60,'hours'=>3600,'days'=>86400,_=>0};
  if(scale==0||n*scale>316224000) return null;
  return {'seconds':n*scale};
}
