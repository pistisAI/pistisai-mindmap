import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/src/build_info.dart';

void main() {
  test('the running build reports the version in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final line = pubspec
        .split('\n')
        .firstWhere((l) => l.startsWith('version:'), orElse: () => '');
    final version = line.replaceFirst('version:', '').trim();
    final parts = version.split('+');
    expect(parts.length, 2, reason: 'pubspec version must be X.Y.Z+B, got "$version"');
    expect(appVersion, parts[0],
        reason: 'lib/src/build_info.dart is stale - run tool/sync_version.py');
    expect(appBuild, parts[1],
        reason: 'lib/src/build_info.dart is stale - run tool/sync_version.py');
  });
}
