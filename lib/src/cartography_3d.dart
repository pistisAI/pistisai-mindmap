import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// A node in the cartography: the thing itself, what it is, and how heavy it is.
class CartoNode {
  final String id;
  final String label;
  final String sub;
  final double weight;
  final String kind;
  const CartoNode({
    required this.id,
    required this.label,
    this.sub = '',
    this.weight = 0,
    this.kind = 'section',
  });
}

/// A line between two nodes, weighted by how many times the record put them together.
class CartoEdge {
  final String a, b;
  final double weight;
  const CartoEdge(this.a, this.b, {this.weight = 1});
}

/// A point in the layout cube, about -0.5..0.5 on each axis.
class CartoPoint {
  final double x, y, z;
  const CartoPoint(this.x, this.y, this.z);
  double distanceTo(CartoPoint o) => math.sqrt(
      math.pow(x - o.x, 2) + math.pow(y - o.y, 2) + math.pow(z - o.z, 2));
  @override
  bool operator ==(Object other) =>
      other is CartoPoint && other.x == x && other.y == y && other.z == z;
  @override
  int get hashCode => Object.hash(x, y, z);
}

Color cartoKindColor(String kind) => switch (kind) {
      'person' => const Color(0xFFE8C36A),
      'agent' => const Color(0xFF4FD1C5),
      _ => const Color(0xFF7FB0F0),
    };

class CartoTheme {
  final Color bg, card, gold, ink, body, faint, muted, line;
  final TextStyle Function(double size, {FontWeight? weight, Color? color}) text;
  const CartoTheme({
    required this.bg,
    required this.card,
    required this.gold,
    required this.ink,
    required this.body,
    required this.faint,
    required this.muted,
    required this.line,
    required this.text,
  });
}

/// Force-directed positions in a cube, deterministic for the same input.
Map<String, CartoPoint> layoutCartography3(
  List<CartoNode> nodes,
  List<CartoEdge> edges, {
  int relax = 10,
}) {
  if (nodes.isEmpty) return {};
  final n = nodes.length;
  if (n == 1) return {nodes.first.id: const CartoPoint(0, 0, 0)};

  // A Fibonacci sphere: even spacing in every direction, no axis to get stuck on.
  // Then linked nodes are pulled toward each other, and the result is rescaled to sit
  // inside the cube. Deterministic, always spread, never piled on a wall — which is
  // what a force simulation kept doing here.
  final pos = <String, CartoPoint>{};
  for (var i = 0; i < n; i++) {
    final t = (i + 0.5) / n;
    final phi = math.acos(1 - 2 * t);
    final theta = math.pi * (1 + math.sqrt(5)) * i;
    pos[nodes[i].id] = CartoPoint(
      0.44 * math.sin(phi) * math.cos(theta),
      0.44 * math.cos(phi),
      0.44 * math.sin(phi) * math.sin(theta),
    );
  }

  CartoPoint lerp(CartoPoint a, CartoPoint b, double f) =>
      CartoPoint(a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f, a.z + (b.z - a.z) * f);

  for (var it = 0; it < relax; it++) {
    final next = Map<String, CartoPoint>.from(pos);
    for (final e in edges) {
      if (!pos.containsKey(e.a) || !pos.containsKey(e.b)) continue;
      final mid = lerp(pos[e.a]!, pos[e.b]!, 0.5);
      final pull = 0.045 + 0.01 * math.min(e.weight, 4);
      next[e.a] = lerp(pos[e.a]!, mid, pull);
      next[e.b] = lerp(pos[e.b]!, mid, pull);
    }
    pos
      ..clear()
      ..addAll(next);
  }

  var maxR = 0.0;
  for (final q in pos.values) {
    final r = math.sqrt(q.x * q.x + q.y * q.y + q.z * q.z);
    if (r > maxR) maxR = r;
  }
  if (maxR > 0) {
    final scale = 0.46 / maxR;
    for (final id in pos.keys.toList()) {
      final q = pos[id]!;
      pos[id] = CartoPoint(q.x * scale, q.y * scale, q.z * scale);
    }
  }
  return pos;
}

/// Perspective projection for a camera orbiting the cube. Exposed so a test can click
/// exactly where the painter drew.
Offset projectPoint(
  CartoPoint p, {
  required double yaw,
  required double pitch,
  required Size size,
  double zoom = 1.0,
  double camera = cartoCamera,
}) {
  final cy = math.cos(yaw), sy = math.sin(yaw);
  final cp = math.cos(pitch), sp = math.sin(pitch);
  final x1 = p.x * cy + p.z * sy;
  final z1 = -p.x * sy + p.z * cy;
  final y2 = p.y * cp - z1 * sp;
  final z2 = p.y * sp + z1 * cp;
  final persp = 1.0 / (z2 + camera);
  final s = size.shortestSide * 0.98 * zoom;
  return Offset(size.width / 2 + x1 * s * persp, size.height / 2 + y2 * s * persp);
}

/// How far the camera sits from the middle of the cube. Closer than the cube is wide,
/// so near and far nodes differ clearly in size — the depth cue that reads fastest.
const double cartoCamera = 1.55;

/// Depth after the camera rotation: larger is further away.
double depthOf(CartoPoint p, {required double yaw, required double pitch}) {
  final cy = math.cos(yaw), sy = math.sin(yaw);
  final cp = math.cos(pitch), sp = math.sin(pitch);
  final z1 = -p.x * sy + p.z * cy;
  return p.y * sp + z1 * cp;
}

/// The nodes and lines as a three-dimensional drawing: drag to orbit, scroll or the
/// buttons to zoom, hover to isolate, click to expand.
class Cartography extends StatefulWidget {
  final List<CartoNode> nodes;
  final List<CartoEdge> edges;
  final CartoTheme theme;
  final String caption;
  final String emptyNote;
  final List<(String, String)> legend;
  final Widget Function(CartoNode node)? inspector;
  final String? initialSelected;
  final void Function(String id) onOpen;

  /// The drawing turns slowly on its own so a still frame still shows it is a solid.
  /// Tests switch it off: a repeating animation never lets a pump settle.
  final bool autoRotate;

  const Cartography({
    super.key,
    required this.nodes,
    required this.edges,
    required this.theme,
    required this.onOpen,
    this.caption = '',
    this.emptyNote = '',
    this.legend = const [],
    this.inspector,
    this.initialSelected,
    this.autoRotate = true,
  });

  @override
  State<Cartography> createState() => _CartographyState();
}

class _CartographyState extends State<Cartography> with SingleTickerProviderStateMixin {
  late Map<String, CartoPoint> _pos;
  late final AnimationController _spin;
  String? _hover;
  String? _selected;
  double _yaw = -0.35;
  double _pitch = 0.32;
  double _zoom = 1.0;
  Offset? _last;

  @override
  void initState() {
    super.initState();
    _pos = layoutCartography3(widget.nodes, widget.edges);
    _selected = widget.initialSelected;
    _spin = AnimationController(vsync: this, duration: const Duration(seconds: 60))
      ..addListener(() => setState(() => _yaw = -0.35 + _spin.value * 2 * math.pi));
    if (widget.autoRotate) _spin.repeat();
  }

  @override
  void didUpdateWidget(Cartography old) {
    super.didUpdateWidget(old);
    if (old.nodes.length != widget.nodes.length || old.edges.length != widget.edges.length) {
      _pos = layoutCartography3(widget.nodes, widget.edges);
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  CartoNode? _node(String? id) =>
      id == null ? null : widget.nodes.where((n) => n.id == id).firstOrNull;

  Offset _screen(String id, Size size) =>
      projectPoint(_pos[id]!, yaw: _yaw, pitch: _pitch, size: size, zoom: _zoom);

  double _radius(double weight, double depth, Size size) {
    final near = (cartoCamera / (depth + cartoCamera)).clamp(0.55, 1.7);
    final scale = (size.shortestSide / 620).clamp(0.7, 1.5);
    return (7 + 3.2 * math.sqrt(weight)) * near * scale;
  }

  String? _hit(Offset p, Size size) {
    String? best;
    var bestD = double.infinity;
    for (final n in widget.nodes) {
      final d = (p - _screen(n.id, size)).distance;
      final r = _radius(n.weight, depthOf(_pos[n.id]!, yaw: _yaw, pitch: _pitch), size) + 8;
      if (d <= r && d < bestD) {
        best = n.id;
        bestD = d;
      }
    }
    return best;
  }

  void _zoomBy(double factor) => setState(() => _zoom = (_zoom * factor).clamp(0.55, 2.4));

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    if (widget.nodes.isEmpty) {
      return Center(child: Text(widget.emptyNote, style: t.text(12.5, color: t.muted)));
    }
    final panel = (_selected != null && widget.inspector != null && _node(_selected) != null)
        ? _panel(t)
        : null;
    return Row(children: [
      Expanded(
        child: LayoutBuilder(builder: (context, c) {
          final size = Size(c.maxWidth, c.maxHeight);
          return Stack(children: [
            Positioned.fill(
              child: MouseRegion(
                cursor: _hover == null ? SystemMouseCursors.grab : SystemMouseCursors.click,
                onHover: (e) {
                  final id = _hit(e.localPosition, size);
                  if (id != _hover) setState(() => _hover = id);
                },
                onExit: (_) => setState(() => _hover = null),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => setState(() => _selected = _hit(d.localPosition, size)),
                  onPanStart: (d) => setState(() => _last = d.localPosition),
                  onPanUpdate: (d) {
                    final delta = d.localPosition - (_last ?? d.localPosition);
                    setState(() {
                      _last = d.localPosition;
                      _yaw -= delta.dx * 0.008;
                      _pitch = (_pitch + delta.dy * 0.006).clamp(-1.2, 1.2);
                    });
                  },
                  onPanEnd: (_) => setState(() => _last = null),
                  child: Listener(
                    onPointerSignal: (e) {
                      if (e is PointerScrollEvent) _zoomBy(e.scrollDelta.dy > 0 ? 0.92 : 1.08);
                    },
                    child: CustomPaint(
                      painter: _Carto3Painter(
                        nodes: widget.nodes,
                        edges: widget.edges,
                        pos: _pos,
                        yaw: _yaw,
                        pitch: _pitch,
                        zoom: _zoom,
                        focus: _selected ?? _hover,
                        theme: t,
                      ),
                      size: size,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 18,
              top: 14,
              child: Row(children: [
                Text(widget.caption, style: t.text(11, color: t.faint)),
                if (widget.legend.isNotEmpty) ...[
                  const SizedBox(width: 14),
                  for (final (label, kind) in widget.legend) ...[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: cartoKindColor(kind).withValues(alpha: 0.25),
                        shape: BoxShape.circle,
                        border: Border.all(color: cartoKindColor(kind), width: 1.2),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(label, style: t.text(10, color: t.faint)),
                    const SizedBox(width: 12),
                  ],
                ],
              ]),
            ),
            Positioned(
              right: 12,
              bottom: 12,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _zoomBtn(t, Icons.add, () => _zoomBy(1.15)),
                const SizedBox(height: 4),
                _zoomBtn(t, Icons.remove, () => _zoomBy(0.87)),
                const SizedBox(height: 4),
                _zoomBtn(t, Icons.threed_rotation, () => setState(() {
                  _yaw = -0.35;
                  _pitch = 0.32;
                  _zoom = 1.0;
                })),
              ]),
            ),
            if (_node(_hover) != null && _hover != _selected)
              Positioned(
                left: 18,
                bottom: 16,
                right: 64,
                child: _HoverCard(node: _node(_hover)!, theme: t),
              )
            else
              Positioned(
                left: 18,
                bottom: 16,
                right: 64,
                child: Text('drag to orbit · click a node to expand · scroll to zoom',
                    style: t.text(10, color: t.faint)),
              ),
          ]);
        }),
      ),
      if (panel != null) ...[
        Container(width: 1, color: t.line),
        SizedBox(width: 300, child: panel),
      ],
    ]);
  }

  Widget _panel(CartoTheme t) {
    final node = _node(_selected)!;
    return Container(
      margin: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: cartoKindColor(node.kind).withValues(alpha: 0.55)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const SizedBox(width: 10),
            Expanded(
              child: Text(node.label, style: t.text(13, weight: FontWeight.w600, color: t.ink)),
            ),
            InkWell(
              onTap: () => setState(() => _selected = null),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(Icons.close, size: 13, color: t.faint),
              ),
            ),
          ]),
          widget.inspector!(node),
        ]),
      ),
    );
  }

  Widget _zoomBtn(CartoTheme t, IconData icon, VoidCallback tap) {
    return InkWell(
      onTap: tap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: t.card,
          border: Border.all(color: t.line),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Icon(icon, size: 14, color: t.muted),
      ),
    );
  }
}

class _HoverCard extends StatelessWidget {
  final CartoNode node;
  final CartoTheme theme;
  const _HoverCard({required this.node, required this.theme});

  @override
  Widget build(BuildContext context) {
    final t = theme;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: t.gold.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(node.label, style: t.text(12.5, weight: FontWeight.w600, color: t.ink)),
        if (node.sub.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(node.sub, style: t.text(10.5, color: t.muted)),
        ],
      ]),
    );
  }
}

class _Carto3Painter extends CustomPainter {
  final List<CartoNode> nodes;
  final List<CartoEdge> edges;
  final Map<String, CartoPoint> pos;
  final double yaw, pitch, zoom;
  final String? focus;
  final CartoTheme theme;

  _Carto3Painter({
    required this.nodes,
    required this.edges,
    required this.pos,
    required this.yaw,
    required this.pitch,
    required this.zoom,
    required this.focus,
    required this.theme,
  });

  Offset _at(String id, Size size) =>
      projectPoint(pos[id]!, yaw: yaw, pitch: pitch, size: size, zoom: zoom);

  double _depth(String id) => depthOf(pos[id]!, yaw: yaw, pitch: pitch);

  @override
  void paint(Canvas canvas, Size size) {
    final t = theme;
    final involved = focus == null
        ? null
        : {
            for (final e in edges)
              if (e.a == focus || e.b == focus) ...[e.a, e.b]
          };

    final drawn = [
      for (final e in edges)
        if (pos.containsKey(e.a) && pos.containsKey(e.b)) e
    ]..sort((x, y) => _depth(x.a).compareTo(_depth(y.a)));

    for (final e in drawn) {
      final a = _at(e.a, size), b = _at(e.b, size);
      final dim = involved != null && !(e.a == focus || e.b == focus);
      final depth = (_depth(e.a) + _depth(e.b)) / 2;
      final near = (cartoCamera / (depth + cartoCamera)).clamp(0.6, 1.6);
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = t.gold.withValues(alpha: (dim ? 0.08 : 0.22 + e.weight * 0.08) * near)
          ..strokeWidth = (0.6 + e.weight * 0.75).clamp(0.6, 3.6) * near
          ..strokeCap = StrokeCap.round,
      );
    }

    final order = [...nodes]..sort((x, y) => _depth(y.id).compareTo(_depth(x.id)));
    for (final nd in order) {
      if (!pos.containsKey(nd.id)) continue;
      final at = _at(nd.id, size);
      final depth = _depth(nd.id);
      final near = (cartoCamera / (depth + cartoCamera)).clamp(0.55, 1.7);
      final colour = cartoKindColor(nd.kind);
      final dim = involved != null && !involved.contains(nd.id);
      final isFocus = nd.id == focus;
      final r = (6.5 + 3.2 * math.sqrt(nd.weight)) *
          near *
          (size.shortestSide / 620).clamp(0.7, 1.5);

      canvas.drawCircle(at, r + 5,
          Paint()..color = colour.withValues(alpha: dim ? 0.03 : (isFocus ? 0.20 : 0.07)));
      final lit = dim ? 0.08 : (0.10 + 0.14 * near / 1.7);
      canvas.drawCircle(at, r, Paint()..color = Color.alphaBlend(colour.withValues(alpha: lit), t.bg));
      canvas.drawCircle(
        at,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isFocus ? 2.0 : 1.1
          ..color = colour.withValues(
              alpha: dim ? 0.3 : (isFocus ? 1 : (0.45 + 0.4 * near / 1.7))),
      );

      if (isFocus || nodes.length <= 14 || depth < -0.05) {
        final label = TextPainter(
          text: TextSpan(
            text: nd.label,
            style: t.text((11 * near).clamp(9.0, 13.0),
                weight: FontWeight.w500, color: dim ? t.faint : t.ink),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: 160);
        final pill = RRect.fromRectAndRadius(
          Rect.fromLTWH(at.dx - label.width / 2 - 4, at.dy + r + 4, label.width + 8,
              label.height + 1),
          const Radius.circular(3),
        );
        canvas.drawRRect(pill, Paint()..color = t.bg.withValues(alpha: 0.72));
        label.paint(canvas, at + Offset(-label.width / 2, r + 5));
      }
    }
  }

  @override
  bool shouldRepaint(_Carto3Painter old) =>
      old.yaw != yaw ||
      old.pitch != pitch ||
      old.zoom != zoom ||
      old.focus != focus ||
      old.pos != pos ||
      old.nodes != nodes;
}
