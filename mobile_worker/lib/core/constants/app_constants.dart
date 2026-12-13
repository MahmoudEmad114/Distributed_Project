abstract final class AppConstants {
  static const String appName = 'Mobile Worker';
  static const String defaultCoordinatorPort = '5001';
  static const int maxActivityEntries = 40;

  static const Duration connectionTimeout = Duration(seconds: 10);
  static const Duration heartbeatInterval = Duration(seconds: 1);
  static const Duration idleRequestDelay = Duration(milliseconds: 600);
  static const Duration nextChunkDelay = Duration(milliseconds: 250);
}
