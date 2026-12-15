import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

import '../build_info.dart';

/// Where the app remembers its first-run answers. Kept beside the app's own config,
/// not inside the record: this is a setting, not a fact about the owner.
String settingsPath() {
  final env = Platform.environment;
  final base = env['XDG_CONFIG_HOME'] ??
      (env['HOME'] != null
          ? '${env['HOME']}${Platform.pathSeparator}.config'
          : Directory.systemTemp.path);
  return [base, 'pistisai-mindmap', 'setup.json']
      .join(Platform.pathSeparator);
}

/// Whether money appears in the map — a grant, not a method.
///
/// How the agent obtains the ledger (a statement export the owner drops in, a
/// scraper on a signed-in browser, an aggregator like Plaid, a hand-kept file)
/// is the agent's business and changes without asking the owner again. The app
/// reads one ledger shape and does not care which hand produced it, so the only
/// question worth asking here is yes or no. Anything else answers "off": an
/// unclear answer is not permission.
const bankChoices = <String>{'off', 'on'};

String normaliseBank(String? value) {
  if (value == 'on' || value == 'true') return 'on';
  // Written by an earlier build that asked how, not whether.
  if (value == 'statements' || value == 'account') return 'on';
  return 'off';
}

class SetupPlan {
  final String recordDir;
  final String harnessDir;
  final bool installSkill;
  final bool rebuildOnOpen;
  final bool serveLan;
  final String bank;
  const SetupPlan({
    required this.recordDir,
    required this.harnessDir,
    required this.installSkill,
    required this.rebuildOnOpen,
    required this.serveLan,
    this.bank = 'off',
  });
}

class SetupResult {
  final bool ok;
  final List<String> done;
  final String? error;
  const SetupResult(this.ok, this.done, {this.error});
}

/// The wizard runs when there is no settings file, and again whenever the app
/// is a different version than the one that was set up: a new build can carry
/// steps the person has never been asked about, and the old answers are not an
/// answer to a question that did not exist. The stored version is the only
/// trace of that, so it is written by [applySetup] and compared here.
bool setupNeeded([String? settingsFile]) {
  final file = File(settingsFile ?? settingsPath());
  if (!file.existsSync()) return true;
  final done = _readSetupVersion(file);
  return done != appVersion;
}

String? _readSetupVersion(File file) {
  try {
    final raw = jsonDecode(file.readAsStringSync());
    if (raw is Map) return raw['setupVersion']?.toString();
  } catch (_) {
    // An unreadable settings file is a settings file this version cannot trust.
  }
  return null;
}

/// The saved answers, or nothing when there is no readable settings file.
///
/// [settingsFile] exists so a caller — and a test — can read the answers that
/// belong to one wizard run without touching the file this machine is using.
Map<String, dynamic> readSettings({String? settingsFile}) {
  try {
    return jsonDecode(File(settingsFile ?? settingsPath()).readAsStringSync())
        as Map<String, dynamic>;
  } catch (_) {
    return <String, dynamic>{};
  }
}

/// Defaults shown by the wizard: the same paths the app and the command-line
/// installer use, so a person who just presses Continue gets a working setup.
SetupPlan defaultPlan() {
  final env = Platform.environment;
  final home = env['HOME'] ?? env['USERPROFILE'] ?? '';
  final record = env['PISTISAI_MINDMAP_DATA'] ??
      [home, '.hermes', 'share', 'map'].join(Platform.pathSeparator);
  final harness = env['HERMES_HOME'] ?? [home, '.hermes'].join(Platform.pathSeparator);
  // A wizard that reopens because the build changed must not ask the same
  // questions from scratch: it starts from what was answered last time.
  final saved = readSettings();
  String pick(String key, String fallback) =>
      saved[key] is String && (saved[key] as String).isNotEmpty
          ? saved[key] as String
          : fallback;
  bool flag(String key, bool fallback) =>
      saved[key] is bool ? saved[key] as bool : fallback;
  return SetupPlan(
    recordDir: pick('record', record),
    harnessDir: pick('harness', harness),
    installSkill: flag('installSkill', true),
    rebuildOnOpen: flag('rebuildOnOpen', true),
    serveLan: flag('serveLan', false),
    bank: normaliseBank(saved['bank'] as String?),
  );
}

/// The files the wizard copies into a harness: the skill the agent reads, and the
/// builders it runs. Bundled from the repository, so the app and the repo agree.
const _assets = <String, String>{
  'skill/pistisai-mindmap/SKILL.md': 'skills/pistisai/pistisai-mindmap/SKILL.md',
  'tool/mindmap-graph.py': 'scripts/mindmap-graph.py',
  'tool/mindmap-sources.py': 'scripts/mindmap-sources.py',
  // The builder resolves its vocabulary beside itself. Without this file an
  // installed builder dies on "no vocabulary", which is a setup that reports
  // success and then cannot build anything.
  'tool/types.default.json': 'scripts/types.default.json',
};

Future<SetupResult> applySetup(SetupPlan plan, {String? settingsFile}) async {
  final done = <String>[];
  try {
    final record = Directory(plan.recordDir)..createSync(recursive: true);
    done.add('record directory: ${record.path}');
    done.add(normaliseBank(plan.bank) == 'on'
        ? 'money: on — the agent supplies the ledger; the app reads it and knows '
            'nothing about how it was obtained'
        : 'money: off — the Budget tab says no bank is connected');

    if (plan.installSkill) {
      final harness = Directory(plan.harnessDir);
      if (!harness.existsSync()) {
        return SetupResult(false, done,
            error: 'The harness directory does not exist: ${plan.harnessDir}');
      }
      for (final entry in _assets.entries) {
        final text = await rootBundle.loadString(entry.key);
        final target = File([plan.harnessDir, entry.value].join(Platform.pathSeparator))
          ..parent.createSync(recursive: true);
        target.writeAsStringSync(text);
        if (target.path.endsWith('.py')) {
          // the harness runs the builder directly
          await Process.run('chmod', ['+x', target.path]);
        }
        done.add('wrote ${target.path}');
      }
    }

    // A record that is already there can be built now, so the first screen is not empty.
    final md = File([plan.recordDir, 'record.md'].join(Platform.pathSeparator));
    if (plan.rebuildOnOpen && md.existsSync()) {
      final script = File([plan.harnessDir, 'scripts', 'mindmap-graph.py'].join(Platform.pathSeparator));
      if (script.existsSync()) {
        final run = await Process.run('python3', [script.path, '--md', md.path]);
        if (run.exitCode == 0) {
          done.add('built the map from record.md');
        } else {
          done.add('could not build the map: ${(run.stderr as String).trim().split('\n').first}');
        }
      } else {
        done.add('no builder installed — ask your agent to build the map');
      }
    }

    final settings = File(settingsFile ?? settingsPath())..parent.createSync(recursive: true);
    settings.writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
      'record': plan.recordDir,
      'harness': plan.harnessDir,
      'installSkill': plan.installSkill,
      'rebuildOnOpen': plan.rebuildOnOpen,
      'serveLan': plan.serveLan,
      'bank': normaliseBank(plan.bank),
      'setupVersion': appVersion,
      'configured_at': DateTime.now().toIso8601String(),
    }));
    done.add('saved settings: ${settings.path}');
    return SetupResult(true, done);
  } catch (e) {
    return SetupResult(false, done, error: '$e');
  }
}
