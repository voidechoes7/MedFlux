import 'package:flutter/material.dart';
class WebLockForm extends StatelessWidget {
  const WebLockForm({super.key,required this.email,required this.busy,required this.onUnlock});
  final String email; final bool busy; final Future<void> Function(String) onUnlock;
  @override Widget build(BuildContext context)=>const SizedBox.shrink();
}
bool pageHidden()=>false;
