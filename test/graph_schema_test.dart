import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/main.dart';

// The builder stamps `schema: "pistisai.graph/1"` on every graph so an older
// app and a newer builder never silently disagree. The loader refuses a graph
// whose schema it does not know, naming both versions.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mindmap-schema-');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  /// Build a minimal valid `graph.json` body, then optionally rewrite its
  /// schema. Sections and nodes are bare-minimum so jsonDecode succeeds and
  /// load() reaches the schema check before anything else fails. The body is
  /// padded so it crosses the loader's 200-char sanity threshold (which
  /// catches half-fetched live records) without adding fields load() reads.
  String minimalGraph(String schema) {
    final filler = '"_pad":"${'x' * 240}"';
    return '{"schema":"$schema","generated":"2026-12-10T00:00:00-05:00",'
        '"source":"rec.md","source_sha256":"deadbeef",'
        '"meta":{},$filler,"sections":[],"nodes":[],"edges":[]}';
  }

  test('a graph whose schema the loader knows loads and reports it', () async {
    final path = '${tmp.path}/graph.json';
    File(path).writeAsStringSync(minimalGraph(GraphData.knownSchema));
    final data = await GraphData.load(record: Uri.file(path));
    expect(data.schema, GraphData.knownSchema);
  });

  test('a graph with an unknown schema is refused, naming both versions',
      () async {
    final path = '${tmp.path}/graph.json';
    File(path).writeAsStringSync(minimalGraph('pistisai.graph/99'));
    Object? thrown;
    try {
      await GraphData.load(record: Uri.file(path));
    } catch (e) {
      thrown = e;
    }
    expect(thrown, isA<UnknownGraphSchema>());
    final err = thrown! as UnknownGraphSchema;
    expect(err.found, 'pistisai.graph/99');
    expect(err.expected, GraphData.knownSchema);
    expect(err.toString(), contains('pistisai.graph/99'));
    expect(err.toString(), contains(GraphData.knownSchema));
  });

  test('a graph with no schema field is a legacy record and still loads', () async {
    // Records built before the stamp existed have no `schema` key. Refusing them
    // made every already-built map look like an empty folder; they load, and the
    // data says which era it came from.
    final path = '${tmp.path}/graph.json';
    File(path).writeAsStringSync(
      '{"generated":"2026-12-10T00:00:00-05:00",'
      '"source":"rec.md","source_sha256":"deadbeef",'
      '"meta":{},"_pad":"${'x' * 240}",'
      '"sections":[],"nodes":[],"edges":[]}',
    );
    final data = await GraphData.load(record: Uri.file(path));
    expect(data.schema, isNull, reason: 'a legacy record reports no schema');
    expect(data.sections, isEmpty, reason: 'the legacy record loads and is not refused');
  });
}
