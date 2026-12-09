import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A node in the cartography: the thing itself, what it is, and how heavy it is.
class CartoNode {
  final String id;
  final String label;
  final String sub;
  final double weight;
  const CartoNode({required this.id, required this.label, this.sub = '', this.weight = 0});
}

/// A line between two nodes, weighted by how many times the record put them together.
class CartoEdge {
  final String a;
  final String b;
  final double weight;
  const CartoEdge(this.a, this.b, {this.weight = 1});
}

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
  int relax = 26,
}) {
  if (nodes.isEmpty) return {};
  final n = nodes.length;

  // A ring first: it always fills the frame and never piles nodes on the walls. Then a
  // short relaxation pulls joined nodes toward each other, so the shape shows the
  // relations instead of only the list.
  final byWeight = [...nodes]..sort((a, b) => b.weight.compareTo(a.weight));
  final pos = <String, Offset>{};
  if (n == 1) return {nodes.first.id: const Offset(0.5, 0.5)};
  for (var i = 0; i < n; i++) {
    final a = 2 * math.pi * i / n - math.pi / 2;
    final r = n <= 8 ? 0.30 : 0.34;
    pos[byWeight[i].id] = Offset(0.5 + r * math.cos(a), 0.5 + r * math.sin(a) * (n <= 8 ? 0.8 : 1));
  }

  final degree = <String, int>{for (final nd in nodes) nd.id: 0};
  for (final e in edges) {
    if (pos.containsKey(e.a) && pos.containsKey(e.b)) {
      degree[e.a] = (degree[e.a] ?? 0) + 1;
      degree[e.b] = (degree[e.b] ?? 0) + 1;
    }
  }

  for (var it = 0; it < relax; it++) {
    final next = Map<String, Offset>.from(pos);
    for (final e in edges) {
      if (!pos.containsKey(e.a) || !pos.containsKey(e.b)) continue;
      final a = pos[e.a]!, b = pos[e.b]!;
      final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      // joined nodes drift toward their shared middle; the pull is capped so a node
      // with many lines cannot be yanked out of the ring
      final pull = 0.05 + 0.02 * math.min(e.weight, 4);
      next[e.a] = Offset.lerp(a, mid, pull)!;
      next[e.b] = Offset.lerp(b, mid, pull)!;
    }
    // the most-connected node settles toward the centre, which reads as the hub
    for (final nd in byWeight) {
      if ((degree[nd.id] ?? 0) > 0 && (degree[nd.id] ?? 0) >= 2) {
        next[nd.id] = Offset.lerp(next[nd.id]!, const Offset(0.5, 0.5), 0.04)!;
      }
    }
    for (final id in next.keys) {
      final v = next[id]!;
      next[id] = Offset(v.dx.clamp(0.10, 0.90), v.dy.clamp(0.10, 0.90));
    }
    pos
      ..clear()
      ..addAll(next);
  }
  return pos;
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
    this.weightWord,
  });

  @override
  State<Cartography> createState() => _CartographyState();
}

class _CartographyState extends State<Cartography> {
  late Map<String, Offset> _pos;
  final _tc = TransformationController();
  String? _hover;
  String? _drag;
  Offset? _dragOffset;

  @override
  void initState() {
    super.initState();
    _pos = layoutCartography(widget.nodes, widget.edges);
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

  double _radius(double weight) => 6.0 + 3.2 * math.sqrt(weight);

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
    final m = _tc.value.clone();
    final next = m.clone()..scaleByDouble(factor, factor, 1, 1);
    // keep the view centred rather than drifting to the corner
    final c = _tc.value.getTranslation();
    next.setTranslationRaw(c.x * factor, c.y * factor, 0);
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
      final hovered = _hover;
      return Stack(children: [
        Positioned.fill(
          child: MouseRegion(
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
                  if (id != null) widget.onOpen(id);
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
          child: Text(widget.caption, style: t.text(11, color: t.faint)),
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
        if (_node(hovered) != null)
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
  final CartoTheme theme;
  final double Function(double) radiusOf;

  _CartoPainter({
    required this.nodes,
    required this.edges,
    required this.pos,
    required this.hovered,
    required this.theme,
    required this.radiusOf,
  });

  Offset _at(String id, Size size) => Offset(pos[id]!.dx * size.width, pos[id]!.dy * size.height);

  @override
  void paint(Canvas canvas, Size size) {
    final t = theme;
    final involved = hovered == null
        ? null
        : {
            for (final e in edges)
              if (e.a == hovered || e.b == hovered) ...[e.a, e.b]
          };

    for (final e in edges) {
      if (!pos.containsKey(e.a) || !pos.containsKey(e.b)) continue;
      final a = _at(e.a, size), b = _at(e.b, size);
      final dim = involved != null && !(e.a == hovered || e.b == hovered);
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
      final isHover = nd.id == hovered;
      final dim = involved != null && !involved.contains(nd.id);

      canvas.drawCircle(
        at,
        r + (isHover ? 3 : 0),
        Paint()..color = t.card.withValues(alpha: dim ? 0.5 : 1),
      );
      canvas.drawCircle(
        at,
        r + (isHover ? 3 : 0),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isHover ? 2.2 : 1.3
          ..color = t.gold.withValues(alpha: dim ? 0.3 : (isHover ? 1 : 0.8)),
      );

      final label = TextPainter(
        text: TextSpan(
          text: nd.label,
          style: theme.text(11, weight: FontWeight.w500,
              color: dim ? t.faint : t.body),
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
      old.pos != pos || old.hovered != hovered || old.nodes != nodes || old.edges != edges;
}
