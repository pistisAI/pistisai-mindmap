import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/src/cartography.dart';

// The drawing's shape is a claim about the record, so it gets tested like one: joined
// nodes must sit nearer than unjoined ones, and nothing may end up outside the frame.

void main() {
  const nodes = [
    CartoNode(id: 'p0', label: 'Dana', weight: 2),
    CartoNode(id: 'p1', label: 'Marc', weight: 0),
    CartoNode(id: 'p2', label: 'Priya', weight: 1),
    CartoNode(id: 'p3', label: 'Yves', weight: 2),
  ];
  const edges = [CartoEdge('p0', 'p3', weight: 1)];

  test('the same record always draws the same map', () {
    final a = layoutCartography(nodes, edges);
    final b = layoutCartography(nodes, edges);
    expect(a, b);
  });

  test('every node lands inside the frame, and the drawing uses the canvas', () {
    final p = layoutCartography(nodes, edges);
    expect(p.keys.toSet(), {'p0', 'p1', 'p2', 'p3'});
    for (final at in p.values) {
      expect(at.dx, inInclusiveRange(0.10, 0.90));
      expect(at.dy, inInclusiveRange(0.10, 0.90));
    }
    final xs = p.values.map((e) => e.dx).toList()..sort();
    final ys = p.values.map((e) => e.dy).toList()..sort();
    expect(xs.last - xs.first, greaterThan(0.30));
    expect(ys.last - ys.first, greaterThan(0.25));
  });

  test('two people named in one claim sit nearer than two who are not', () {
    final p = layoutCartography(nodes, edges);
    final joined = (p['p0']! - p['p3']!).distance;
    final apart = (p['p0']! - p['p2']!).distance;
    expect(joined, lessThan(apart));
  });

  test('one node sits at the centre; no edges still spreads the ring', () {
    expect(layoutCartography([nodes.first], const []), {'p0': const Offset(0.5, 0.5)});
    final ring = layoutCartography(nodes, const []);
    final xs = ring.values.map((e) => e.dx).toList();
    expect(xs.toSet().length, greaterThan(1), reason: 'a ring, not a pile');
  });
}
