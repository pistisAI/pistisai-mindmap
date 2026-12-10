import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/main.dart';

// The demo record is the one thing every screenshot and every new reader sees, so its
// contents are asserted rather than assumed.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the demo record loads: people, pairs and transactions', () async {
    final data = await GraphData.load(forceDemo: true);
    expect(data.isDemo, isTrue);
    // Issue #3: the People view now reads persons straight off `nodes[]`
    // (`type == "person"`). The count and names below pin the People view
    // against the demo fixture so the move does not silently drop or rename
    // anyone.
    expect(data.people.length, 8, reason: 'demo fixture lists 8 people');
    final names = data.people.map((p) => p.name).toSet();
    for (final want in [
      'Dana Whitlock', 'Marc Ouellet', 'Priya Raman', 'Yves Bergeron',
      'Simone Bérubé', 'Tiago Ferreira', 'Aline Cyr', 'Normand Prévost',
    ]) {
      expect(names, contains(want),
          reason: 'demo People view must list $want');
    }
    expect(data.people.every((p) => p.role.isNotEmpty), isTrue,
        reason: 'every demo person carries a role');
    expect(data.people.every((p) => p.line > 0), isTrue,
        reason: 'every demo person is bound to a source line');
    expect(data.people.every((p) => p.firstSeen != null && p.lastSeen != null),
        isTrue,
        reason: 'every demo person has first/last-seen dates');
    expect(data.coMentions, isNotEmpty, reason: 'the graph needs lines to draw');
    expect(data.coMentions.map((c) => c.weight).toSet().length, greaterThan(1),
        reason: 'lines of different weights, or thickness says nothing');
    expect(data.tx.length, greaterThan(100), reason: 'the budget needs a real population');
    expect(data.tx.any((t) => t.amt > 0), isTrue);
    expect(data.tx.any((t) => t.amt < 0), isTrue);
  });
}
