import 'package:flutter/foundation.dart';

/// Local privacy gate; server authorization and owner MFA remain independent.
class AppLockController extends ChangeNotifier {
  String? userId;
  bool ready = false;
  bool enabled = false;
  bool locked = false;
  int generation = 0;

  int beginAccount(String? id) {
    generation++;
    userId = id;
    ready = id == null;
    enabled = false;
    locked = id != null; // Fail closed while reading secure preferences.
    notifyListeners();
    return generation;
  }

  void loaded(int ticket, bool autoLock) {
    if (ticket != generation) return;
    ready = true;
    enabled = autoLock;
    locked = autoLock;
    notifyListeners();
  }

  void lock() {
    if (userId == null) return;
    locked = true;
    notifyListeners();
  }

  void background() { if (enabled) lock(); }
  void unlock(int ticket) {
    if (ticket != generation || !ready) return;
    locked = false;
    notifyListeners();
  }

  void configure(bool value) {
    enabled = value;
    notifyListeners();
  }
}
