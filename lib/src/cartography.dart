import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A node in the cartography: the thing itself, what it is, and how heavy it is.
class CartoNode {
  final String id;
  final String label;
  final String sub;
  final double weight;
  /// `person`, `section` or `agent` — the drawing colours by kind, never by guesswork.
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
  final String a;
  final String b;
  final double weight;
  const CartoEdge(this.a, this.b, {this.weight = 1});
}

/// The colour of a kind of node. People, sections and the keeper are drawn differently
/// because they are different things, and the legend uses this same function.
Color cartoKindColor(String kind) => switch (kind) {
      'person' => const Color(0xFFE8C36A),
      'agent' => const Color(0xFF4FD1C5),
      _ => const Color(0xFF7FB0F0),
    };

/// Colours and type, handed in so this file stays free of the app's globals.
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

/// Force-directed positions in the unit square, deterministic for the same input.
///
/// Repulsion between every pair, attraction along every edge, with cooling. Small
/// graphs settle in a few hundred iterations, and nothing depends on random seeds,
/// so the same record always draws the same map.
Map<String, Offset> layoutCartography(
  List<CartoNode> nodes,
  List<CartoEdge> edges, {
  int iterations = 420,
}) {
  if (nodes.isEmpty) return {};
  final n = nodes.length;
  if (n == 1) return {nodes.first.id: const Offset(0.5, 0.5)};

  // Fruchterman–Reingold with gravity, in a unit square: repulsion between every pair,
  // attraction along every line, a weak pull to the middle so a node with no lines stays
  // on the map instead of drifting to a wall, and cooling that ends the layout.
  final pos = <String, Offset>{};
  for (var i = 0; i < n; i++) {
    final a = 2 * math.pi * i / n - math.pi / 2;
    pos[nodes[i].id] = Offset(0.5 + 0.32 * math.cos(a), 0.5 + 0.32 * math.sin(a));
  }
  final ids = [for (final nd in nodes) nd.id];
  final k = math.sqrt(1.0 / n);
  const centre = Offset(0.5, 0.5);
  var temp = 0.11;

  for (var it = 0; it < iterations; it++) {
    final disp = <String, Offset>{for (final id in ids) id: Offset.zero};

    for (var i = 0; i < n; i++) {
      for (var j = i + 1; j < n; j++) {
        final a = ids[i], b = ids[j];
        var d = pos[a]! - pos[b]!;
        var dist = d.distance;
        if (dist < 1e-4) {
          d = const Offset(1e-3, 1e-3) * (i.isEven ? 1 : -1);
          dist = d.distance;
        }
        final f = 0.9 * k * k / dist;
        final u = d / dist;
        disp[a] = disp[a]! + u * f;
        disp[b] = disp[b]! - u * f;
      }
    }

    for (final e in edges) {
      if (!pos.containsKey(e.a) || !pos.containsKey(e.b)) continue;
      final d = pos[e.a]! - pos[e.b]!;
      final dist = d.distance.clamp(1e-3, 4.0);
      final f = 0.35 * dist * dist / k * (0.8 + 0.12 * math.min(e.weight, 4));
      final u = d / dist;
      disp[e.a] = disp[e.a]! - u * f;
      disp[e.b] = disp[e.b]! + u * f;
    }

    for (final id in ids) {
      disp[id] = disp[id]! + (centre - pos[id]!) * 0.10;
    }

    for (final id in ids) {
      final d = disp[id]!;
      final len = d.distance;
      if (len < 1e-6) continue;
      final p = pos[id]! + (d / len) * math.min(len, temp);
      pos[id] = Offset(p.dx.clamp(0.06, 0.94), p.dy.clamp(0.06, 0.94));
    }
    temp = math.max(temp * 0.982, 0.0015);
  }

  // settle the drawing in the middle of the frame, whatever the forces produced
  var minX = 1.0, maxX = 0.0, minY = 1.0, maxY = 0.0;
  for (final pnt in pos.values) {
    minX = math.min(minX, pnt.dx); maxX = math.max(maxX, pnt.dx);
    minY = math.min(minY, pnt.dy); maxY = math.max(maxY, pnt.dy);
  }
  final cx = (minX + maxX) / 2, cy = (minY + maxY) / 2;
  final out = <String, Offset>{};
  for (final entry in pos.entries) {
    out[entry.key] = Offset(
      (0.5 + (entry.value.dx - cx)).clamp(0.10, 0.90),
      (0.5 + (entry.value.dy - cy)).clamp(0.10, 0.90),
    );
  }
  return out;
}

/// The people (or sections) drawn as a map: pan, zoom, drag a node, hover to isolate
/// its lines, click to open. No dependencies; the drawing is one CustomPainter and the
/// gestures are Flutter's own.
class Cartography extends StatefulWidget {
  final List<CartoNode> nodes;
  final List<CartoEdge> edges;
  final CartoTheme theme;
  final String caption;
  final String emptyNote;
  /// Rows of "label · kind" for the corner legend; omitted when empty.
  final List<(String, String)> legend;

  /// Built for the selected node: the details and the things you can do with it.
  /// Clicking a node selects it; this panel is what "expanding a node" means here.
  final Widget Function(CartoNode node)? inspector;

  /// A node to open with, so a link can point at one thing (`?select=p2`).
  final String? initialSelected;
  final void Function(String id) onOpen;
  final String Function(double weight)? weightWord;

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
    this.weightWord,
  });

  @override
  State<Cartography> createState() => _CartographyState();
}

class _CartographyState extends State<Cartography> {
  late Map<String, Offset> _pos;
  final _tc = TransformationController();
  String? _hover;
  String? _selected;
  String? _drag;
  Offset? _dragOffset;
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    _pos = layoutCartography(widget.nodes, widget.edges);
    _selected = widget.initialSelected;
  }

  @override
  void didUpdateWidget(Cartography old) {
    super.didUpdateWidget(old);
    if (old.nodes.length != widget.nodes.length ||
        old.edges.length != widget.edges.length) {
      _pos = layoutCartography(widget.nodes, widget.edges);
    }
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  double _radius(double weight) => 9.0 + 4.0 * math.sqrt(weight);

  /// Screen point (inside the InteractiveViewer child) for a unit position.
  Offset _at(String id, Size size) =>
      Offset(_pos[id]!.dx * size.width, _pos[id]!.dy * size.height);

  String? _hit(Offset p, Size size, {double slack = 10}) {
    String? best;
    var bestD = double.infinity;
    for (final n in widget.nodes) {
      final d = (p - _at(n.id, size)).distance;
      if (d <= _radius(n.weight) + slack && d < bestD) {
        best = n.id;
        bestD = d;
      }
    }
    return best;
  }

  CartoNode? _node(String? id) =>
      id == null ? null : widget.nodes.where((n) => n.id == id).firstOrNull;

  void _zoom(double factor) {
    final focal = Offset(_size.width / 2, _size.height / 2);
    final scenePoint = _tc.toScene(focal);
    final next = _tc.value.clone()..scaleByDouble(factor, factor, 1, 1);
    final after = MatrixUtils.transformPoint(next, scenePoint);
    final t = next.getTranslation();
    next.setTranslationRaw(t.x + (focal.dx - after.dx), t.y + (focal.dy - after.dy), 0);
    _tc.value = next;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    if (widget.nodes.isEmpty) {
      return Center(child: Text(widget.emptyNote, style: t.text(12.5, color: t.muted)));
    }
    return LayoutBuilder(builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      _size = size;
      final hovered = _hover;
      return Stack(children: [
        Positioned.fill(
          child: MouseRegion(
            cursor: _hover == null ? SystemMouseCursors.grab : SystemMouseCursors.click,
            onHover: (e) {
              final id = _hit(_tc.toScene(e.localPosition), size);
              if (id != _hover) setState(() => _hover = id);
            },
            onExit: (_) => setState(() => _hover = null),
            child: InteractiveViewer(
              transformationController: _tc,
              minScale: 0.5,
              maxScale: 4,
              boundaryMargin: const EdgeInsets.all(240),
              panEnabled: _drag == null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  final id = _hit(_tc.toScene(d.localPosition), size);
                  setState(() => _selected = id);
                },
                onPanStart: (d) {
                  final scene = _tc.toScene(d.localPosition);
                  final id = _hit(scene, size);
                  if (id == null) return;
                  setState(() {
                    _drag = id;
                    _dragOffset = scene - _at(id, size);
                  });
                },
                onPanUpdate: (d) {
                  if (_drag == null) return;
                  final scene = _tc.toScene(d.localPosition) - _dragOffset!;
                  setState(() {
                    _pos[_drag!] = Offset(
                      (scene.dx / size.width).clamp(0.02, 0.98),
                      (scene.dy / size.height).clamp(0.02, 0.98),
                    );
                  });
                },
                onPanEnd: (_) => setState(() => _drag = null),
                child: CustomPaint(
                  painter: _CartoPainter(
                    nodes: widget.nodes,
                    edges: widget.edges,
                    pos: _pos,
                    hovered: hovered,
                    selected: _selected,
                    theme: t,
                    radiusOf: _radius,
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
            _zoomBtn(t, Icons.add, () => setState(() => _zoom(1.25))),
            const SizedBox(height: 4),
            _zoomBtn(t, Icons.remove, () => setState(() => _zoom(0.8))),
            const SizedBox(height: 4),
            _zoomBtn(t, Icons.center_focus_strong,
                () => setState(() => _tc.value = Matrix4.identity())),
          ]),
        ),
        if (_selected != null && widget.inspector != null && _node(_selected) != null)
          Positioned(
            right: 12,
            top: 12,
            bottom: 12,
            width: 300,
            child: SingleChildScrollView(
              child: Container(
                decoration: BoxDecoration(
                  color: t.card,
                  border: Border.all(color: cartoKindColor(_node(_selected)!.kind).withValues(alpha: 0.55)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(_node(_selected)!.label,
                          style: t.text(13, weight: FontWeight.w600, color: t.ink)),
                    ),
                    InkWell(
                      onTap: () => setState(() => _selected = null),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(Icons.close, size: 13, color: t.faint),
                      ),
                    ),
                  ]),
                  widget.inspector!(_node(_selected)!),
                ]),
              ),
            ),
          )
        else if (_node(hovered) != null)
          Positioned(
            left: 18,
            bottom: 16,
            right: 64,
            child: _HoverCard(node: _node(hovered)!, theme: t),
          )
        else
          Positioned(
            left: 18,
            bottom: 16,
            right: 64,
            child: Text('drag to move · scroll to zoom · click a node to open',
                style: t.text(10, color: t.faint)),
          ),
      ]);
    });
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

class _CartoPainter extends CustomPainter {
  final List<CartoNode> nodes;
  final List<CartoEdge> edges;
  final Map<String, Offset> pos;
  final String? hovered;
  final String? selected;
  final CartoTheme theme;
  final double Function(double) radiusOf;

  _CartoPainter({
    required this.nodes,
    required this.edges,
    required this.pos,
    required this.hovered,
    required this.selected,
    required this.theme,
    required this.radiusOf,
  });

  Offset _at(String id, Size size) => Offset(pos[id]!.dx * size.width, pos[id]!.dy * size.height);

  Color _kind(String kind) => cartoKindColor(kind);

  @override
  void paint(Canvas canvas, Size size) {
    final t = theme;

    // a dot grid: dead space reads as canvas rather than as emptiness
    final grid = Paint()..color = t.line.withValues(alpha: 0.35);
    for (var x = 0.0; x < size.width; x += 34) {
      for (var y = 0.0; y < size.height; y += 34) {
        canvas.drawCircle(Offset(x, y), 0.7, grid);
      }
    }
    final focus = selected ?? hovered;
    final involved = focus == null
        ? null
        : {
            for (final e in edges)
              if (e.a == focus || e.b == focus) ...[e.a, e.b]
          };

    for (final e in edges) {
      if (!pos.containsKey(e.a) || !pos.containsKey(e.b)) continue;
      final a = _at(e.a, size), b = _at(e.b, size);
      final dim = involved != null && !(e.a == focus || e.b == focus);
      final w = (0.8 + e.weight * 0.9).clamp(0.8, 4.5).toDouble();
      final paint = Paint()
        ..color = t.gold.withValues(alpha: dim ? 0.10 : (0.26 + e.weight * 0.1).clamp(0.26, 0.75))
        ..strokeWidth = dim ? 0.8 : w
        ..strokeCap = StrokeCap.round;

      // a gentle curve, so two lines between similar pairs do not overlap as one
      final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      final n = Offset(-(b.dy - a.dy), b.dx - a.dx);
      final len = n.distance;
      final bow = len < 1e-3 ? Offset.zero : n / len * (16 + e.weight * 2);
      final ctrl = mid + bow;
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, b.dx, b.dy);
      canvas.drawPath(path, paint);
    }

    for (final nd in nodes) {
      if (!pos.containsKey(nd.id)) continue;
      final at = _at(nd.id, size);
      final r = radiusOf(nd.weight);
      final isHover = nd.id == focus;
      final dim = involved != null && !involved.contains(nd.id);

      final colour = _kind(nd.kind);
      final r2 = r + (isHover ? 3 : 0);
      // a soft halo, then the disc, then the ring: the node reads at a glance
      canvas.drawCircle(at, r2 + 6,
          Paint()..color = colour.withValues(alpha: dim ? 0.04 : (isHover ? 0.16 : 0.08)));
      canvas.drawCircle(at, r2,
          Paint()..color = Color.alphaBlend(colour.withValues(alpha: dim ? 0.10 : 0.18), t.card));
      canvas.drawCircle(
        at,
        r2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isHover ? 2.2 : 1.4
          ..color = colour.withValues(alpha: dim ? 0.35 : (isHover ? 1 : 0.9)),
      );

      final label = TextPainter(
        text: TextSpan(
          text: nd.label,
          style: theme.text(12, weight: FontWeight.w500,
              color: dim ? t.faint : t.ink),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 170);
      // a pill behind the name: a line passing under it must not look like text
      final pill = RRect.fromRectAndRadius(
        Rect.fromLTWH(at.dx - label.width / 2 - 4, at.dy + r + 4,
            label.width + 8, label.height + 1),
        const Radius.circular(3),
      );
      canvas.drawRRect(pill, Paint()..color = t.bg.withValues(alpha: dim ? 0.4 : 0.9));
      label.paint(canvas, at + Offset(-label.width / 2, r + 5));
    }
  }

  @override
  bool shouldRepaint(_CartoPainter old) =>
      old.pos != pos ||
      old.hovered != hovered ||
      old.selected != selected ||
      old.nodes != nodes ||
      old.edges != edges;
}
