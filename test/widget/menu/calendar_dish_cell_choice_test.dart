// BUT-2483 del C: the row under a dish that tells which alternative the app
// picked, and that one tap on it takes the pick back.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Widget cell({
    String? note,
    VoidCallback? onChoiceTap,
    VoidCallback? onTap,
    bool selectionMode = false,
    int more = 0,
    double width = 160,
  }) => createLocalizedTestApp(
    child: Center(
      child: SizedBox(
        width: width,
        child: CalendarDishCell(
          title: 'Kladdkaka',
          marks: const CalendarCellMarks(),
          semanticsLabel: 'Visa',
          onTap: onTap ?? () {},
          choiceNote: note,
          moreChoices: more,
          choiceSemanticsLabel: 'Byt tillbaka till smör',
          onChoiceTap: onChoiceTap,
          selectionMode: selectionMode,
        ),
      ),
    ),
  );

  testWidgets('shows no row when the dish has no choice', (tester) async {
    await tester.pumpWidget(cell());
    expect(find.byKey(const ValueKey('calendar-choice-note')), findsNothing);
  });

  testWidgets('shows the row and one tap takes the choice back', (
    tester,
  ) async {
    var taken = 0;
    var opened = 0;
    await tester.pumpWidget(
      cell(
        note: 'Margarin i stället för smör',
        onChoiceTap: () => taken++,
        onTap: () => opened++,
      ),
    );
    final row = find.byKey(const ValueKey('calendar-choice-note'));
    expect(row, findsOneWidget);
    await tester.tap(row);
    expect(taken, 1);
    expect(opened, 0);
  });

  testWidgets('a cut-off row still shows that there is one more', (
    tester,
  ) async {
    await tester.pumpWidget(
      cell(note: 'Margarin i stället för smör', more: 1, width: 90),
    );
    final note = find.byKey(const ValueKey('calendar-choice-note'));
    expect(
      tester
          .renderObject<RenderParagraph>(
            find.descendant(of: note, matching: find.byType(RichText)),
          )
          .didExceedMaxLines,
      isTrue,
    );
    final cellRight = tester.getRect(find.byType(CalendarDishCell)).right;
    expect(tester.getRect(find.text(' +1')).right, lessThan(cellRight));
    expect(tester.takeException(), isNull);
  });

  testWidgets('is announced as a button with the action named', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      cell(note: 'Margarin i stället för smör', onChoiceTap: () {}),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Byt tillbaka till smör')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  testWidgets('in selection mode the row is text only', (tester) async {
    var taken = 0;
    await tester.pumpWidget(
      cell(
        note: 'Margarin i stället för smör',
        onChoiceTap: () => taken++,
        selectionMode: true,
      ),
    );
    await tester.tap(
      find.byKey(const ValueKey('calendar-choice-note')),
      warnIfMissed: false,
    );
    expect(taken, 0);
  });
}
