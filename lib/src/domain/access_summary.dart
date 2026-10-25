/// Display-only summary. Expiry enforcement remains tied to the server deadline.
String accessSummary(Map account){
  final access=account['access'];
  if(access=='owner') return 'Owner · Unlimited access';
  final prefix=access=='trial'?'Free trial':'Access';
  if(!['paid','trial'].contains(access)) return 'Subscription required';
  final expiry=DateTime.tryParse('${account['expiresAt']}');
  final now=DateTime.tryParse('${account['serverTime']}')??DateTime.now().toUtc();
  if(expiry==null) return access=='trial'?'Free trial active':'Access active';
  final seconds=expiry.difference(now).inSeconds;
  if(seconds<=0) return access=='trial'?'Free trial expired':'Access expired';
  if(seconds>=86400){final days=(seconds/86400).ceil();return '$prefix · $days days left';}
  if(access=='trial') return 'Free trial · Less than 1 day left';
  if(seconds>=3600){final hours=(seconds/3600).ceil();return 'Access · $hours ${hours==1?'hour':'hours'} left';}
  final minutes=(seconds/60).ceil();return 'Access · $minutes ${minutes==1?'minute':'minutes'} left';
}
