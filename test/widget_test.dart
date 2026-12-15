import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/main.dart';
import 'package:pistisai_mindmap/src/cartography_3d.dart';
import 'package:pistisai_mindmap/src/decisions.dart';

// A no-op decision store for tests that don't exercise the persistence path.
// The widgets in this file render without anyone ever tapping Confirm or Reject.
Future<DecisionWrite> _noDecision(Decision d) async => const DecisionSaved();

// Test fixtures only — the source strings are labels, not citations to real lines.
GraphData fake() {
  final sections = <SectionData>[
    SectionData('0', '0. Right now', [Claim('first section claim', 'fixture:10', 0)], const []),
    SectionData(
        '1',
        '1. The person',
        [Claim('second section claim', 'fixture:20', 0)],
        [
          {'label': 'Fixture source', 'url': 'https://app.notion.com/p/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'},
        ]),
    SectionData('2', '2. The people',
        List.generate(6, (i) => Claim('people claim $i', 'fixture:p$i', 0)), const []),
    for (var i = 3; i < 12; i++)
      SectionData('$i', '$i. Filler $i',
          List.generate(6, (j) => Claim('filler $i.$j', 'fixture:$i$j', 0)), const []),
  ];
  final tx = [
    Tx('2026-12-07', '2026-12', 'shop', '', -10.0, 100.0, 'Groceries'),
    Tx('2026-12-01', '2026-12', 'benefit', '', 845.0, 110.0, 'Income'),
  ];
  return GraphData('2026-12-08T17:19:00-05:00', 'abc123', {'title': 'Test map'}, sections, tx, 3);
}

void main() {
  test('no graph.json is an empty state, never the invented record', () async {
    // Explicit, non-existent path: hermetic even on a machine that has a
    // compiled map in ~/.hermes/share/map.
    final missing = Directory.systemTemp.uri.resolve('mindmap-missing-graph.json');
    await expectLater(
      GraphData.load(record: missing),
      throwsA(isA<NoRecordFound>()),
    );
  });

  testWidgets('sidebar rows drive the map: tapping marks the section active', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MapLens(data: fake(), profile: 'personal', onDecision: _noDecision))));
    await tester.pumpAndSettle();

    Text row(String label) => tester.widget<Text>(
          find.descendant(of: find.byType(Sidebar), matching: find.text(label)).first,
        );

    expect(row('Right now').style?.color, T.ink);
    expect(row('The people').style?.color, T.body);

    await tester.tap(find.descendant(of: find.byType(Sidebar), matching: find.text('The people')));
    await tester.pumpAndSettle();

    expect(row('The people').style?.color, T.ink,
        reason: 'the tapped sidebar row becomes the active section');
    expect(row('Right now').style?.color, T.body);
  });

  testWidgets('a card is a summary and opens its own page', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MapLens(data: fake(), profile: 'personal', onDecision: _noDecision))));
    await tester.pumpAndSettle();

    // the grid summarises: claim 4 of a 6-claim section is not on the card
    expect(find.text('people claim 4'), findsNothing);

    final card = find.ancestor(
      of: find.text('The people'),
      matching: find.byType(SectionBlock),
    );
    await tester.tap(find.descendant(of: card, matching: find.text('View more')));
    await tester.pumpAndSettle();

    expect(find.text('Back to the map'), findsWidgets, reason: 'the section page has a way back');
    expect(find.text('people claim 4'), findsOneWidget, reason: 'the page shows every claim');
    expect(find.textContaining('line '), findsNothing,
        reason: 'no line-number clutter on the page');

    await tester.tap(find.text('Back to the map').first);
    await tester.pumpAndSettle();
    expect(find.text('Back to the map'), findsNothing);
  });

  testWidgets('a source opens as its own page, with the original one click away', (tester) async {
    final data = fake();
    final url = data.sections[1].sources.first['url']!;
    final sources = {
      url: SourceDoc(
        url: url,
        title: 'Fixture Notion page',
        kind: 'notion',
        text: '# Heading\n- first bullet\nplain paragraph line',
        error: null,
      ),
    };
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: MapLens(data: data, profile: 'personal', sources: sources, onDecision: _noDecision)),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text(data.sections[1].sources.first['label']!).first);
    await tester.pumpAndSettle();

    expect(find.text('Heading'), findsOneWidget, reason: 'fetched source text renders in-app');
    expect(find.text('first bullet'), findsOneWidget);
    expect(find.text('Open in Notion'), findsOneWidget, reason: 'the original stays reachable');
    expect(find.text('Back'), findsOneWidget);

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Open in Notion'), findsNothing);
  });

  testWidgets('sidebar filter narrows the index', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MapLens(data: fake(), profile: 'personal', onDecision: _noDecision))));
    await tester.pumpAndSettle();
    // no counter when nothing is filtered
    expect(find.text('12/12'), findsNothing);
    expect(find.textContaining(' of '), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'people');
    await tester.pumpAndSettle();
    // a filter is active, so the count is real information now
    expect(find.text('1 of 12'), findsOneWidget);
  });

  testWidgets('the wordmark goes home from any page', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: Shell()));
    await tester.pump(const Duration(milliseconds: 50));

    // the shell has no data in a test env, so verify the contract instead:
    // TopBar requires a home callback and the wordmark dispatches it
    var home = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TopBar(
          tab: 0,
          onTab: (_) {},
          onHome: () => home++,
          onShare: () {},
          title: 'Demo record',
          generated: '2026-12-08T17:19:00-05:00',
          onReload: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mindmap'));
    await tester.pumpAndSettle();
    expect(home, 1, reason: 'tapping the wordmark dispatches the home action');
  });

  testWidgets('TopBar exposes exactly Map, People, Budget — Untyped and Involves are gone',
      (tester) async {
    tester.view.physicalSize = const Size(1500, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TopBar(
          tab: 0,
          onTab: (_) {},
          onHome: () {},
          onShare: () {},
          title: 'Demo record',
          generated: '2026-12-08T17:19:00-05:00',
          onReload: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // exactly three tabs survive in the top bar
    expect(find.text('Map'), findsOneWidget);
    expect(find.text('People'), findsOneWidget);
    expect(find.text('Budget'), findsOneWidget);
    // their functionality folded in; the tabs themselves are not
    expect(find.text('Untyped'), findsNothing);
    expect(find.text('Involves'), findsNothing);
  });

  test('tabFromQuery returns 1 for people and 2 for budget, null for the rest', () {
    expect(tabFromQuery({'tab': 'people'}), 1,
        reason: '?tab=people opens the People lens');
    expect(tabFromQuery({'tab': 'budget'}), 2,
        reason: '?tab=budget opens the Budget lens');
    expect(tabFromQuery({'view': 'involves'}), isNull,
        reason: 'the involvement view folded into Map and People; the URL no longer names a tab');
    expect(tabFromQuery({'view': 'involvement'}), isNull);
    expect(tabFromQuery({'tab': 'untyped'}), isNull,
        reason: 'Untyped folded into Map; the URL no longer names a tab');
    expect(tabFromQuery({'tab': 'map'}), isNull,
        reason: 'Map is the default, so it never needs to be named');
    expect(tabFromQuery({}), isNull);
  });

  testWidgets('with no record it says so, and offers the demo explicitly', (tester) async {
    var demos = 0;
    var setups = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: NoRecordView(onDemo: () => demos++, onSetup: () => setups++),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No record yet'), findsOneWidget);
    expect(find.textContaining('Put graph.json beside'), findsOneWidget);
    expect(find.textContaining('Nothing is invented'), findsOneWidget);
    expect(find.text('Northwind Repair'), findsNothing,
        reason: 'the empty state never shows the invented record');

    await tester.tap(find.text('Set up this app'));
    await tester.pumpAndSettle();
    expect(setups, 1, reason: 'a person with no record is offered setup, not instructions to copy a file');

    await tester.tap(find.text('Show the demo record'));
    await tester.pumpAndSettle();
    expect(demos, 1);
  });

  testWidgets('budget lens shows the glance strip and the panels', (tester) async {
    tester.view.physicalSize = const Size(1500, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: BudgetLens(tx: fake().tx))));
    await tester.pumpAndSettle();

    expect(find.text('BALANCE'), findsWidgets);
    expect(find.text('TRANSACTIONS'), findsOneWidget);
    expect(find.text('SPENDING BY CATEGORY'), findsOneWidget);
    expect(find.text('IN / OUT BY MONTH'), findsOneWidget);
    expect(find.text('TOP PAYEES'), findsOneWidget);
    expect(find.text('LARGEST EXPENSES'), findsOneWidget);
  });

  test('a record carries profiles, and each one holds only its own sections', () async {
    final dir = await Directory.systemTemp.createTemp('mindmap-profile');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}${Platform.pathSeparator}graph.json');
    await file.writeAsString(jsonEncode({
      'schema': 'pistisai.graph/1',
      'generated': '2026-12-08T09:00:00-05:00',
      'source_sha256': 'fixture',
      'meta': {'title': 'Split record'},
      'sections': [
        {'n': '0', 'title': '0. Home', 'profile': 'personal', 'sources': []},
        {'n': '1', 'title': '1. The shop', 'profile': 'business', 'sources': []},
      ],
      'nodes': [
        {'id': 's0i1', 'type': 'claim', 'detail': 'a personal claim', 'source': 'doc:1'},
        {'id': 's1i1', 'type': 'claim', 'detail': 'a work claim', 'source': 'doc:2'},
      ],
      'budget': {'tx': []},
    }));
    final g = await GraphData.load(record: file.uri);
    expect(g.profiles, ['personal', 'business']);
    expect(g.inProfile('personal').single.title, contains('Home'));
    expect(g.inProfile('business').single.claims.single.text, 'a work claim');
    expect(g.inProfile('personal').single.claims.single.text, 'a personal claim',
        reason: 'claims never cross the profile line');
  });

  test('a section the record marks lens: budget is not a map card', () {
    final sections = <SectionData>[
      SectionData('0', '0. Right now', [Claim('two invoices', 'doc:1', 0)], const [], lens: 'map'),
      SectionData('1', '1. Money', [Claim('cash 4,321.00', 'doc:2', 0)], const [], lens: 'budget'),
    ];
    final g = GraphData('now', 'fixture', const {}, sections, const [], 2);
    expect(g.inLens('budget').single.title, contains('Money'));
    expect(g.inLens('map').single.title, contains('Right now'),
        reason: 'money belongs to the budget tab, not the map');
  });

  test('a person page is built from claim ids that exist in the record', () async {
    final dir = await Directory.systemTemp.createTemp('mindmap-people');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}${Platform.pathSeparator}graph.json');
    await file.writeAsString(jsonEncode({
      'schema': 'pistisai.graph/1',
      'generated': '2026-12-09T09:00:00-05:00',
      'source_sha256': 'fixture',
      'meta': {'title': 'Split record'},
      'sections': [
        {'n': '0', 'title': '0. Home', 'profile': 'personal', 'lens': 'map', 'sources': []},
        {'n': '1', 'title': '1. Legal', 'profile': 'personal', 'lens': 'map', 'sources': []},
      ],
      'nodes': [
        {'id': 's0i0', 'type': 'claim', 'detail': 'Her name is in this line.', 'source': 'doc:1'},
        {'id': 's1i0', 'type': 'claim', 'detail': 'The lawyer filed it.', 'source': 'doc:2'},
        // Person is a `type: "person"` node with the fields the People view
        // needs. The fixture used to live in `people[]`; the array is gone.
        // `detail` carries the role the People view reads.
        {'id': 'p0', 'type': 'person', 'label': 'Test Person', 'kind': 'person',
         'kind_confidence': 'proposed', 'detail': 'the mother',
         'profile': 'personal', 'aliases': ['Test'], 'line': 12,
         'claim_ids': ['s0i0', 's1i0'], 'sections': ['s0', 's1'],
         'mentions': 2, 'first_seen': null, 'last_seen': null,
         'source': 'doc:12', 'as_of': null},
      ],
      'budget': {'tx': []},
    }));
    final g = await GraphData.load(record: file.uri);
    final p = g.people.single;
    expect(p.name, 'Test Person');
    expect(g.claimById(p.claimIds.first)?.text, 'Her name is in this line.');
    expect(g.sectionById('s1')?.title, contains('Legal'));
    expect(g.claimById('s9i9'), isNull, reason: 'a dangling id must not invent a claim');
  });

  test('the bundle declares sample records only, never a live one', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final dataAssets = RegExp(r'^\s*-\s+(data/\S+)\s*$', multiLine: true)
        .allMatches(pubspec)
        .map((m) => m.group(1)!)
        .toList();
    expect(dataAssets, isNotEmpty, reason: 'the demo record is an asset');
    for (final path in dataAssets) {
      expect(path.endsWith('.sample.json'), isTrue,
          reason: '$path would ship whatever it holds; only *.sample.json may be bundled');
    }
  });

  testWidgets('first run asks about the skill, not about installing the app', (tester) async {
    await tester.pumpWidget(MaterialApp(home: SetupWizard(onDone: (_) {})));
    await tester.pumpAndSettle();
    expect(find.text('Set up your map'), findsOneWidget);
    expect(find.text('WHERE THE RECORD LIVES'), findsOneWidget);
    expect(find.text('WHICH HARNESS KEEPS IT'), findsOneWidget);
    expect(find.textContaining('Install the skill and builder'), findsOneWidget);
    expect(find.textContaining('local network'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
    expect(find.textContaining('install the app'), findsNothing,
        reason: 'the wizard is the skill setup; it must not present itself as an app installer');
  });

  testWidgets('every lens that has two ways to see its data offers the switch', (tester) async {
    // asset loading needs the real clock: inside testWidgets the fake one never
    // completes the platform reply
    final data = (await tester.runAsync(() => GraphData.load(forceDemo: true)))!;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PeopleLens(data: data, profile: 'personal', onDecision: _noDecision))));
    await tester.pumpAndSettle();
    expect(find.text('Cards'), findsOneWidget);
    expect(find.text('Graph'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MapLens(data: data, profile: 'personal', onDecision: _noDecision))));
    await tester.pumpAndSettle();
    expect(find.text('Cards'), findsOneWidget, reason: 'the map draws sections as cards by default');
    expect(find.text('Graph'), findsOneWidget);
  });

  testWidgets('the record panel names the file once, then only lines', (tester) async {
    final sections = [
      SectionData('4', '4. Money', [
        Claim('Revenue is about 14k a month.', 'demo-record.md:46', 0),
        Claim('Fixed costs are 2.7k a month.', 'demo-record.md:47', 0),
      ], const [], lens: 'budget'),
    ];
    // the record panel sits below the folded transaction list; a short surface
    // never builds it, so the test must give the list room to reach it
    tester.view.physicalSize = const Size(1400, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: BudgetLens(tx: const [], recordSections: sections)),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('demo-record.md · lines below point into it'), findsOneWidget);
    expect(find.text('·46'), findsOneWidget);
    expect(find.text('·47'), findsOneWidget);
    // the filename must not appear again beside each claim
    expect(find.textContaining('demo-record.md:46'), findsNothing);
  });

  testWidgets('the budget with no bank says so, and never draws a zero balance',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: BudgetLens(tx: [])),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No bank connected'), findsOneWidget,
        reason: 'money off is a state, not a balance of zero');
    expect(find.textContaining(r'$0'), findsNothing,
        reason: 'a zero balance would be a number nobody measured');
  });

  testWidgets('a record with money claims still shows them with no bank attached',
      (tester) async {
    final sections = [
      SectionData('4', '4. Money', [
        Claim('Revenue is about 14k a month.', 'demo-record.md:46', 0),
      ], const [], lens: 'budget'),
    ];
    tester.view.physicalSize = const Size(1400, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: BudgetLens(tx: const [], recordSections: sections)),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('No money ledger yet'), findsOneWidget,
        reason: 'with money on but no ledger, the note invites the agent to connect one');
    expect(find.textContaining('demo-record.md'), findsOneWidget,
        reason: 'the record\'s own money claims are not hidden by a missing bank');
  });

  group('the cartography', () {
    const nodeA = CartoNode(id: 'a', label: 'Ada', sub: '3×', weight: 3);
    const nodeB = CartoNode(id: 'b', label: 'Bo', sub: '1×', weight: 1);
    const nodeC = CartoNode(id: 'c', label: 'Cy', sub: '0×', weight: 0);
    const nodes = [nodeA, nodeB, nodeC];
    const edges = [CartoEdge('a', 'b', weight: 2)];
    final theme = CartoTheme(
      bg: T.bg, card: T.card, gold: T.gold, ink: T.ink, body: T.body,
      faint: T.faint, muted: T.muted, line: T.line,
      text: (size, {FontWeight? weight, Color? color}) =>
          ts(size, weight: weight?.value ?? 400, color: color ?? T.body),
    );

    test('layout is deterministic and stays inside the cube', () {
      final one = layoutCartography3(nodes, edges);
      final two = layoutCartography3(nodes, edges);
      expect(one, two);
      for (final at in one.values) {
        expect(at.x, inInclusiveRange(-0.5, 0.5));
        expect(at.y, inInclusiveRange(-0.5, 0.5));
        expect(at.z, inInclusiveRange(-0.5, 0.5));
      }
    });

    test('two nodes joined by a line end up closer than two that are not', () {
      final p = layoutCartography3(nodes, edges);
      expect(p['a']!.distanceTo(p['b']!), lessThan(p['a']!.distanceTo(p['c']!)));
    });

    testWidgets('clicking a node expands it, and the panel can open the page', (tester) async {
      String? opened;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 600,
            child: Cartography(
              nodes: nodes,
              edges: edges,
              theme: theme,
              autoRotate: false,
              onOpen: (id) => opened = id,
              inspector: (node) => TextButton(
                onPressed: () => opened = node.id,
                child: const Text('Open page'),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final at = projectPoint(layoutCartography3(nodes, edges)['a']!,
          yaw: -0.35, pitch: 0.32, size: const Size(800, 600));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(find.text('Open page'), findsOneWidget, reason: 'a click expands the node first');
      expect(opened, isNull, reason: 'a click must not navigate on its own');
      await tester.tap(find.text('Open page'));
      await tester.pump();
      expect(opened, 'a');
    });

    testWidgets('dragging orbits the camera', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 600,
            child: Cartography(
              nodes: nodes,
              edges: edges,
              theme: theme,
              autoRotate: false,
              onOpen: (_) {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final start = projectPoint(layoutCartography3(nodes, edges)['a']!,
          yaw: -0.35, pitch: 0.32, size: const Size(800, 600));
      await tester.dragFrom(start, const Offset(120, 80));
      await tester.pumpAndSettle();
      // in 3D a drag orbits the camera rather than moving a node: it must not throw,
      // and the drawing must still be there afterwards
      expect(find.byType(CustomPaint), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  test('a source is shown as its line, not as the filename over and over', () {
    expect(lineRef('christopher-mindmap.md:91'), '·91');
    expect(lineRef('record.md:7'), '·7');
    expect(lineRef(''), '');
    expect(lineRef('file.md'), 'file.md');
  });

  testWidgets('the top bar switches between personal and work', (tester) async {
    String? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TopBar(
          tab: 0,
          onTab: (_) {},
          onHome: () {},
          title: 'Mindmap',
          onShare: () {},
          generated: '',
          onReload: () {},
          profiles: const ['personal', 'business'],
          profile: 'personal',
          onProfile: (p) => picked = p,
        ),
      ),
    ));
    expect(find.text('Personal'), findsOneWidget);
    expect(find.text('Work'), findsOneWidget);
    await tester.tap(find.text('Work'));
    await tester.pumpAndSettle();
    expect(picked, 'business');
  });
}
