import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/src/setup/setup_prompt.dart';

void main() {
  group('setupPrompt', () {
    test('the message carries the two paths, the builder and the honesty rules', () {
      final text =
          setupPrompt(recordDir: '/r/map', harnessDir: '/h/.hermes', money: false);
      expect(text, contains('/r/map'));
      expect(text, contains('/h/.hermes'));
      expect(text, contains('/h/.hermes/scripts/mindmap-graph.py'));
      expect(text, contains('record.md'));
      expect(text, contains('proposed'), reason: 'memory-only claims are proposed');
      expect(text, contains('never stated'),
          reason: 'an inferred line is never promoted to stated fact');
      expect(text, contains('Ask me one thing at a time'));
      expect(text, contains('no invented figures'));
      expect(text, isNot(contains('Plaid')),
          reason: 'the prompt never names a provider the owner did not choose');
    });

    test('the agent is told which skills to load', () {
      final text = setupPrompt(recordDir: '/r', harnessDir: '/h', money: false);
      expect(text, contains('pistisai-mindmap'),
          reason: 'the map skill carries the sections and the builder call');
      expect(text, contains('personal-records-analysis'),
          reason: 'the record skill carries how a life is read and cited');
      expect(text, contains('Load'),
          reason: 'naming a skill without telling the agent to load it is decoration');
    });

    test('the inventory names every primary source and asks for its dates', () {
      final text = setupPrompt(recordDir: '/r', harnessDir: '/h', money: true);
      expect(text, contains('inventory'));
      expect(text, contains('dates'),
          reason: 'a source without a date cannot be weighed against another');
      for (final source in ['Hindsight', 'MEMORY.md', 'USER.md', 'documents', 'mail']) {
        expect(text, contains(source),
            reason: '$source is a primary source this person already holds');
      }
      expect(text, contains('ledger'),
          reason: 'with money on, the ledger is one of the sources inventoried');
    });

    test('money off says so, draws no money and inventories no ledger', () {
      final text = setupPrompt(recordDir: '/r', harnessDir: '/h', money: false);
      expect(text, contains('Money is off'),
          reason: 'money off must not be silently passed over');
      expect(text, isNot(contains('ledger')),
          reason: 'a source the owner refused is not inventoried');
    });

    test('money on comes after the human record, never before it', () {
      final text = setupPrompt(recordDir: '/r', harnessDir: '/h', money: true);
      expect(text, contains('Money is on'));
      expect(text, contains('ledger'));
      final human = text.indexOf('family');
      final money = text.indexOf('ledger');
      expect(human, greaterThan(-1), reason: 'the human record is named as the lead');
      expect(money, greaterThan(human),
          reason: 'family, health, obligations and work are read before the money');
      for (final part in ['family', 'health', 'obligations', 'work']) {
        expect(text, contains(part), reason: 'the human record includes $part');
      }
    });

    test('a first setup says nothing about a previous version', () {
      final text = setupPrompt(recordDir: '/r', harnessDir: '/h', money: false);
      expect(text, isNot(contains('previous version')));
    });

    test('a reopened setup updates from the previous version without overwriting facts',
        () {
      final text = setupPrompt(
        recordDir: '/r',
        harnessDir: '/h',
        money: true,
        previousVersion: '1.0.0',
      );
      expect(text, contains('1.0.0'),
          reason: 'the agent must name the version the map was last set up at');
      expect(text, contains('update'),
          reason: 'a reopened wizard is an update of the map, not a rebuild');
      expect(text, contains('newly enabled'),
          reason: 'a new build enables features this map has never seen');
      expect(text, contains('overwrit'),
          reason: 'the existing record is not replaced by a fresh draft');
      expect(text, contains('confirmed'),
          reason: 'facts the owner already confirmed outrank a new inference');
      expect(text, contains('ledger'),
          reason: 'with money on, the ledger is exactly the kind of new feature to check');
    });

    test('a reopened setup with money off checks new sections, not a ledger', () {
      final text = setupPrompt(
        recordDir: '/r',
        harnessDir: '/h',
        money: false,
        previousVersion: '1.0.0',
      );
      expect(text, contains('new record sections'));
      expect(text, isNot(contains('ledger')),
          reason: 'money is still off: the ledger is not a feature to check');
      expect(text, contains('1.0.0'));
    });
  });
}
