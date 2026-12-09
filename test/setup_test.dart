import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/src/setup/setup.dart';

// The first-run wizard configures the skill, not the app: it puts the skill and the
// builders into a harness, creates the record directory, remembers the answers — and
// never writes a record.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late String settings;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mindmap-setup');
    settings = '${tmp.path}/config/setup.json';
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  test('first run is reported until setup has been stored', () {
    expect(setupNeeded(settings), isTrue);
    File(settings)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('{}');
    expect(setupNeeded(settings), isFalse);
  });

  test('setup installs the skill and builders, creates the record dir, writes settings',
      () async {
    final harness = Directory('${tmp.path}/harness')..createSync(recursive: true);
    final record = Directory('${tmp.path}/record');

    final result = await applySetup(
      SetupPlan(
        recordDir: record.path,
        harnessDir: harness.path,
        installSkill: true,
        rebuildOnOpen: true, // no record.md, so no build is attempted
        serveLan: false,
      ),
      settingsFile: settings,
    );

    expect(result.ok, isTrue, reason: result.error ?? '');
    expect(File('${harness.path}/skills/pistisai/pistisai-mindmap/SKILL.md').existsSync(), isTrue);
    expect(File('${harness.path}/scripts/mindmap-graph.py').existsSync(), isTrue);
    expect(File('${harness.path}/scripts/mindmap-sources.py').existsSync(), isTrue);
    expect(record.existsSync(), isTrue);
    expect(record.listSync(), isEmpty, reason: 'setup must never invent a record');

    final saved = jsonDecode(File(settings).readAsStringSync()) as Map<String, dynamic>;
    expect(saved['record'], record.path);
    expect(saved['installSkill'], isTrue);
    expect(saved['serveLan'], isFalse);
    expect(setupNeeded(settings), isFalse);
  });

  test('a harness that does not exist is refused, not created blindly', () async {
    final result = await applySetup(
      SetupPlan(
        recordDir: '${tmp.path}/record',
        harnessDir: '${tmp.path}/nope',
        installSkill: true,
        rebuildOnOpen: false,
        serveLan: false,
      ),
      settingsFile: settings,
    );
    expect(result.ok, isFalse);
    expect(result.error, contains('does not exist'));
    expect(File(settings).existsSync(), isFalse, reason: 'a failed setup stores nothing');
  });
}
