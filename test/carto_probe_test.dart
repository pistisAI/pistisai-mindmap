import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/src/cartography_3d.dart';

// The demo record's people, in the cube: spread out, and the two who share a claim
// closest. This is the geometry the screenshots show.

void main() {
  test('the demo people graph is spread and the joined pair is closest', () {
    const nodes = [
      CartoNode(id: 'p0', label: 'Dana', weight: 4, kind: 'person'),
      CartoNode(id: 'p1', label: 'Marc', weight: 5, kind: 'person'),
      CartoNode(id: 'p2', label: 'Priya', weight: 4, kind: 'person'),
      CartoNode(id: 'p3', label: 'Yves', weight: 4, kind: 'person'),
      CartoNode(id: 'p4', label: 'Simone', weight: 5, kind: 'person'),
      CartoNode(id: 'p5', label: 'Tiago', weight: 2, kind: 'person'),
      CartoNode(id: 'p6', label: 'Aline', weight: 3, kind: 'person'),
      CartoNode(id: 'p7', label: 'Normand', weight: 2, kind: 'person'),
    ];
    const edges = [
      CartoEdge('p0', 'p3', weight: 2),
      CartoEdge('p1', 'p4', weight: 2),
      CartoEdge('p2', 'p5', weight: 1),
      CartoEdge('p6', 'p7', weight: 1),
    ];
    final p = layoutCartography3(nodes, edges);

    final pts = p.values.toList();
    var maxPair = 0.0;
    for (var i = 0; i < pts.length; i++) {
      for (var j = i + 1; j < pts.length; j++) {
        if (pts[i].distanceTo(pts[j]) > maxPair) maxPair = pts[i].distanceTo(pts[j]);
      }
    }
    expect(maxPair, greaterThan(0.5), reason: 'eight names need the whole cube');

    expect(p['p0']!.distanceTo(p['p3']!), lessThan(p['p0']!.distanceTo(p['p2']!)));
    expect(p['p1']!.distanceTo(p['p4']!), lessThan(p['p1']!.distanceTo(p['p5']!)));
  });
}
