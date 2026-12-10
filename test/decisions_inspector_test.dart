import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/main.dart';

/// The inspector is where a person decides whether a guessed kind is true.
/// It must offer that decision for a proposal, and never for a stated kind.
Widget _host(Widget child) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

void main() {
  testWidgets('a proposed node offers Confirm and Reject', (tester) async {
    var confirmed = 0, rejected = 0;
    await tester.pumpWidget(_host(NodeInspector(
      rows: const [('named', 'Dana Whitlock')],
      relations: const [],
      actions: const [],
      confidence: 'proposed',
      proposal: const ProposalSlot('p32', 'person', 'Dana Whitlock'),
      onConfirm: (kind) async => confirmed++,
      onReject: () async => rejected++,
    )));
    await tester.pumpAndSettle();
    expect(find.text('Confirm'), findsOneWidget);
    expect(find.text('Reject'), findsOneWidget);

    await tester.tap(find.text('Reject'));
    await tester.pumpAndSettle();
    expect(rejected, 1);
    expect(confirmed, 0);
  });

  testWidgets('a stated node offers neither', (tester) async {
    await tester.pumpWidget(_host(const NodeInspector(
      rows: [('named', 'Dana Whitlock')],
      relations: [],
      actions: [],
      confidence: 'stated',
    )));
    await tester.pumpAndSettle();
    expect(find.text('Confirm'), findsNothing);
    expect(find.text('Reject'), findsNothing);
  });
}
