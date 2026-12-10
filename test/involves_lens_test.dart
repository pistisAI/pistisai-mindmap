import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/main.dart';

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
    'the deep link ?view=involves&select=<id> opens the involvement lens',
    () {
      expect(
        tabFromQuery({'view': 'involves', 'select': 'lease-mill-street'}),
        4,
      );
      expect(
        tabFromQuery({'view': 'graph'}),
        isNull,
        reason: 'the map Cards|Graph switch is not a tab',
      );
      expect(tabFromQuery({'tab': 'budget'}), 2);
      expect(tabFromQuery({'tab': 'people'}), 1);
      expect(tabFromQuery({'tab': 'untyped'}), 3);
      expect(tabFromQuery({}), isNull);
    },
  );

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

  testWidgets('selecting a thing shows its links grouped by relation', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InvolvesLens(data: involvesFixture(), profile: 'personal'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Lease Mill Street'));
    await tester.pumpAndSettle();

    expect(find.text('EVIDENCED BY'), findsOneWidget);
    expect(find.text('PART OF'), findsOneWidget);
    expect(find.text('MENTIONED WITH'), findsOneWidget);
    expect(
      find.text('×2'),
      findsOneWidget,
      reason: 'the weight of the evidenced_by link',
    );
    expect(
      find.text('the lease runs to 2027-03-31'),
      findsOneWidget,
      reason: 'the claim that supports the co_mentions link',
    );
    expect(find.text('Workshop Van'), findsWidgets);
  });

  testWidgets('a thing with no links says so in one honest line', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InvolvesLens(data: involvesFixture(), profile: 'personal'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Isolated Place'));
    await tester.pumpAndSettle();

    expect(
      find.text('Isolated Place has no links in the record.'),
      findsOneWidget,
    );
  });
}
