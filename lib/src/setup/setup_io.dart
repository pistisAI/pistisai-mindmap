import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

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

class SetupPlan {
  final String recordDir;
  final String harnessDir;
  final bool installSkill;
  final bool rebuildOnOpen;
  final bool serveLan;
  const SetupPlan({
    required this.recordDir,
    required this.harnessDir,
    required this.installSkill,
    required this.rebuildOnOpen,
    required this.serveLan,
  });
}

class SetupResult {
  final bool ok;
  final List<String> done;
  final String? error;
  const SetupResult(this.ok, this.done, {this.error});
}

bool setupNeeded([String? settingsFile]) =>
    !File(settingsFile ?? settingsPath()).existsSync();

Map<String, dynamic> readSettings() {
  try {
    return jsonDecode(File(settingsPath()).readAsStringSync()) as Map<String, dynamic>;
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
  return SetupPlan(
    recordDir: record,
    harnessDir: harness,
    installSkill: true,
    rebuildOnOpen: true,
    serveLan: false,
  );
}

/// The files the wizard copies into a harness: the skill the agent reads, and the
/// builders it runs. Bundled from the repository, so the app and the repo agree.
const _assets = <String, String>{
  'skill/pistisai-mindmap/SKILL.md': 'skills/pistisai/pistisai-mindmap/SKILL.md',
  'tool/mindmap-graph.py': 'scripts/mindmap-graph.py',
  'tool/mindmap-sources.py': 'scripts/mindmap-sources.py',
};

Future<SetupResult> applySetup(SetupPlan plan, {String? settingsFile}) async {
  final done = <String>[];
  try {
    final record = Directory(plan.recordDir)..createSync(recursive: true);
    done.add('record directory: ${record.path}');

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
      'configured_at': DateTime.now().toIso8601String(),
    }));
    done.add('saved settings: ${settings.path}');
    return SetupResult(true, done);
  } catch (e) {
    return SetupResult(false, done, error: '$e');
  }
}
