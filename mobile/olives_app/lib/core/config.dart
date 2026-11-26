/// Change this to your machine's IP when running on a real phone.
/// Android emulator → 10.0.2.2, iOS simulator / web → localhost.
class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://10.0.2.2:5080',
  );

  /// How often the driver app sends its GPS position while a trip is running.
  static const Duration gpsInterval = Duration(seconds: 60);
}
