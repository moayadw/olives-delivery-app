import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../core/config.dart';
import '../repositories/repositories.dart';

class LocationService {
  /// Current GPS position, asking for permission if needed.
  static Future<Position> current() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw Exception('Turn on location (GPS) on the phone.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      throw Exception('Location permission is required for deliveries.');
    }
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
  }
}

/// Live tracking — sends the driver's position every [AppConfig.gpsInterval] while a trip is running.
/// Points that fail to send are kept and sent with the next batch.
class GpsTracker extends ChangeNotifier {
  GpsTracker(this._repo);

  final DriverRepository _repo;
  final List<Map<String, dynamic>> _buffer = [];
  Timer? _timer;

  bool get isTracking => _timer != null;

  void start() {
    if (_timer != null) return;
    _timer = Timer.periodic(AppConfig.gpsInterval, (_) => _tick());
    _tick();
    notifyListeners();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    notifyListeners();
  }

  Future<void> _tick() async {
    try {
      final p = await LocationService.current();
      _buffer.add({
        'latitude': p.latitude,
        'longitude': p.longitude,
        'speedKmh': p.speed * 3.6,
        'recordedAt': DateTime.now().toUtc().toIso8601String(),
      });
      await _repo.sendGps(List.of(_buffer));
      _buffer.clear();
    } catch (_) {
      // Offline or no GPS — keep the points and retry next tick.
      if (_buffer.length > 500) _buffer.removeRange(0, _buffer.length - 500);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
