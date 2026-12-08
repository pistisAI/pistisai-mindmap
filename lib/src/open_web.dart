// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

/// Web: open a URL in a new tab.
Future<void> openExternal(String url) async {
  html.window.open(url, '_blank');
}
