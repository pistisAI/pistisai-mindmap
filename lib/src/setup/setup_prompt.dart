/// The message setup ends with: what the person sends their agent so the map
/// starts as a conversation about what is already known, not as an empty page.
///
/// It is deliberately free of anything the person has to fill in beyond the
/// two paths: the agent already holds the memory, the stages, the order and the
/// honesty rules, so the first message is a task, not a questionnaire.
String setupPrompt({
  required String recordDir,
  required String harnessDir,
  required bool money,
}) {
  final builder = '$harnessDir/scripts/mindmap-graph.py';
  final record = '$recordDir/record.md';
  return '''Set up my mindmap with me.
The record folder is $recordDir and the skill and builder are installed in $harnessDir.
${money ? 'Money is on: read my bank ledger if one exists and say what date it reaches.' : 'Money is off: draw no money and do not ask for bank access.'}

Read what you already hold about me — memory, notes, mail, bank — and draft the first version of the map. Then talk to me about it; do not just build.
1. Start with the sections the map draws: the person, the people around them, what binds them (legal, money, work, health), what I can see, and what is still unknown.
2. Every line carries its source and date. Anything you inferred, or that comes only from memory, is proposed — never stated.
3. Ask me one thing at a time: what is wrong, what is missing, what should not be there. Wait for my answer before the next.
4. Write my answers back into $record, then build: python3 $builder --md $record
5. Keep it honest: no invented figures, no guessed dates, a missing value stays blank.
''';
}
