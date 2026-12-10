import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/src/cartography_3d.dart';

// The drawing's shape is a claim about the record, so it gets tested like one: the cube
// must be filled, joined nodes must sit nearer than unjoined ones, and the camera must
// put the middle of the cube in the middle of the canvas.

void main() {
  const nodes = [
    CartoNode(id: 'p0', label: 'Dana', weight: 2, kind: 'person'),
    CartoNode(id: 'p1', label: 'Marc', weight: 0, kind: 'person'),
    CartoNode(id: 'p2', label: 'Priya', weight: 1, kind: 'person'),
    CartoNode(id: 'p3', label: 'Yves', weight: 2, kind: 'person'),
  ];
  const edges = [CartoEdge('p0', 'p3', weight: 1)];

  test('the same record always produces the same cube', () {
    final a = layoutCartography3(nodes, edges);
    final b = layoutCartography3(nodes, edges);
    expect(a, b);
  });

  test('every node lands inside the cube', () {
    final p = layoutCartography3(nodes, edges);
    expect(p.keys.toSet(), {'p0', 'p1', 'p2', 'p3'});
    for (final at in p.values) {
      expect(at.x, inInclusiveRange(-0.5, 0.5));
      expect(at.y, inInclusiveRange(-0.5, 0.5));
      expect(at.z, inInclusiveRange(-0.5, 0.5));
    }
  });

  test('the cube is used, not just a corner of it', () {
    final p = layoutCartography3(nodes, edges);
    final pts = p.values.toList();
    var maxPair = 0.0;
    for (var i = 0; i < pts.length; i++) {
      for (var j = i + 1; j < pts.length; j++) {
        if (pts[i].distanceTo(pts[j]) > maxPair) maxPair = pts[i].distanceTo(pts[j]);
      }
    }
    expect(maxPair, greaterThan(0.45), reason: 'the shape needs room to read');
  });

  test('two people named in one claim sit nearer than two who are not', () {
    final p = layoutCartography3(nodes, edges);
    expect(p['p0']!.distanceTo(p['p3']!), lessThan(p['p0']!.distanceTo(p['p2']!)));
  });

  test('one node sits at the origin', () {
    final p = layoutCartography3([nodes.first], const []);
    expect(p['p0'], const CartoPoint(0, 0, 0));
  });

  test('the camera puts the origin in the middle and nearer is bigger', () {
    const size = Size(800, 600);
    final centre = projectPoint(const CartoPoint(0, 0, 0),
        yaw: 0.4, pitch: 0.3, size: size);
    expect(centre.dx, closeTo(400, 0.5));
    expect(centre.dy, closeTo(300, 0.5));

    // the same sideways offset projects larger when it is nearer the camera
    const nearPoint = CartoPoint(0.3, 0, -0.4);
    const farPoint = CartoPoint(0.3, 0, 0.4);
    final near = projectPoint(nearPoint, yaw: 0, pitch: 0, size: size);
    final far = projectPoint(farPoint, yaw: 0, pitch: 0, size: size);
    expect(depthOf(nearPoint, yaw: 0, pitch: 0),
        lessThan(depthOf(farPoint, yaw: 0, pitch: 0)));
    expect((near - Offset(400, 300)).distance,
        greaterThan((far - Offset(400, 300)).distance));
  });
}
