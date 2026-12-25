// "Läste snabt som snabbt" on the week menu (Malin 2026-12-24, variant A).
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/widgets/menu/wish_read_as_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'veckomeny_flow_harness.dart';

void main() {
  late VeckomenyFlowHarness h;
  const wish = '5 middagar, snabt';

  ParsedMenuRequest reads(String text, [List<WishSlip> slips = const []]) =>
      ParsedMenuRequest(
        slotRequests: const [],
        dayPins: const [],
        globalAllergenAvoid: const {},
        globalDietaryRequire: const {},
        rawPrompt: text,
        trace: ExtractionTrace(
          understood: const [],
          notUnderstood: const [],
          warnings: const [],
          slips: slips,
        ),
      );

  setUp(() async {
    h = VeckomenyFlowHarness();
    await h.setUp();
    h.menu
      ..next = {
        'Middag': [flowDinner(1)],
      }
      ..parsed = reads(wish, const [WishSlip(typed: 'snabt', read: 'snabbt')]);
  });

  tearDown(() => h.tearDown());

  TextEditingController field(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField).first).controller!;

  testWidgetsOnMonday('a suggestion tells how the wish was read, and the '
      'typed text stays', (tester) async {
    await h.pump(tester);
    expect(find.byType(WishReadAsRow), findsNothing);
    await h.generate(tester, wish);
    await tester.pumpAndSettle();

    expect(
      find.text('Läste snabt som snabbt', findRichText: true),
      findsOneWidget,
    );
    expect(field(tester).text, wish);
  });

  testWidgetsOnMonday('nothing is told when nothing was put right', (
    tester,
  ) async {
    h.menu.parsed = reads('5 middagar');
    await h.pump(tester);
    await h.generate(tester, '5 middagar');
    await tester.pumpAndSettle();
    expect(find.byType(WishReadAsRow), findsNothing);
  });

  testWidgetsOnMonday('"Ändra" marks the word, and the text put right is '
      'the same wish still', (tester) async {
    // Put right it reads as a change of the week, which it is not.
    const wish = 'ta bort måndga';
    h.menu.parsed = reads(wish, const [
      WishSlip(typed: 'måndga', read: 'måndag'),
    ]);
    await h.pump(tester);
    await h.generate(tester, wish);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(WishReadAsRow),
        matching: find.text('Ändra'),
      ),
    );
    await tester.pumpAndSettle();

    final controller = field(tester);
    expect(controller.selection.textInside(controller.text), 'måndga');

    await h.generate(tester, 'ta bort måndag');
    await tester.pumpAndSettle();
    expect(h.menu.lastInput, 'ta bort måndag');
    expect(h.menu.generations, 2);
  });

  testWidgetsOnMonday('the row goes when the text is changed', (tester) async {
    await h.pump(tester);
    await h.generate(tester, wish);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '5 middagar, soppa');
    await tester.pumpAndSettle();
    expect(find.byType(WishReadAsRow), findsNothing);
  });
}
