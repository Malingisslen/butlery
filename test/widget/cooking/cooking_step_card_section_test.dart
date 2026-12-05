/// BUT-2518: a cooking step shows the heading it sits under.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/views/cooking_mode/cooking_step_card.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Widget host({String? section}) => createLocalizedTestApp(
    wrapInScrollView: true,
    child: CookingStepCard(
      stepIndex: 1,
      totalSteps: 3,
      instruction: 'Rör ihop såsen',
      nextInstruction: null,
      section: section,
      quantityMarks: const [],
      fontScale: 1,
      onTimerTap: (_) {},
      onLongPress: () {},
    ),
  );

  testWidgets('a step under a heading shows it in capitals', (tester) async {
    await tester.pumpWidget(host(section: 'Pot au feu'));

    expect(find.text('POT AU FEU'), findsOneWidget);
    expect(find.textContaining('Rör ihop såsen'), findsOneWidget);
  });

  testWidgets('a step with no heading shows only its own text', (tester) async {
    final withHeading = host(section: 'Pot au feu');
    await tester.pumpWidget(withHeading);
    expect(find.text('POT AU FEU'), findsOneWidget); // positive control

    await tester.pumpWidget(host());

    expect(find.text('POT AU FEU'), findsNothing);
    expect(find.textContaining('Rör ihop såsen'), findsOneWidget);
  });
}
