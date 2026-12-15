// Serves the web build through the app's own token-gated, read-only server.
//
//   dart run tool/serve_web.dart --web build/web --data ~/.hermes/share/map
//
// The web build and the record directory are two directories: the bundle is
// answered from --web, and from --data only graph.json, sources.json and
// app-version.json. record.md and budget-tx.json are 404 on every path.
import 'dart:io';

import 'package:pistisai_mindmap/src/server/web_server_io.dart';

Future<void> main(List<String> argv) async {
  String? web;
  String? data;
  var port = 8787;
  var host = '127.0.0.1';

  for (var i = 0; i < argv.length; i++) {
    final arg = argv[i];
    String? next() => i + 1 < argv.length ? argv[++i] : null;
    switch (arg) {
      case '--web':
        web = next();
      case '--data':
        data = next();
      case '--port':
        port = int.tryParse(next() ?? '') ?? port;
      case '--host':
        host = next() ?? host;
      case '-h' || '--help':
        stdout.writeln('dart run tool/serve_web.dart '
            '[--web build/web] [--data <recordDir>] [--port 8787] [--host 127.0.0.1]');
        return;
      default:
        stderr.writeln('Unknown argument: $arg');
        exit(64);
    }
  }

  final webRoot = Directory(web ?? 'build/web');
  final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
  final dataDir = Directory(
    data ?? Platform.environment['PISTISAI_MINDMAP_DATA'] ?? '$home/.hermes/share/map',
  );

  final server = LocalWebServer();
  try {
    await server.start(
      port: port,
      webRoot: webRoot,
      dataDir: dataDir,
      host: InternetAddress(host),
    );
  } on StateError catch (e) {
    stderr.writeln(e.message);
    exit(1);
  }
  stdout.writeln('Serving ${webRoot.path} beside ${dataDir.path} — Ctrl-C to stop.');
}
