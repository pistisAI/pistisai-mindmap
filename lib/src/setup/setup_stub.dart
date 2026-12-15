/// The first-run setup exists only on a desktop: a browser tab cannot write the
/// skill into a harness. On the web the wizard says so and points at the command.
const bankChoices = <String>{'off', 'on'};

String normaliseBank(String? value) {
  if (value == 'on' || value == 'true') return 'on';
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

bool setupNeeded([String? settingsFile]) => false;

Map<String, dynamic> readSettings({String? settingsFile}) => const {};

SetupPlan defaultPlan() => const SetupPlan(
      recordDir: '',
      harnessDir: '',
      installSkill: true,
      rebuildOnOpen: true,
      serveLan: false,
    );

Future<SetupResult> applySetup(SetupPlan plan, {String? settingsFile}) async => const SetupResult(
      false,
      [],
      error: 'First-run setup writes to this machine, so it runs in the desktop build. '
          'Install the skill with: python3 tool/install.py',
    );
