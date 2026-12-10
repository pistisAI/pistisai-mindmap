import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/src/cartography.dart';

void main() {
  test('probe: geometry of the demo graphs', () {
    const people = [
      CartoNode(id: 'p0', label: 'Dana', weight: 2),
      CartoNode(id: 'p1', label: 'Marc', weight: 0),
      CartoNode(id: 'p2', label: 'Priya', weight: 1),
      CartoNode(id: 'p3', label: 'Yves', weight: 2),
    ];
    const peopleEdges = [CartoEdge('p0', 'p3', weight: 1)];
    final sections = [
      for (var i = 0; i < 11; i++) CartoNode(id: 's$i', label: 'S$i', weight: (i % 5).toDouble()),
    ];
    const sectionEdges = [CartoEdge('s1', 's5', weight: 1)];

    for (final (name, nds, eds) in [
      ('people', people, peopleEdges),
      ('sections', sections, sectionEdges),
    ]) {
      final p = layoutCartography(nds, eds);
      double minPair = 1, maxPair = 0;
      final pts = p.values.toList();
      for (var i = 0; i < pts.length; i++) {
        for (var j = i + 1; j < pts.length; j++) {
          final d = (pts[i] - pts[j]).distance;
          if (d < minPair) minPair = d;
          if (d > maxPair) maxPair = d;
        }
      }
      final xs = pts.map((e) => e.dx).toList()..sort();
      final ys = pts.map((e) => e.dy).toList()..sort();
      // ignore: avoid_print
      print('$name: n=${pts.length} minPair=${minPair.toStringAsFixed(3)} '
          'maxPair=${maxPair.toStringAsFixed(3)} '
          'spanX=${(xs.last - xs.first).toStringAsFixed(3)} '
          'spanY=${(ys.last - ys.first).toStringAsFixed(3)}');
    }
  });
}
