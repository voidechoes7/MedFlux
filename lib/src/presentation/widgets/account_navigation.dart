import 'package:flutter/material.dart';

/// Session changes must remove private routes even when an active exam blocks
/// ordinary back navigation. popUntil would repeatedly hit that PopScope.
void replacePrivateAccountRoutes(BuildContext context,Widget accountGate) {
  final navigator=Navigator.of(context);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if(navigator.mounted) {
      navigator.pushAndRemoveUntil<void>(MaterialPageRoute<void>(
        builder:(_)=>accountGate),(_)=>false);
    }
  });
  // Auth callbacks can arrive while the scheduler is idle. A queued
  // post-frame callback alone does not request the frame that must run it.
  WidgetsBinding.instance.ensureVisualUpdate();
}
