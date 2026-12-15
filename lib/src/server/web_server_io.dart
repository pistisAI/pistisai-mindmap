import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../record_path_io.dart';

/// Serves the app's own Flutter web build, and the record it draws, on the local
/// network. Off by default; every start mints a fresh token, so a URL that was
/// shared yesterday is dead after a restart.
///
/// Requests must arrive under `/s/<token>/`; anything else is a 404. Only
/// private (RFC1918 / link-local / loopback) source addresses are answered, and
/// the server is read-only: `graph.json` and `sources.json` are served, nothing
/// is ever written.
class LocalWebServer {
  static const int defaultPort = 8787;

  HttpServer? _server;
  String? _token;
  int _port = defaultPort;
  Directory? _webRoot;
  Directory? _dataDir;
  final List<String> _urls = [];

  bool get running => _server != null;
  int get port => _server?.port ?? _port;
  List<String> get urls => List.unmodifiable(_urls);

  /// The path token for this run; null when stopped. Every URL carries it.
  String? get token => _token;

  Future<void> start({
    int? port,
    Directory? webRoot,
    Directory? dataDir,
    InternetAddress? host,
  }) async {
    if (_server != null) return;
    final requested = port ?? (await settings())['port'] as int? ?? defaultPort;
    final resolvedWebRoot = webRoot ?? await _resolveWebRoot();
    if (resolvedWebRoot == null) {
      throw StateError(
        'No web build found. Build it with `flutter build web --release --base-href /` '
        'or ship a `webapp/` folder beside the executable.',
      );
    }
    _webRoot = resolvedWebRoot;
    _dataDir = dataDir ?? recordDirectory() ?? Directory.current;
    if (_webRoot!.absolute.path == _dataDir!.absolute.path) {
      throw StateError(
        'The record folder is not a web root: build the web app into its own directory '
        '(`build/web`) and serve that beside the record, never the record folder itself.',
      );
    }
    _token = _mintToken();

    Object? lastError;
    for (var candidate = requested; candidate <= requested + 20; candidate++) {
      try {
        _server = await HttpServer.bind(host ?? InternetAddress.anyIPv4, candidate, shared: false);
        _port = candidate;
        lastError = null;
        break;
      } on SocketException catch (e) {
        lastError = e;
      }
    }
    if (_server == null) {
      throw StateError('Could not bind a port in $requested-${requested + 20}: $lastError');
    }
    _urls
      ..clear()
      ..addAll(await _shareUrls(_server!.port));
    _server!.listen(_handle, onError: (Object _) {});
    stdout.writeln('Mindmap share: ${_urls.join('  ')}');
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    _token = null;
    _urls.clear();
    await s?.close(force: true);
  }

  // ── settings ───────────────────────────────────────────────────────────────

  static Directory get _configDir {
    final env = Platform.environment;
    if (Platform.isWindows) {
      final base = env['APPDATA'] ?? env['LOCALAPPDATA'] ?? Directory.current.path;
      return Directory('$base${Platform.pathSeparator}pistisai-mindmap');
    }
    if (Platform.isMacOS) {
      final home = env['HOME'] ?? Directory.current.path;
      return Directory('$home/Library/Application Support/pistisai-mindmap');
    }
    final base = env['XDG_CONFIG_HOME'] ??
        '${env['HOME'] ?? Directory.current.path}${Platform.pathSeparator}.config';
    return Directory('$base${Platform.pathSeparator}pistisai-mindmap');
  }

  static File get _configFile =>
      File('${_configDir.path}${Platform.pathSeparator}server.json');

  /// `enabled` is persisted so an explicit choice survives a restart. It is
  /// absent (false) on a fresh install: the server is off by default.
  Future<Map<String, Object?>> settings() async {
    try {
      if (await _configFile.exists()) {
        final j = jsonDecode(await _configFile.readAsString());
        if (j is Map) {
          return {
            'enabled': j['enabled'] == true,
            'port': (j['port'] as num?)?.toInt() ?? defaultPort,
          };
        }
      }
    } catch (_) {}
    return {'enabled': false, 'port': defaultPort};
  }

  Future<void> saveSettings({required bool enabled, required int port}) async {
    await _configDir.create(recursive: true);
    await _configFile.writeAsString(jsonEncode({'enabled': enabled, 'port': port}));
  }

  // ── request handling ───────────────────────────────────────────────────────

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    res.headers.set('x-content-type-options', 'nosniff');
    res.headers.set('referrer-policy', 'no-referrer');
    try {
      if (!isPrivateAddress(req.connectionInfo?.remoteAddress)) {
        await _text(res, HttpStatus.forbidden, 'This server answers only private addresses.');
        return;
      }
      if (req.method != 'GET' && req.method != 'HEAD') {
        res.headers.set('allow', 'GET, HEAD');
        await _text(res, HttpStatus.methodNotAllowed, 'Read-only.');
        return;
      }
      final segs = req.uri.pathSegments;
      final token = _token;
      if (token == null || segs.length < 2 || segs[0] != 's' || segs[1] != token) {
        await _text(res, HttpStatus.notFound, 'Not found.');
        return;
      }
      final rel = segs.skip(2).join('/');
      final head = req.method == 'HEAD';
      switch (rel) {
        case '' || 'index.html':
          final page = await _indexPage();
          if (page == null) {
            await _text(res, HttpStatus.internalServerError, 'No index.html in the web build.');
            return;
          }
          await _bytes(res, page, 'text/html; charset=utf-8', noStore: true, headOnly: head);
          return;
        case 'graph.json':
          await _liveFile(res, 'graph.json', head);
          return;
        case 'sources.json':
          await _liveFile(res, 'sources.json', head);
          return;
        case 'app-version.json':
          final sig = await _dataSignature();
          await _bytes(
            res,
            utf8.encode(jsonEncode({
              'generated': DateTime.now().toIso8601String(),
              'views': {
                'map': {'data_sig': sig, 'ok': true},
                'budget': {'data_sig': sig, 'ok': true},
              },
            })),
            'application/json; charset=utf-8',
            noStore: true,
            headOnly: head,
          );
          return;
      }
      final file = safeJoin(_webRoot!, Uri.decodeComponent(rel));
      final recordTwin = safeJoin(_dataDir!, Uri.decodeComponent(rel));
      if (file == null ||
          (recordTwin != null && await recordTwin.exists()) ||
          !await file.exists() ||
          await FileSystemEntity.isDirectory(file.path)) {
        await _text(res, HttpStatus.notFound, 'Not found.');
        return;
      }
      final isAsset = rel.startsWith('assets/') ||
          rel.startsWith('canvaskit/') ||
          rel.endsWith('.js') ||
          rel.endsWith('.wasm') ||
          rel.endsWith('.json');
      await _bytes(res, await file.readAsBytes(), mimeType(rel),
          noStore: !isAsset, headOnly: head, cacheSeconds: isAsset ? 86400 : null);
    } catch (_) {
      try {
        await _text(res, HttpStatus.internalServerError, 'Server error.');
      } catch (_) {}
    } finally {
      try {
        await res.close();
      } catch (_) {}
    }
  }

  Future<List<int>?> _indexPage() async {
    final f = safeJoin(_webRoot!, 'index.html');
    if (f == null || !await f.exists()) return null;
    final html = await f.readAsString();
    final token = _token!;
    // The bundle is built for `/`; re-root it under this share's token so every
    // asset and graph.json request carries the token and cannot be replayed
    // without it.
    final rooted = html
        .replaceAllMapped(
            RegExp(r'(href|src)="/(?!s/)'), (m) => '${m[1]}="/s/$token/')
        .replaceFirst(RegExp(r'<base href="[^"]*">'), '<base href="/s/$token/">');
    return utf8.encode(rooted);
  }

  Future<void> _liveFile(HttpResponse res, String name, bool head) async {
    final f = File('${_dataDir!.path}${Platform.pathSeparator}$name');
    if (!await f.exists()) {
      await _text(res, HttpStatus.notFound, 'No $name beside the app.');
      return;
    }
    await _bytes(res, await f.readAsBytes(), 'application/json; charset=utf-8',
        noStore: true, headOnly: head);
  }

  Future<String> _dataSignature() async {
    final f = File('${_dataDir!.path}${Platform.pathSeparator}graph.json');
    if (!await f.exists()) return 'missing';
    final st = await f.stat();
    return '${st.size}-${st.modified.millisecondsSinceEpoch}';
  }

  Future<void> _bytes(
    HttpResponse res,
    List<int> body,
    String type, {
    bool noStore = false,
    bool headOnly = false,
    int? cacheSeconds,
  }) async {
    res.headers.set('content-type', type);
    res.headers.set(
      'cache-control',
      noStore ? 'no-store' : 'public, max-age=${cacheSeconds ?? 300}',
    );
    res.contentLength = body.length;
    if (!headOnly) res.add(body);
  }

  Future<void> _text(HttpResponse res, int status, String message) async {
    res.statusCode = status;
    res.headers.set('content-type', 'text/plain; charset=utf-8');
    res.headers.set('cache-control', 'no-store');
    res.write(message);
  }

  Future<List<String>> _shareUrls(int port) async {
    final token = _token!;
    final out = <String>['http://localhost:$port/s/$token/'];
    try {
      for (final iface in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in iface.addresses) {
          if (isPrivateAddress(a) && !a.isLoopback) {
            out.add('http://${a.address}:$port/s/$token/');
          }
        }
      }
    } catch (_) {}
    return out;
  }

  Future<Directory?> _resolveWebRoot() async {
    final sep = Platform.pathSeparator;
    final candidates = <String>[
      ?Platform.environment['PISTISAI_MINDMAP_WEB'],
      '${File(Platform.resolvedExecutable).parent.path}${sep}webapp',
      '${Directory.current.path}${sep}webapp',
      '${Directory.current.path}${sep}build${sep}web',
    ];
    for (final c in candidates) {
      final d = Directory(c);
      if (await d.exists() && await File('${d.path}${sep}index.html').exists()) {
        return d.absolute;
      }
    }
    return null;
  }

  static String _mintToken() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }
}

/// Path safety: no `..`, no absolute paths, and the result must stay inside
/// [root]. Returns the file to serve, or null when the request is refused.
File? safeJoin(Directory root, String rel) {
  if (rel.isEmpty) return null;
  if (rel.startsWith('/') || rel.contains('\\')) return null;
  final parts = rel.split('/').where((p) => p.isNotEmpty && p != '.').toList();
  if (parts.isEmpty || parts.any((p) => p == '..')) return null;
  final full = [root.absolute.path, ...parts].join(Platform.pathSeparator);
  if (!full.startsWith(root.absolute.path)) return null;
  return File(full);
}

/// Loopback, RFC1918, link-local and IPv6 unique-local only.
bool isPrivateAddress(InternetAddress? a) {
  if (a == null) return false;
  if (a.isLoopback) return true;
  final b = a.rawAddress;
  if (a.type == InternetAddressType.IPv4 && b.length == 4) {
    if (b[0] == 10) return true;
    if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return true;
    if (b[0] == 192 && b[1] == 168) return true;
    if (b[0] == 169 && b[1] == 254) return true;
    return false;
  }
  if (b.length == 16) {
    if (b.take(10).every((v) => v == 0) && b[10] == 0xff && b[11] == 0xff) {
      // IPv4-mapped: re-check the last four bytes
      return isPrivateAddress(InternetAddress.fromRawAddress(b.sublist(12)));
    }
    if ((b[0] & 0xfe) == 0xfc) return true; // fc00::/7
    if (b[0] == 0xfe && (b[1] & 0xc0) == 0x80) return true; // fe80::/10
  }
  return false;
}

String mimeType(String path) {
  final p = path.toLowerCase();
  if (p.endsWith('.html')) return 'text/html; charset=utf-8';
  if (p.endsWith('.js')) return 'application/javascript; charset=utf-8';
  if (p.endsWith('.mjs')) return 'application/javascript; charset=utf-8';
  if (p.endsWith('.json')) return 'application/json; charset=utf-8';
  if (p.endsWith('.wasm')) return 'application/wasm';
  if (p.endsWith('.css')) return 'text/css; charset=utf-8';
  if (p.endsWith('.png')) return 'image/png';
  if (p.endsWith('.jpg') || p.endsWith('.jpeg')) return 'image/jpeg';
  if (p.endsWith('.svg')) return 'image/svg+xml';
  if (p.endsWith('.ico')) return 'image/x-icon';
  if (p.endsWith('.ttf') || p.endsWith('.otf')) return 'font/ttf';
  if (p.endsWith('.woff')) return 'font/woff';
  if (p.endsWith('.woff2')) return 'font/woff2';
  if (p.endsWith('.map')) return 'application/json; charset=utf-8';
  return 'application/octet-stream';
}

final LocalWebServer localWebServer = LocalWebServer();
