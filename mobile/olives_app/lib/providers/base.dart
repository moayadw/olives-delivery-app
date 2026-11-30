import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Shared loading / error handling for every screen controller.
/// Screens are StatelessWidgets, so all state (including "is loading") lives here.
mixin AsyncState on ChangeNotifier {
  bool _busy = false;
  String? _error;
  bool _disposed = false;

  bool get busy => _busy;
  String? get error => _error;

  /// Runs [task], shows a spinner while it runs, and stores the error message if it fails.
  /// Returns true on success.
  Future<bool> run(Future<void> Function() task) async {
    _busy = true;
    _error = null;
    safeNotify();
    try {
      await task();
      return true;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      return false;
    } finally {
      _busy = false;
      safeNotify();
    }
  }

  void clearError() {
    _error = null;
    safeNotify();
  }

  void safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// In-app "something new arrived" alert (no push notifications yet — works while the app is open).
/// [watch] re-fetches quietly every 30 s; [noteIds] raises [alert] for ids it hasn't seen before
/// (never on the first load) with a short sound + vibration. Call [stopWatching] in dispose.
mixin NewItemsWatch on ChangeNotifier {
  Timer? _watchTimer;
  Set<int>? _seen;
  String? alert;

  void watch(Future<void> Function() refresh, {Duration every = const Duration(seconds: 30)}) =>
      _watchTimer ??= Timer.periodic(every, (_) => refresh());

  void noteIds<T>(List<T> items, int Function(T) idOf, String Function(List<T> fresh) message) {
    final seen = _seen;
    _seen = {...?seen, ...items.map(idOf)};
    if (seen == null) return; // first load: what's already there isn't "new"
    final fresh = items.where((i) => !seen.contains(idOf(i))).toList();
    if (fresh.isEmpty) return;
    alert = message(fresh);
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.vibrate();
  }

  void dismissAlert() {
    alert = null;
    notifyListeners();
  }

  void stopWatching() => _watchTimer?.cancel();
}
