// The probe that lived here printed positions while the drawing was being tuned. Its
// invariants now live in `test/cartography_test.dart`, asserted rather than printed:
// determinism, a spread that fills the canvas, and joined nodes sitting nearer than
// unjoined ones. This file was a scratch harness, not a guard, and is kept as a note
// so nothing is silently dropped.
import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/src/cartography.dart';

void main() {
  test('the demo people graph: names spread, the joined pair closest', () {
    const nodes = [
      CartoNode(id: 'p0', label: 'Dana', weight: 2),
      CartoNode(id: 'p1', label: 'Marc', weight: 0),
      CartoNode(id: 'p2', label: 'Priya', weight: 1),
      CartoNode(id: 'p3', label: 'Yves', weight: 2),
    ];
    const edges = [CartoEdge('p0', 'p3', weight: 1)];
    final p = layoutCartography(nodes, edges);

    final xs = p.values.map((e) => e.dx).toList()..sort();
    final ys = p.values.map((e) => e.dy).toList()..sort();
    expect(xs.last - xs.first, greaterThan(0.30), reason: 'the drawing fills the canvas');
    expect(ys.last - ys.first, greaterThan(0.25));

    final joined = (p['p0']! - p['p3']!).distance;
    final apart = (p['p1']! - p['p2']!).distance;
    expect(joined, lessThan(apart));
  });
}
