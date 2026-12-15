/// The message setup ends with: what the person sends their agent so the map
/// starts as a conversation about what is already known, not as an empty page.
///
/// It is deliberately free of anything the person has to fill in beyond the
/// two paths: the agent already holds the memory, the skills, the stages, the
/// order and the honesty rules, so the first message is a task, not a
/// questionnaire.
///
/// [previousVersion] is the version the map was last set up at. When the wizard
/// reopens because a build shipped new steps, the prompt asks for an update of
/// the existing record — not a fresh draft over it.
String setupPrompt({
  required String recordDir,
  required String harnessDir,
  required bool money,
  String? previousVersion,
}) {
  final builder = '$harnessDir/scripts/mindmap-graph.py';
  final record = '$recordDir/record.md';
  final moneyLine = money
      ? 'Money is on: the map draws a money section, and you may read my bank records.'
      : 'Money is off: draw no money and do not ask for bank access.';
  final ledger = money ? ', and the bank ledger' : '';
  final rerun = previousVersion == null
      ? ''
      : '''
This setup has run before, at version $previousVersion, so update the setup and the map from $previousVersion. Check any newly enabled feature — ${money ? 'money and the ledger, or new record sections' : 'new record sections'} — against what the record already holds. A confirmed fact stays confirmed; nothing already in the record is overwritten by a fresh draft.
''';
  return '''Set up my mindmap with me.
The record folder is $recordDir and the skill and builder are installed in $harnessDir.
Load the pistisai-mindmap skill and the personal-records-analysis skill before you start.
$moneyLine
$rerun
1. Lead with the human record — family, health, obligations, work — and read it before anything about money.
2. Take an inventory of your primary sources and their dates first: Hindsight pages and memories, MEMORY.md and USER.md, documents, mail$ledger. Say what each one covers and how far back it reaches.
3. Every line carries its source and date. Anything you inferred, or that comes only from memory, is proposed — never stated.
4. Ask me one thing at a time: what is wrong, what is missing, what should not be there. Wait for my answer before the next.
5. Write my answers back into $record, then build: python3 $builder --md $record
6. Keep it honest: no invented figures, no guessed dates, a missing value stays blank.
''';
}
