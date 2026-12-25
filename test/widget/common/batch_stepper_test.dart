/// R-87: what a screen reader gets from the batch stepper.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/widgets/common/input/batch_stepper.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Future<List<BatchSize>> pump(WidgetTester tester, BatchSize batch) async {
    final chosen = <BatchSize>[];
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Center(
          child: BatchStepper(
            batch: batch,
            yieldText: null,
            onChanged: chosen.add,
          ),
        ),
      ),
    );
    return chosen;
  }

  SemanticsNode node(WidgetTester tester) =>
      tester.getSemantics(find.byType(BatchStepper));

  void perform(WidgetTester tester, SemanticsAction action) => tester
      .binding
      .renderViews
      .first
      .owner!
      .semanticsOwner!
      .performAction(node(tester).id, action);

  testWidgets('the value is read, and increase and decrease step the size', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final chosen = await pump(tester, BatchSize.two);

    expect(node(tester).getSemanticsData().value, '2 satser');
    perform(tester, SemanticsAction.increase);
    perform(tester, SemanticsAction.decrease);

    expect(chosen, [BatchSize.three, BatchSize.one]);
    semantics.dispose();
  });

  testWidgets('half a batch offers no decrease', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, BatchSize.half);

    final data = node(tester).getSemanticsData();
    expect(data.value, '½ sats');
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(data.hasAction(SemanticsAction.decrease), isFalse);
    semantics.dispose();
  });

  testWidgets('four batches offer no increase', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, BatchSize.four);

    final data = node(tester).getSemanticsData();
    expect(data.value, '4 satser');
    expect(data.hasAction(SemanticsAction.increase), isFalse);
    expect(data.hasAction(SemanticsAction.decrease), isTrue);
    semantics.dispose();
  });
}
