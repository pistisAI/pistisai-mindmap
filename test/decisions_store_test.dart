import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/src/decisions.dart';

// The desktop DecisionStore reads `decisions.json`, splices a new entry in by
// id, and writes the file back atomically. The web stub does not have a
// file system; this test runs on the desktop so it gets the file store.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mindmap-decisions-store-');
    // The store reads its path from `recordUri('decisions.json')`, which in
    // turn calls `recordDirectory()`. With no `PISTISAI_MINDMAP_DATA` env var
    // and no `~/.hermes/share/map/graph.json`, that lookup returns null on
    // CI machines — the store then reports unsupported rather than writing.
    // To exercise the real writer, we point the env var at a writable dir
    // and stage a `graph.json` so `recordDirectory()` accepts it.
    File('${tmp.path}/graph.json').writeAsStringSync('{}');
    Directory.current = tmp;
  });
  tearDown(() {
    Directory.current = Directory.current;
    tmp.deleteSync(recursive: true);
  });

  test('a fresh save creates decisions.json with the new entry', () async {
    final store = buildDecisionStore();
    final result = await store.save(Decision(
      id: 'p32',
      kind: 'person',
      decision: 'confirmed',
      at: '2026-12-10T00:00:00-05:00',
    ));
    expect(result, isA<DecisionSaved>(),
        reason: 'desktop writes through dart:io and reports DecisionSaved');

    // The store wrote a decisions.json next to graph.json.
    final written = File('${tmp.path}/decisions.json');
    expect(written.existsSync(), isTrue);
    final raw = written.readAsStringSync();
    expect(raw, contains('"id":"p32"'));
    expect(raw, contains('"decision":"confirmed"'));
  });

  test('a second save with the same id replaces the first one', () async {
    final store = buildDecisionStore();
    await store.save(Decision(
        id: 'p32', kind: 'person', decision: 'confirmed',
        at: '2026-12-10T00:00:00-05:00'));
    await store.save(Decision(
        id: 'p32', kind: 'person', decision: 'rejected',
        at: '2026-12-10T00:00:00-05:00'));

    final raw = File('${tmp.path}/decisions.json').readAsStringSync();
    // One entry remains; the second one wins.
    expect(raw.split('"id":"').length - 1, 1,
        reason: 'a single entry with that id');
    expect(raw, contains('"decision":"rejected"'));
    expect(raw, isNot(contains('"decision":"confirmed"')));
  });

  test('a corrupt decisions.json is not overwritten silently', () async {
    File('${tmp.path}/decisions.json')
        .writeAsStringSync('this is not json');
    final store = buildDecisionStore();
    final result = await store.save(Decision(
        id: 'p32', kind: 'person', decision: 'confirmed',
        at: '2026-12-10T00:00:00-05:00'));
    expect(result, isA<DecisionUnsupported>(),
        reason: 'a corrupt decisions file is reported, not overwritten');
    // The file still contains the broken bytes.
    final raw = File('${tmp.path}/decisions.json').readAsStringSync();
    expect(raw, 'this is not json');
  });
}
