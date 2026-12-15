import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/main.dart';
import 'package:pistisai_mindmap/src/decisions.dart';

// A no-op decision store for tests that don't exercise the persistence path.
// The widgets in this file render without anyone ever tapping Confirm or Reject.
Future<DecisionWrite> _noDecision(Decision d) async => const DecisionSaved();

// The involvement lens is a projection over nodes + edges, never a second
// serialised copy. These tests pin three things: the grouping logic (a thing with
// two relation types, a thing with none), the projection-not-copy guard, and the
// deep link `?view=involves&select=<id>` that opens the view directly.

/// A minimal record with three entities, one person and a handful of edges so the
/// lens has two relation types plus a supporting claim to show.
GraphData involvesFixture() {
  final sections = [
    SectionData(
      '0',
      '0. Lease',
      [Claim('the lease runs to 2027-03-31', 'demo-record.md:48', 0)],
      const [],
      lens: 'map',
      kind: 'obligation',
      kindConfidence: 'stated',
    ),
  ];
  final entities = [
    EntityNode(
      'lease-mill-street',
      'obligation',
      'Lease Mill Street',
      null,
      'personal',
      's0',
      'stated',
    ),
    EntityNode(
      'workshop-van',
      'asset',
      'Workshop Van',
      'durable',
      'personal',
      's0',
      'stated',
    ),
    EntityNode(
      'isolated',
      'place',
      'Isolated Place',
      null,
      'personal',
      's0',
      'stated',
    ),
  ];
  final people = [
    Person(
      'p0',
      'Yves Bergeron',
      'landlord',
      'personal',
      const [],
      const ['s0i0'],
      const ['s0'],
      12,
      mentions: 1,
    ),
  ];
  return GraphData(
    '2026-12-08T17:19:00-05:00',
    'abc',
    {'title': 'Fixture'},
    sections,
    const [],
    1,
    people: people,
    entities: entities,
    relationLabels: {
      'evidenced_by': 'evidenced by',
      'part_of': 'part of',
      'co_mentions': 'mentioned with',
    },
    edges: [
      GraphEdge(
        'lease-mill-street',
        'workshop-van',
        'evidenced_by',
        weight: 2,
        source: 'demo-record.md:46',
      ),
      GraphEdge(
        'lease-mill-street',
        's0',
        'part_of',
        weight: 1,
        source: 'demo-record.md:48',
      ),
      GraphEdge(
        'lease-mill-street',
        'p0',
        'co_mentions',
        weight: 1,
        claims: ['s0i0'],
      ),
    ],
  );
}

void main() {
  test(
    'the deep link opens the right lens, never an involvement view',
    () {
      // The involvement view is folded into Map and People; the URL no
      // longer names a tab. Anything that is not Map, People or Budget
      // returns null so the shell falls back to its default.
      expect(tabFromQuery({'view': 'involves'}), isNull);
      expect(tabFromQuery({'view': 'involvement'}), isNull);
      expect(
        tabFromQuery({'view': 'graph'}),
        isNull,
        reason: 'the map Cards|Graph switch is not a tab',
      );
      expect(tabFromQuery({'tab': 'budget'}), 2);
      expect(tabFromQuery({'tab': 'people'}), 1);
      expect(tabFromQuery({'tab': 'untyped'}), isNull,
          reason: 'Untyped folded into Map; the URL no longer names a tab');
      expect(tabFromQuery({'tab': 'map'}), isNull,
          reason: 'Map is the default; it never needs to be named');
      expect(tabFromQuery({}), isNull);
    },
  );

  test('involvementRows projects every edge out of a node as a (label, how) row', () {
    final data = involvesFixture();
    // edges out of 'lease-mill-street': one with a source, one to the section,
    // one to a person with no source
    final rows = involvementRows(data, 'lease-mill-street');
    final pairs = {for (final r in rows) '${r.$1}|${r.$2}'};
    expect(pairs, contains('Workshop Van|evidenced_by · weight 2.0 · ·46'),
        reason: 'the far side label and the edge kind, weight and line reference');
    expect(pairs, contains('Lease|part_of · weight 1.0 · ·48'),
        reason: 'the section label comes through labelFor');
    expect(pairs, contains('Yves Bergeron|co_mentions · weight 1.0'),
        reason: 'a no-source edge omits the line-ref, not the kind or weight');
    expect(rows.length, 3, reason: 'one row per edge in linksFrom, never invented');
  });

  test('involvementRows is empty for a node with no edges', () {
    expect(involvementRows(involvesFixture(), 'isolated'), isEmpty);
  });

  testWidgets('SectionPage renders the INVOLVES block for entities in that section',
      (tester) async {
    final data = involvesFixture();
    // section '0' ('0. Lease') is the one the fixture's entities all sit in;
    // pass it through to the page directly and confirm the block renders.
    final section = data.sections.firstWhere((s) => s.n == '0');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SectionPage(
            section: section,
            data: data,
            onBack: () {},
            onOpenSource: (_) {},
            onDecision: _noDecision,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('INVOLVES'), findsOneWidget,
        reason: 'a section that has entities shows the INVOLVES block');
    expect(find.text('Lease Mill Street'), findsWidgets,
        reason: 'the entity label appears in the entity card and in its relations');
    expect(find.text('Workshop Van'), findsWidgets,
        reason: 'a related entity shows as a label and in its involvement row');
  });

  testWidgets('SectionPage offers Confirm and Reject inline for proposed entities',
      (tester) async {
    final data = GraphData(
      '2026-12-08T17:19:00-05:00',
      'fixture',
      const {},
      [
        SectionData('0', '0. Lease',
            [Claim('a claim', 'demo-record.md:1', 0)], const [],
            lens: 'map', kind: 'obligation'),
      ],
      const [],
      1,
      entities: [
        // proposed entity — the wizard lets the owner Confirm or Reject from
        // the page itself, so the proposal queue does not become a separate
        // trip.
        EntityNode('proposed-asset', '', 'Workshop Van', null,
            'personal', 's0', 'proposed'),
      ],
    );
    final section = data.sections.first;
    Decision? decided;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SectionPage(
            section: section,
            data: data,
            onBack: () {},
            onOpenSource: (_) {},
            onDecision: (d) async {
              decided = d;
              return const DecisionSaved();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Confirm'), findsOneWidget,
        reason: 'a proposed entity gets a Confirm button on its own row');
    expect(find.text('Reject'), findsOneWidget,
        reason: 'a proposed entity gets a Reject button on its own row');

    await tester.tap(find.text('Confirm').first);
    await tester.pumpAndSettle();
    expect(decided, isNotNull,
        reason: 'tapping Confirm dispatches the decision callback');
    expect(decided!.id, 'proposed-asset');
    expect(decided!.decision, 'confirmed');
  });

  test('a thing with two relation types groups its links under each', () {
    final g = GraphData(
      'now',
      'f',
      const {},
      const [],
      const [],
      0,
      edges: const [
        GraphEdge('a', 'x', 'owes', weight: 1),
        GraphEdge('a', 'y', 'part_of', weight: 1),
      ],
    );
    final groups = g.linksFrom('a');
    expect(groups.keys.toSet(), {'owes', 'part_of'});
    expect(groups['owes']!.single.other('a'), 'x');
    expect(groups['part_of']!.single.other('a'), 'y');
  });

  test('a thing with no links reports none, never a synthesised edge', () {
    final g = GraphData(
      'now',
      'f',
      const {},
      const [],
      const [],
      0,
      edges: const [GraphEdge('a', 'x', 'owes', weight: 1)],
    );
    expect(g.linksFrom('b'), isEmpty);
  });

  test('the involvement view is a projection, not a serialised copy', () {
    final raw = File('data/graph.sample.json').readAsStringSync();
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final copies = j.keys
        .where((k) => k.toString().toLowerCase().contains('involve'))
        .toList();
    expect(
      copies,
      isEmpty,
      reason:
          'involvement must be computed from nodes + edges; a serialised '
          '`involvement`/`involves` key would be a second source of truth',
    );
  });
}
