/// Web target: a browser cannot listen on a socket, so sharing is unavailable.
class LocalWebServer {
  static const int defaultPort = 8787;

  bool get running => false;
  int get port => 0;
  String? get token => null;
  List<String> get urls => const [];

  Future<void> start({int? port}) async =>
      throw UnsupportedError('The local web server runs in the desktop app only.');
  Future<void> stop() async {}

  Future<Map<String, Object?>> settings() async => const {'enabled': false, 'port': 8787};
  Future<void> saveSettings({required bool enabled, required int port}) async {}
}

final LocalWebServer localWebServer = LocalWebServer();
