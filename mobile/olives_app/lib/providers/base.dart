import 'package:flutter/foundation.dart';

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
