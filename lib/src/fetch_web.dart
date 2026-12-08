// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

/// Web: read a JSON document next to the app, bypassing the cache.
Future<String?> fetchText(String url) async {
  try {
    final sep = url.contains('?') ? '&' : '?';
    final req = await html.HttpRequest.request(
      '$url${sep}ts=${DateTime.now().millisecondsSinceEpoch}',
      requestHeaders: const {'cache-control': 'no-cache'},
    );
    if (req.status != 200) return null;
    return req.responseText;
  } catch (_) {
    return null;
  }
}
