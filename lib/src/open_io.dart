import 'dart:io';

/// Desktop: hand the URL to the system opener.
Future<void> openExternal(String url) async {
  try {
    await Process.run('xdg-open', [url]);
  } catch (_) {
    // no opener available; the link stays visible in the UI
  }
}
