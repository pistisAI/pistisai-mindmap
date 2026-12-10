import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/main.dart';

// The demo record is the one thing every screenshot and every new reader sees, so its
// contents are asserted rather than assumed.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the demo record loads: people, pairs and transactions', () async {
    final data = await GraphData.load(forceDemo: true);
    expect(data.isDemo, isTrue);
    expect(data.people.length, greaterThanOrEqualTo(6));
    expect(data.people.every((p) => p.role.isNotEmpty), isTrue,
        reason: 'every demo person carries a role');
    expect(data.coMentions, isNotEmpty, reason: 'the graph needs lines to draw');
    expect(data.coMentions.map((c) => c.weight).toSet().length, greaterThan(1),
        reason: 'lines of different weights, or thickness says nothing');
    expect(data.tx.length, greaterThan(100), reason: 'the budget needs a real population');
    expect(data.tx.any((t) => t.amt > 0), isTrue);
    expect(data.tx.any((t) => t.amt < 0), isTrue);
  });
}
