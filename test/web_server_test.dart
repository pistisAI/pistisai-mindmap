import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/src/server/web_server_io.dart';

void main() {
  group('path safety', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('mm-root'));
    tearDown(() => root.deleteSync(recursive: true));

    test('refuses traversal, absolute paths and empty input', () {
      expect(safeJoin(root, '../etc/passwd'), isNull);
      expect(safeJoin(root, 'assets/../../etc/passwd'), isNull);
      expect(safeJoin(root, '/etc/passwd'), isNull);
      expect(safeJoin(root, r'assets\..\win.ini'), isNull);
      expect(safeJoin(root, ''), isNull);
      expect(safeJoin(root, '.'), isNull);
    });

    test('accepts a nested asset path inside the root', () {
      final f = safeJoin(root, 'assets/assets/main.dart.js');
      expect(f, isNotNull);
      expect(f!.path, startsWith(root.absolute.path));
    });
  });

  group('private addresses', () {
    bool priv(String a) => isPrivateAddress(InternetAddress(a));

    test('accepts loopback, RFC1918 and link-local', () {
      expect(priv('127.0.0.1'), isTrue);
      expect(priv('::1'), isTrue);
      expect(priv('10.1.2.3'), isTrue);
      expect(priv('172.16.0.1'), isTrue);
      expect(priv('172.31.255.254'), isTrue);
      expect(priv('192.168.1.20'), isTrue);
      expect(priv('169.254.10.10'), isTrue);
      expect(priv('fd00::1'), isTrue);
      expect(priv('fe80::1'), isTrue);
    });

    test('refuses public addresses', () {
      expect(priv('8.8.8.8'), isFalse);
      expect(priv('172.32.0.1'), isFalse);
      expect(priv('203.0.113.9'), isFalse);
      expect(priv('2001:4860:4860::8888'), isFalse);
    });
  });

  test('serves only under the token, read-only, and re-roots the bundle', () async {
    final web = Directory.systemTemp.createTempSync('mm-web');
    final data = Directory.systemTemp.createTempSync('mm-data');
    addTearDown(() {
      web.deleteSync(recursive: true);
      data.deleteSync(recursive: true);
    });
    File('${web.path}/index.html').writeAsStringSync(
      '<!doctype html><html><head><base href="/">'
      '<link rel="icon" href="/favicon.png"></head>'
      '<body><script src="flutter_bootstrap.js"></script></body></html>',
    );
    File('${web.path}/flutter_bootstrap.js').writeAsStringSync('console.log(1)');
    File('${data.path}/graph.json').writeAsStringSync(
      '{"generated":"2026-01-01T00:00:00Z","meta":{"title":"T"},"sections":[],'
      '"nodes":[],"edges":[],"budget":{"tx":[]}}',
    );

    final server = LocalWebServer();
    await server.start(port: 0, webRoot: web, dataDir: data);
    addTearDown(server.stop);
    final base = 'http://127.0.0.1:${server.port}';
    final token = server.token!;
    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    Future<(int, String)> get(String path, {String method = 'GET'}) async {
      final req = await client.openUrl(method, Uri.parse('$base$path'));
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      return (res.statusCode, body);
    }

    expect((await get('/')).$1, 404, reason: 'no token, no answer');
    expect((await get('/s/wrong/')).$1, 404);
    expect((await get('/s/$token/nope.js')).$1, 404);

    final (indexStatus, indexBody) = await get('/s/$token/');
    expect(indexStatus, 200);
    expect(indexBody, contains('<base href="/s/$token/">'),
        reason: 'the bundle must load its assets through the token');
    expect(indexBody, contains('href="/s/$token/favicon.png"'),
        reason: 'absolute paths are re-rooted under the token');
    expect(indexBody, contains('src="flutter_bootstrap.js"'),
        reason: 'relative paths resolve through the base href');

    final (graphStatus, graphBody) = await get('/s/$token/graph.json');
    expect(graphStatus, 200);
    expect(jsonDecode(graphBody)['meta']['title'], 'T');

    final (verStatus, verBody) = await get('/s/$token/app-version.json');
    expect(verStatus, 200);
    expect(jsonDecode(verBody)['views']['map']['data_sig'], isNotEmpty);

    expect((await get('/s/$token/%2e%2e%2f%2e%2e%2fetc%2fpasswd')).$1, 404,
        reason: 'encoded traversal is refused');
    expect((await get('/s/$token/', method: 'POST')).$1, 405, reason: 'read-only');

    final headReq = await client.openUrl('HEAD', Uri.parse('$base/s/$token/'));
    final headRes = await headReq.close();
    expect(headRes.statusCode, 200);
    expect(headRes.contentLength, greaterThan(0));
    expect(await headRes.transform(utf8.decoder).join(), isEmpty);
  });

  test('never serves the record files, even when a copy sits in the web root', () async {
    final web = Directory.systemTemp.createTempSync('mm-web');
    final data = Directory.systemTemp.createTempSync('mm-data');
    addTearDown(() {
      web.deleteSync(recursive: true);
      data.deleteSync(recursive: true);
    });
    File('${web.path}/index.html').writeAsStringSync('<base href="/">');
    File('${web.path}/record.md').writeAsStringSync('a copy in the bundle');
    File('${web.path}/budget-tx.json').writeAsStringSync('[]');
    File('${data.path}/record.md').writeAsStringSync('the record');
    File('${data.path}/budget-tx.json').writeAsStringSync('[]');
    File('${data.path}/graph.json').writeAsStringSync('{"generated":"2026-01-01T00:00:00Z"}');

    final server = LocalWebServer();
    await server.start(port: 0, webRoot: web, dataDir: data);
    addTearDown(server.stop);
    final base = 'http://127.0.0.1:${server.port}/s/${server.token}';
    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    Future<int> status(String path) async {
      final req = await client.getUrl(Uri.parse('$base/$path'));
      final res = await req.close();
      await res.drain<void>();
      return res.statusCode;
    }

    expect(await status('record.md'), 404, reason: 'the record is never a bundle asset');
    expect(await status('budget-tx.json'), 404, reason: 'the ledger is never a bundle asset');
    expect(await status('graph.json'), 200);
    expect(await status(''), 200);
  });

  test('refuses to serve the record folder as the web root', () async {
    final dir = Directory.systemTemp.createTempSync('mm-same');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/index.html').writeAsStringSync('<base href="/">');
    File('${dir.path}/record.md').writeAsStringSync('the record');

    final server = LocalWebServer();
    await expectLater(
      server.start(port: 0, webRoot: dir, dataDir: dir),
      throwsStateError,
    );
  });
}
