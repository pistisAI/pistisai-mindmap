import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/src/setup/setup_prompt.dart';

void main() {
  test('the setup message carries the two paths and the honesty rules', () {
    final text = setupPrompt(recordDir: '/r/map', harnessDir: '/h/.hermes', money: false);
    expect(text, contains('/r/map'));
    expect(text, contains('/h/.hermes'));
    expect(text, contains('/h/.hermes/scripts/mindmap-graph.py'));
    expect(text, contains('record.md'));
    expect(text, contains('proposed'), reason: 'memory-only claims are proposed, not stated');
    expect(text, contains('Ask me one thing at a time'));
    expect(text, contains('no invented figures'));
    expect(text, contains('Money is off'),
        reason: 'money off must not be silently passed over');
    expect(text, isNot(contains('Plaid')),
        reason: 'the prompt never names a provider the owner did not choose');
  });

  test('money on is stated in the message the agent reads', () {
    final text = setupPrompt(recordDir: '/r', harnessDir: '/h', money: true);
    expect(text, contains('Money is on'));
    expect(text, isNot(contains('Money is off')));
    expect(text, contains('ledger'));
  });
}
