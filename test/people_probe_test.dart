import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pistisai_mindmap/main.dart';
import 'package:pistisai_mindmap/src/decisions.dart';

// A record with no people must say so plainly rather than showing an empty grid.

void main() {
  testWidgets('a record with no people says so', (tester) async {
    final data = (await tester.runAsync(() => GraphData.load(forceDemo: true)))!;
    final empty = GraphData(
      data.generated,
      data.sourceSha,
      data.meta,
      const [],
      const [],
      0,
    );
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: PeopleLens(data: empty, profile: 'personal', onDecision: (Decision d) async => const DecisionSaved()))),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('No people in this profile yet'), findsOneWidget);
  });
}
