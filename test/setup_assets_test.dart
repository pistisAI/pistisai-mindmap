import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every file the wizard writes is bundled in the app', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final source = File('lib/src/setup/setup_io.dart').readAsStringSync();

    // The map in setup_io is `const _assets = <String, String>{ 'src': 'dst', ... }`.
    final start = source.indexOf('const _assets');
    expect(start, greaterThan(-1), reason: 'the wizard asset table exists');
    final block = source.substring(start, source.indexOf('};', start));
    final used = RegExp(r"'([a-zA-Z0-9_./\-]+)':\s*'")
        .allMatches(block)
        .map((m) => m.group(1)!)
        .toList();

    expect(used, isNotEmpty);
    expect(used, contains('tool/types.default.json'),
        reason: 'the builder needs its vocabulary or it cannot build at all');
    for (final asset in used) {
      expect(pubspec.contains('- $asset'),
          isTrue, reason: '$asset is written by setup but not bundled by pubspec');
      expect(File(asset).existsSync(), isTrue, reason: '$asset must exist in the repo');
    }
  });
}
