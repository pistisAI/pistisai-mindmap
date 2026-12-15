import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/src/build_info.dart';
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

  test('the wizard runs until setup is stored for this version', () {
    expect(setupNeeded(settings), isTrue, reason: 'no settings file');

    File(settings)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('{}');
    expect(setupNeeded(settings), isTrue,
        reason: 'a file without a version is an answer to no known question');

    File(settings).writeAsStringSync('{"setupVersion": "0.0.1-old"}');
    expect(setupNeeded(settings), isTrue,
        reason: 'a build that changed may carry steps this person never saw');

    File(settings).writeAsStringSync('{"setupVersion": "$appVersion"}');
    expect(setupNeeded(settings), isFalse,
        reason: 'set up for the running build: do not ask again');
  });

  test('an older setup version reopens the wizard and keeps the saved choices', () {
    // A new build ships a feature this map was never set up for (money, a new
    // record section). The version is the only trace that the questions changed,
    // so a mismatch means ask again — from the answers already given, not from
    // an empty form.
    File(settings)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({
        'setupVersion': '1.0.0',
        'record': '/old/record',
        'harness': '/old/harness',
        'bank': 'on',
      }));

    expect(appVersion, isNot('1.0.0'), reason: 'the fixture must be an older build');
    expect(setupNeeded(settings), isTrue,
        reason: 'a feature shipped since 1.0.0 was never an answered question');

    final kept = readSettings(settingsFile: settings);
    expect(kept['record'], '/old/record',
        reason: 'reopening setup must not forget where the record lives');
    expect(kept['harness'], '/old/harness',
        reason: 'reopening setup must not forget which harness was chosen');
    expect(kept['bank'], 'on',
        reason: 'a grant already given survives a version bump');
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

  test('bank access is off until the owner grants it', () {
    expect(normaliseBank(null), 'off', reason: 'no answer means no access');
    expect(normaliseBank('plaid'), 'off', reason: 'an unknown answer is not a grant');
    expect(normaliseBank('on'), 'on');
    // The grant is yes/no: how the ledger is obtained is the agent's business.
    for (final legacy in ['statements', 'account']) {
      expect(normaliseBank(legacy), 'on',
          reason: 'a build that asked "how" still means yes when it said $legacy');
    }
  });

  test('a plan that says nothing about money collects none', () {
    // Not defaultPlan(): that reads this machine's settings and would make the
    // test depend on the host's answers. The constructor's own default is the
    // contract — a new plan has no bank until someone passes one.
    const plan = SetupPlan(
      recordDir: '', harnessDir: '', installSkill: true,
      rebuildOnOpen: true, serveLan: false,
    );
    expect(plan.bank, 'off', reason: 'a fresh setup collects no money data');
  });
}
