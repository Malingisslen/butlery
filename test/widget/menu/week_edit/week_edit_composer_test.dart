/// The "Vad vill du ändra?" field at the top of the Kalender week (V-53):
/// when it shows, what its cards say and that reading a sentence writes
/// nothing.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

import '../../../test_support/base_unit_test.dart';
import '../household_week_harness.dart';
import 'week_edit_harness.dart';

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    weRegisterFallbacks();
  });

  setUp(weSetUpVoice);
  tearDown(weTearDownVoice);

  final nutty = weRecipe('Lasagne', allergens: {'nötter': TriState.contains});
  final milky = weRecipe(
    'Laxpasta',
    tags: {'pasta-dish'},
    allergens: {'mjölk': TriState.contains, 'nötter': TriState.free},
  );
  final safe1 = weRecipe(
    'Penne',
    tags: {'pasta-dish'},
    allergens: {'mjölk': TriState.free, 'nötter': TriState.free},
  );
  final safe2 = weRecipe(
    'Spaghetti',
    tags: {'pasta-dish'},
    allergens: {'mjölk': TriState.free, 'nötter': TriState.free},
  );
  final unchecked = weRecipe('Tacos');
  final soup = weRecipe('Soppa', allergens: {'nötter': TriState.free});
  final library = [nutty, milky, safe1, safe2, unchecked, soup];
  final week = hhWeek([
    weDish(DayOfWeek.tue, 'Lasagne'),
    weDish(DayOfWeek.wed, 'Tacos'),
    weDish(DayOfWeek.fri, 'Soppa'),
  ], household: null);
  final milkScope = MealAllergenScope(household: weAvoidsMilk);

  void weTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await withClock(Clock.fixed(hhNow), () => body(tester));
    });
  }

  group('when the field shows', () {
    weTest('on a partly filled and a full week in Kalender', (tester) async {
      await pumpWeekEdit(tester, week);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Byt tisdag till pasta'), findsOneWidget);
    });

    weTest('not on an empty week', (tester) async {
      await pumpWeekEdit(tester, hhWeek(const [], household: null));
      expect(find.byType(TextField), findsNothing);
    });

    weTest('not in Lista', (tester) async {
      await pumpWeekEdit(tester, week, asList: true);
      expect(find.byType(TextField), findsNothing);
    });

    weTest('not on a live menu', (tester) async {
      await pumpWeekEdit(tester, week, liveMenu: true);
      expect(find.byType(TextField), findsNothing);
    });

    weTest('not under the open wish box', (tester) async {
      await pumpWeekEdit(tester, week, hidden: true);
      expect(find.byType(TextField), findsNothing);
    });

    weTest('not for a teen on the household week', (tester) async {
      await pumpWeekEdit(tester, hhWeek(week.entries), adult: false);
      expect(find.byType(TextField), findsNothing);
    });

    weTest('not on a week that has passed', (tester) async {
      await withClock(Clock.fixed(DateTime(2026, 12, 15)), () async {
        await pumpWeekEdit(tester, week);
        expect(find.byType(TextField), findsNothing);
      });
    });
  });

  group('the input', () {
    weTest('has a mic when empty and a send button with text', (
      tester,
    ) async {
      await pumpWeekEdit(tester, week);
      expect(find.byIcon(ButleryIcons.mic), findsOneWidget);
      expect(find.byIcon(ButleryIcons.send), findsNothing);

      await tester.enterText(find.byType(TextField), 'byt tisdag');
      await tester.pump();

      expect(find.byIcon(ButleryIcons.send), findsOneWidget);
      expect(find.byIcon(ButleryIcons.mic), findsNothing);
    });

    weTest('is not rebuilt per keystroke', (tester) async {
      await pumpWeekEdit(tester, week);
      final input = tester.element(find.byType(TextField));
      final searchBox = tester.widget(find.byType(ButlerySearchBox));

      await tester.enterText(find.byType(TextField), 'b');
      await tester.enterText(find.byType(TextField), 'by');
      await tester.enterText(find.byType(TextField), 'byt');
      await tester.pump();

      expect(tester.element(find.byType(TextField)), same(input));
      expect(tester.widget(find.byType(ButlerySearchBox)), same(searchBox));
    });

    weTest('Enter reads the sentence like the send button', (tester) async {
      await pumpWeekEdit(tester, week, library: library, scope: milkScope);
      await tester.enterText(find.byType(TextField), 'ta bort fredag');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(find.text('Tar bort Fredag: Soppa'), findsOneWidget);
    });
  });

  group('the card', () {
    weTest('names the swap and changes nothing until a tap', (tester) async {
      final rig = await pumpWeekEdit(
        tester,
        week,
        library: library,
        scope: milkScope,
      );

      await weSend(tester, 'byt tisdag till pasta');

      expect(find.textContaining('Byter Tisdag: Lasagne →'), findsOneWidget);
      expect(find.text('Inget ändras förrän du trycker.'), findsOneWidget);
      verifyNever(
        () => rig.service.replaceEntryRecipe(
          plan: any(named: 'plan'),
          entryId: any(named: 'entryId'),
          recipeId: any(named: 'recipeId'),
          recipeTitle: any(named: 'recipeTitle'),
          recipeImageUrl: any(named: 'recipeImageUrl'),
        ),
      );
    });

    weTest('Visa andra lists the dishes; the milk dish warns and says Byt '
        'ändå, without naming anyone', (tester) async {
      await pumpWeekEdit(tester, week, library: library, scope: milkScope);
      await weSend(tester, 'byt tisdag till pasta');
      expect(find.text('Byt'), findsOneWidget);
      expect(find.textContaining('som någon hemma undviker'), findsNothing);

      await tester.tap(find.text('Visa andra'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('week-edit-candidate-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('week-edit-candidate-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('week-edit-candidate-2')),
        findsOneWidget,
      );
      expect(find.text('Dölj andra'), findsOneWidget);

      await tester.tap(find.text('Laxpasta'));
      await tester.pumpAndSettle();

      expect(
        find.text('Innehåller mjölk, som någon hemma undviker'),
        findsOneWidget,
      );
      expect(find.text('Byt ändå'), findsOneWidget);
      expect(find.textContaining('Malin'), findsNothing);
      expect(find.textContaining('Erik'), findsNothing);
    });

    weTest('without allergens in memory there is no safety line', (
      tester,
    ) async {
      await pumpWeekEdit(tester, week, library: library);
      await weSend(tester, 'byt tisdag till pasta');

      expect(find.textContaining('som någon hemma undviker'), findsNothing);
      expect(find.text('Byt'), findsOneWidget);
    });

    weTest('a dish nobody has is "ingen träff" with three suggestions and '
        'writes nothing', (tester) async {
      final rig = await pumpWeekEdit(
        tester,
        week,
        library: library,
        scope: milkScope,
      );

      await weSend(tester, 'byt tisdag till sushi');

      expect(
        find.text(
          'Jag hittar ingen rätt som matchar ”sushi” bland dina recept.',
        ),
        findsOneWidget,
      );
      expect(find.byType(ActionChip), findsAtLeastNWidgets(1));
      expect(find.text('Byt'), findsNothing);
      verifyNever(
        () => rig.service.saveRevision(any(), previous: any(named: 'previous')),
      );
    });

    weTest('a sentence that is not a change says so, with examples that '
        'fill the field', (tester) async {
      await pumpWeekEdit(tester, week, library: library);

      await weSend(tester, 'gör det lite godare');

      expect(find.text('Jag förstod inte.'), findsOneWidget);
      expect(
        find.text('Prova till exempel: Byt tisdag till pasta'),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(ActionChip, 'Ta bort fredag'));
      await tester.pumpAndSettle();

      expect(find.text('Tar bort Fredag: Soppa'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Ta bort fredag',
      );
    });

    weTest('the send button always shows a card', (tester) async {
      await pumpWeekEdit(tester, week, library: library);
      for (final text in [
        'gör det lite godare',
        'byt tisdag till pasta',
        'byt måndag till pasta',
        'byt tisdag till sushi',
        'abc',
      ]) {
        await weSend(tester, text);
        expect(find.byType(Card), findsOneWidget, reason: text);
      }
    });

    weTest('a count says who eats', (tester) async {
      await pumpWeekEdit(tester, week, library: library);

      await weSend(tester, 'vi blir 6 på lördag');

      expect(find.text('Lördag middag: 6 äter'), findsOneWidget);
      expect(find.text('Ändra'), findsOneWidget);
    });
  });

  group('"utan"', () {
    weTest('"utan nötfritt" asks first; Nej says it did not understand', (
      tester,
    ) async {
      await pumpWeekEdit(tester, week, library: library, scope: milkScope);

      await weSend(tester, 'utan nötfritt');

      expect(find.text('Menade du utan nötter?'), findsOneWidget);
      expect(
        find.textContaining('och gissar inte på allergier.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Nej'));
      await tester.pumpAndSettle();

      expect(find.text('Jag förstod inte.'), findsOneWidget);
    });

    weTest('Ja swaps the dish with nuts, one at a time, and Hoppa över '
        'moves on', (tester) async {
      await pumpWeekEdit(tester, week, library: library, scope: milkScope);
      await weSend(tester, 'utan nötfritt');

      await tester.tap(find.text('Ja'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Byter Tisdag: Lasagne →'), findsOneWidget);
      expect(find.text('1 av 2'), findsOneWidget);

      await tester.tap(find.text('Hoppa över'));
      await tester.pumpAndSettle();

      expect(find.text('2 av 2'), findsOneWidget);
      expect(find.textContaining('Byter Onsdag: Tacos →'), findsOneWidget);
    });

    weTest('every dish free of it says so and closes with Okej', (
      tester,
    ) async {
      await pumpWeekEdit(
        tester,
        hhWeek([weDish(DayOfWeek.fri, 'Soppa')], household: null),
        library: library,
      );

      await weSend(tester, 'utan nötter');

      expect(
        find.text('Utan nötter: inga rätter i veckan innehåller nötter'),
        findsOneWidget,
      );
      await tester.tap(find.text('Okej'));
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsNothing);
    });

    weTest('a dish not checked for it is listed apart', (tester) async {
      await pumpWeekEdit(
        tester,
        hhWeek([
          weDish(DayOfWeek.wed, 'Tacos'),
          weDish(DayOfWeek.fri, 'Soppa'),
        ], household: null),
        library: library,
      );

      // The question first is a queue of swaps; the list is the end state.
      await weSend(tester, 'utan nötter');
      await tester.tap(find.text('Hoppa över'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('1 rätt är inte kontrollerad för nötter'),
        findsOneWidget,
      );
      expect(find.text('Onsdag: Tacos'), findsOneWidget);
    });
  });

  group('the machinery around it', () {
    weTest('a whole flow does no Firestore read', (tester) async {
      final rig = await pumpWeekEdit(
        tester,
        week,
        library: library,
        scope: milkScope,
      );
      clearInteractions(rig.service);

      await weSend(tester, 'byt tisdag till pasta');
      await tester.tap(find.text('Visa andra'));
      await tester.pumpAndSettle();
      await weSend(tester, 'ta bort fredag');

      verifyNever(() => rig.service.readWeek(any()));
    });

    weTest('large text wraps instead of overflowing', (tester) async {
      await pumpWeekEdit(
        tester,
        week,
        library: library,
        scope: milkScope,
        textScale: 2,
      );

      await weSend(tester, 'byt tisdag till pasta');
      await tester.tap(find.text('Visa andra'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    weTest('screen readers get the heading as a live region, named '
        'buttons and the arrow as "från … till …"', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpWeekEdit(tester, week, library: library, scope: milkScope);
      expect(find.bySemanticsLabel('Tala in veckomenyn'), findsOneWidget);

      await weSend(tester, 'byt tisdag till pasta');

      final heading = tester.getSemantics(
        find.bySemanticsLabel(RegExp('^Byter Tisdag från Lasagne till ')),
      );
      expect(heading.flagsCollection.isLiveRegion, isTrue);
      await tester.enterText(find.byType(TextField), 'x');
      await tester.pump();
      expect(find.bySemanticsLabel('Skicka'), findsOneWidget);
      handle.dispose();
    });
  });
}
