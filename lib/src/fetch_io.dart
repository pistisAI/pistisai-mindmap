import 'dart:io';

/// Desktop/mobile: read a JSON document over HTTP(S), or from disk.
Future<String?> fetchText(String url) async {
  try {
    final uri = Uri.parse(url);
    if (uri.isScheme('http') || uri.isScheme('https')) {
      final client = HttpClient();
      final req = await client.getUrl(uri);
      final res = await req.close();
      if (res.statusCode != 200) {
        client.close(force: true);
        return null;
      }
      final body = await res.transform(const SystemEncoding().decoder).join();
      client.close(force: true);
      return body;
    }
    final f = File(uri.toFilePath());
    if (!await f.exists()) return null;
    return await f.readAsString();
  } catch (_) {
    return null;
  }
}
