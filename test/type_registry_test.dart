import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/src/cartography_3d.dart';
import 'package:pistisai_mindmap/src/type_registry.dart';

// The type registry is the one place a kind becomes a colour and a shape: hue,
// shape and label travel together, so colour can never be the only channel. A
// proposed node wears a dashed outline and a small "proposed" badge.

Map<String, dynamic> testVocabulary() => {
      'schema': 'pistisai.types/1',
      'max_visible_entity_types': 6,
      'entity_types': [
        {'type': 'person', 'label': 'Person', 'hue': 45, 'shape': 'circle'},
        {'type': 'organisation', 'label': 'Organisation', 'hue': 205, 'shape': 'diamond'},
        {'type': 'obligation', 'label': 'Obligation', 'hue': 352, 'shape': 'hexagon'},
        {'type': 'money', 'label': 'Money', 'hue': 120, 'shape': 'square'},
        {'type': 'asset', 'label': 'Asset', 'hue': 272, 'shape': 'triangle'},
        {'type': 'place', 'label': 'Place', 'hue': 25, 'shape': 'pentagon'},
      ],
    };

void main() {
  test('a kind resolves to its vocabulary hue and shape, never a hard-coded palette', () {
    final reg = TypeRegistry.fromJson(testVocabulary());
    expect(reg.entityVisual('organisation')!.color, hueColor(205));
    expect(reg.entityVisual('organisation')!.shape, 'diamond');
    expect(reg.entityVisual('obligation')!.shape, 'hexagon');
    expect(reg.entityVisual('obligation')!.color, hueColor(352));
    expect(reg.entityVisual('asset')!.shape, 'triangle');
  });

  test('colour is not the only channel: label and shape differ per type', () {
    final reg = TypeRegistry.fromJson(testVocabulary());
    expect(reg.entityVisual('organisation')!.shape,
        isNot(reg.entityVisual('person')!.shape));
    expect(reg.entityVisual('organisation')!.label, 'Organisation');
    expect(reg.entityVisual('person')!.label, 'Person');
  });

  test('an unknown kind returns null, so the view shows untyped, never a guess', () {
    final reg = TypeRegistry.fromJson(testVocabulary());
    expect(reg.entityVisual('gadget'), isNull);
    expect(kindLabel(reg, 'gadget'), 'gadget');
    expect(kindLabel(reg, ''), 'untyped');
    expect(kindLabel(reg, 'obligation'), 'Obligation');
  });

  test('the legend caps at the visible limit and collapses the surplus into other', () {
    final reg = TypeRegistry.fromJson(testVocabulary());
    const seven = [
      'person', 'organisation', 'obligation', 'money', 'asset', 'place', 'extra',
    ];
    final legend = reg.legendFor(seven);
    expect(legend.length, 7); // six shown + one labelled `other`
    expect(legend.last.$1, 'other');
  });

  testWidgets('an entity node renders with its vocabulary hue and a proposed badge',
      (tester) async {
    final reg = TypeRegistry.fromJson(testVocabulary());
    const node = CartoNode(
        id: 'e1', label: 'Lease', weight: 1, kind: 'obligation', confidence: 'proposed');
    final theme = CartoTheme(
      bg: const Color(0xFF181A20),
      card: const Color(0xFF1E2230),
      gold: const Color(0xFFFFD700),
      ink: const Color(0xFFFFFFFF),
      body: const Color(0xFFF5E6C8),
      faint: const Color(0xFF8C7F63),
      muted: const Color(0xFFB8A88A),
      line: const Color(0x332A2A3E),
      text: (size, {FontWeight? weight, Color? color}) =>
          TextStyle(fontSize: size, color: color ?? const Color(0xFFF5E6C8)),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 800,
          height: 600,
          child: Cartography(
            nodes: const [node],
            edges: const [],
            theme: theme,
            registry: reg,
            autoRotate: false,
            onOpen: (_) {},
            inspector: (n) => Column(children: [
              if (n.confidence != null) ConfidenceBadge(confidence: n.confidence!),
              Text(n.label),
            ]),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // the hue the node is drawn with is the vocabulary's, for its kind
    expect(kindVisual('obligation', reg).color, hueColor(352));
    expect(kindVisual('obligation', reg).shape, 'hexagon');

    // a click expands the node, and its caret shows the proposed badge as text
    final at = projectPoint(layoutCartography3(const [node], const [])['e1']!,
        yaw: -0.35, pitch: 0.32, size: const Size(800, 600));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(find.text('proposed'), findsOneWidget);
    expect(find.text('Lease'), findsWidgets);
  });
}
