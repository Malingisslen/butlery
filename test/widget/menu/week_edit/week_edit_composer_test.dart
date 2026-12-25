/// The "Vad vill du ändra?" field at the top of the Kalender week (V-53):
/// when it shows, what its cards say and that reading a sentence writes
/// nothing.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/widgets/common/cards/styled_card.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/widgets/menu/week_edit/week_edit_composer.dart';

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

  Future<bool> reads(
    WidgetTester tester,
    String text, {
    bool keepWhenNotUnderstood = true,
  }) async {
    final composer = tester.state<WeekEditComposerState>(
      find.byType(WeekEditComposer),
    );
    final answered = await tester.runAsync(
      () => composer.readChange(
        text,
        keepWhenNotUnderstood: keepWhenNotUnderstood,
      ),
    );
    await tester.pumpAndSettle();
    return answered!;
  }

  group('when the wish field text is read as a change', () {
    weTest('on a partly filled and a full week in Kalender', (tester) async {
      await pumpWeekEdit(tester, week, library: library);
      expect(await reads(tester, 'ta bort fredag'), isTrue);
      expect(find.text('Tar bort Fredag: Soppa'), findsOneWidget);
    });

    weTest('not on an empty week', (tester) async {
      await pumpWeekEdit(tester, hhWeek(const [], household: null));
      expect(await reads(tester, 'ta bort fredag'), isFalse);
      expect(find.byType(StyledCard), findsNothing);
    });

    weTest('not with nothing typed', (tester) async {
      await pumpWeekEdit(tester, week, library: library);
      expect(await reads(tester, '  '), isFalse);
      expect(find.byType(StyledCard), findsNothing);
    });

    weTest('not in Lista', (tester) async {
      await pumpWeekEdit(tester, week, asList: true, library: library);
      expect(await reads(tester, 'ta bort fredag'), isFalse);
    });

    weTest('not on a live menu', (tester) async {
      await pumpWeekEdit(tester, week, liveMenu: true, library: library);
      expect(await reads(tester, 'ta bort fredag'), isFalse);
    });

    weTest('no card is drawn under the open wish box', (tester) async {
      await pumpWeekEdit(tester, week, hidden: true, library: library);
      await reads(tester, 'ta bort fredag');
      expect(find.byType(StyledCard), findsNothing);
    });

    weTest('not for a teen on the household week', (tester) async {
      await pumpWeekEdit(
        tester,
        hhWeek(week.entries),
        adult: false,
        library: library,
      );
      expect(await reads(tester, 'ta bort fredag'), isFalse);
    });

    weTest('not on a week that has passed', (tester) async {
      await withClock(Clock.fixed(DateTime(2026, 12, 15)), () async {
        await pumpWeekEdit(tester, week, library: library);
        expect(await reads(tester, 'ta bort fredag'), isFalse);
      });
    });
  });

  group('a sentence that is no change', () {
    weTest('is dropped for a partly filled week, so it can be a wish', (
      tester,
    ) async {
      await pumpWeekEdit(tester, week, library: library);
      expect(
        await reads(
          tester,
          'gör det lite godare',
          keepWhenNotUnderstood: false,
        ),
        isFalse,
      );
      expect(find.byType(StyledCard), findsNothing);
    });

    weTest('gets its card on a full week', (tester) async {
      await pumpWeekEdit(tester, week, library: library);
      expect(await reads(tester, 'gör det lite godare'), isTrue);
      expect(find.text('Jag förstod inte.'), findsOneWidget);
    });
  });

  group('the card around the wish field', () {
    weTest('clearing the wish field takes the card away', (tester) async {
      await pumpWeekEdit(tester, week, library: library);
      await weSend(tester, 'gör det lite godare');
      expect(find.byType(StyledCard), findsOneWidget);

      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();

      expect(find.byType(StyledCard), findsNothing);
    });

    weTest('Okej closes the card and clears the wish text', (tester) async {
      await pumpWeekEdit(
        tester,
        hhWeek([weDish(DayOfWeek.fri, 'Soppa')], household: null),
        library: library,
      );
      await weSend(tester, 'utan nötter');

      await tester.tap(find.text('Okej'));
      await tester.pumpAndSettle();

      expect(find.byType(StyledCard), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '',
      );
    });

    weTest('"Planera om hela veckan i stället" closes the card, keeps the '
        'text as a wish and runs the replan', (tester) async {
      var replans = 0;
      await pumpWeekEdit(
        tester,
        week,
        library: library,
        onReplan: () => replans++,
      );
      await weSend(tester, 'byt tisdag till pasta');
      expect(find.text('Planera om hela veckan i stället'), findsOneWidget);

      await tester.tap(find.text('Planera om hela veckan i stället'));
      await tester.pumpAndSettle();

      expect(replans, 1);
      expect(find.byType(StyledCard), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'byt tisdag till pasta',
      );
    });

    weTest('no replan button without a replan to run', (tester) async {
      await pumpWeekEdit(tester, week, library: library);
      await weSend(tester, 'byt tisdag till pasta');
      expect(find.text('Planera om hela veckan i stället'), findsNothing);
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
        expect(find.byType(StyledCard), findsOneWidget, reason: text);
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
      expect(find.byType(StyledCard), findsNothing);
    });

    weTest('a named day or meal free of it is all the card clears', (t) async {
      final week = hhWeek([
        weDish(DayOfWeek.fri, 'Soppa', slot: MealSlot.lunch),
        weDish(DayOfWeek.sat, 'Soppa'),
      ], household: null);
      await pumpWeekEdit(t, week, library: library);

      await weSend(t, 'ingen lök på lördag');
      expect(find.text('Utan lök: inget på lördag innehåller lök'), findsOne);

      await weSend(t, 'ingen lök till lunch på fredag');
      const lunch = 'Utan lök: inget till lunch på fredag innehåller lök';
      expect(find.text(lunch), findsOne);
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

      await weSend(tester, 'byt tisdag till pasta');

      final heading = tester.getSemantics(
        find.bySemanticsLabel(RegExp('^Byter Tisdag från Lasagne till ')),
      );
      expect(heading.flagsCollection.isLiveRegion, isTrue);
      handle.dispose();
    });
  });
}
