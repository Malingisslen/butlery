/// What a tap on the "Vad vill du ändra?" card writes, the snackbar after
/// it and its Ångra (V-53).
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/viewmodels/menu/manual_add_check.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';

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

  final lasagne = weRecipe('Lasagne');
  final pasta = weRecipe(
    'Laxpasta',
    tags: {'pasta-dish'},
    allergens: {'mjölk': TriState.free, 'nötter': TriState.free},
  );
  final nutty = weRecipe('Gryta', allergens: {'nötter': TriState.contains});
  final tacos = weRecipe('Tacos');
  final lentils = weRecipe(
    'Linsgryta',
    allergens: {'mjölk': TriState.free, 'nötter': TriState.free},
  );
  final soup = weRecipe('Soppa', allergens: {'nötter': TriState.free});
  final library = [lasagne, pasta, nutty, tacos, soup, lentils];
  final milkScope = MealAllergenScope(household: weAvoidsMilk);

  List<WeeklyMenuPlanEntry> two() => [
    weDish(DayOfWeek.tue, 'Lasagne'),
    weDish(DayOfWeek.fri, 'Soppa'),
  ];

  void weTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await withClock(Clock.fixed(hhNow), () => body(tester));
    });
  }

  void verifyReplaced(WeekEditRig rig, int times, {String? recipeId}) {
    verify(
      () => rig.service.replaceEntryRecipe(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
        recipeId: recipeId ?? any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    ).called(times);
  }

  weTest('Byt writes once; the snackbar names the swap and Ångra puts the '
      'old dish back', (tester) async {
    final rig = await pumpWeekEdit(
      tester,
      hhWeek(two(), household: null),
      library: library,
      scope: milkScope,
    );
    await weSend(tester, 'byt tisdag till pasta');

    await tester.tap(find.text('Byt'));
    await tester.pumpAndSettle();

    verifyReplaced(rig, 1, recipeId: 'Laxpasta');
    expect(
      find.text('Tisdag: Laxpasta i stället för Lasagne'),
      findsOneWidget,
    );
    expect(find.textContaining('Byter Tisdag'), findsNothing);
    expect(rig.week.plan!.entries.first.recipeId, 'Laxpasta');

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    verifyReplaced(rig, 1, recipeId: 'Lasagne');
    expect(rig.week.plan!.entries.first.recipeId, 'Lasagne');
    expect(
      find.text('Ångrat: Lasagne är tillbaka på tisdag'),
      findsOneWidget,
    );
  });

  weTest('without allergens in memory Byt opens the manual-add check '
      'first, and Avbryt writes nothing', (tester) async {
    final rig = await pumpWeekEdit(
      tester,
      hhWeek(two(), household: null),
      library: library,
      findingsFor: (recipes) async => [
        ManualAddFinding(
          recipe: recipes.single,
          containsAllergens: const ['mjölk'],
          uncheckedAllergens: const [],
          disliked: false,
        ),
      ],
    );
    await weSend(tester, 'byt tisdag till pasta');

    await tester.tap(find.text('Byt'));
    await tester.pumpAndSettle();

    expect(find.text('Lägg till ändå?'), findsOneWidget);
    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();
    verifyNever(
      () => rig.service.replaceEntryRecipe(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    );

    await tester.tap(find.text('Byt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lägg till ändå'));
    await tester.pumpAndSettle();

    verifyReplaced(rig, 1);
  });

  weTest('Ändra sets the count and Ångra gives back the old value', (
    tester,
  ) async {
    final rig = await pumpWeekEdit(
      tester,
      hhWeek(
        two(),
        household: null,
      ).copyWith(
        eaterCounts: {
          DayOfWeek.sat: {MealSlot.middag: 4},
        },
      ),
      library: library,
      scope: milkScope,
    );
    await weSend(tester, 'vi blir 6 på lördag');

    await tester.tap(find.text('Ändra'));
    await tester.pumpAndSettle();

    expect(rig.week.plan!.eaterCountFor(DayOfWeek.sat, MealSlot.middag), 6);
    expect(find.text('Lördag middag: 6 äter'), findsOneWidget);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    expect(rig.week.plan!.eaterCountFor(DayOfWeek.sat, MealSlot.middag), 4);
    expect(find.text('Ångrat: 4 äter på lördag'), findsOneWidget);
  });

  weTest('Ta bort removes the dish and Ångra restores it with its '
      'lunchboxes', (tester) async {
    final rig = await pumpWeekEdit(
      tester,
      hhWeek(two(), household: null),
      library: library,
      scope: milkScope,
    );
    await weSend(tester, 'ta bort fredag');

    await tester.tap(find.text('Ta bort'));
    await tester.pumpAndSettle();

    expect(find.text('Fredag: Soppa togs bort'), findsOneWidget);
    expect(rig.week.plan!.entries.map((e) => e.id), ['e-tue']);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    verify(
      () => rig.service.restoreEntry(
        plan: any(named: 'plan'),
        entry: any(named: 'entry', that: isA<WeeklyMenuPlanEntry>()),
        lunchboxes: any(named: 'lunchboxes'),
      ),
    ).called(1);
    expect(rig.week.plan!.entries.map((e) => e.id), contains('e-fri'));
  });

  weTest('"utan nötter": Ja, then Byt swaps the dish with nuts, shows '
      'Ångra and goes on to the next dish', (tester) async {
    final rig = await pumpWeekEdit(
      tester,
      hhWeek([
        weDish(DayOfWeek.tue, 'Gryta'),
        weDish(DayOfWeek.wed, 'Tacos'),
      ], household: null),
      library: library,
      scope: milkScope,
    );
    await weSend(tester, 'utan nötfritt');
    await tester.tap(find.text('Ja'));
    await tester.pumpAndSettle();
    expect(find.text('1 av 2'), findsOneWidget);

    await tester.tap(find.text('Byt'));
    await tester.pumpAndSettle();

    verifyReplaced(rig, 1);
    expect(find.textContaining('i stället för Gryta'), findsOneWidget);
    expect(find.text('Ångra'), findsOneWidget);
    expect(find.text('2 av 2'), findsOneWidget);
    expect(find.textContaining('Byter Onsdag: Tacos'), findsOneWidget);
  });

  weTest('with no safe dish to swap in the card says so and Hoppa över moves '
      'on', (tester) async {
    await pumpWeekEdit(
      tester,
      hhWeek([weDish(DayOfWeek.wed, 'Tacos')], household: null),
      library: [tacos, nutty],
      scope: milkScope,
    );

    await weSend(tester, 'utan nötfritt');
    await tester.tap(find.text('Ja'));
    await tester.pumpAndSettle();

    expect(
      find.text('Jag hittar inget säkert byte för Onsdag: Tacos.'),
      findsOneWidget,
    );
    expect(find.text('Hoppa över'), findsOneWidget);
  });

  weTest('a refused save shows no snackbar and no Ångra', (tester) async {
    final rig = await pumpWeekEdit(
      tester,
      hhWeek(two(), household: null),
      library: library,
      scope: milkScope,
    );
    when(
      () => rig.service.removeEntry(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
      ),
    ).thenThrow(StateError('refused'));
    await weSend(tester, 'ta bort fredag');

    await tester.tap(find.text('Ta bort'));
    await tester.pumpAndSettle();

    expect(find.text('Ångra'), findsNothing);
    expect(find.text('Fredag: Soppa togs bort'), findsNothing);
  });

  weTest('the list band shows while the snackbar does, only on a week that '
      'is on a list', (tester) async {
    await pumpWeekEdit(
      tester,
      hhWeek(two(), household: null),
      library: library,
      scope: milkScope,
      onShoppingList: true,
    );
    expect(find.text('Inköpslistan räknar om'), findsNothing);
    await weSend(tester, 'ta bort fredag');

    await tester.tap(find.text('Ta bort'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Inköpslistan räknar om'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('Inköpslistan räknar om'), findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();

    expect(find.text('Inköpslistan räknar om'), findsNothing);
  });

  weTest('no band on a week that is not on a list', (tester) async {
    await pumpWeekEdit(
      tester,
      hhWeek(two(), household: null),
      library: library,
      scope: milkScope,
    );
    await weSend(tester, 'ta bort fredag');
    await tester.tap(find.text('Ta bort'));
    await tester.pumpAndSettle();

    expect(find.text('Inköpslistan räknar om'), findsNothing);
  });

  group('on a household week', () {
    weTest('Ångra of a swap that someone else changed goes through '
        'undoOrOffer: "Lägg tillbaka"', (tester) async {
      final plan = hhWeek(two());
      final rig = await pumpWeekEdit(
        tester,
        plan,
        library: library,
        scope: milkScope,
      );
      await weSend(tester, 'byt tisdag till pasta');
      await tester.tap(find.text('Byt'));
      await tester.pumpAndSettle();
      verifyReplaced(rig, 1);

      await rig.otherSaves(
        tester,
        plan.copyWith(entries: [weDish(DayOfWeek.tue, 'Tacos'), two().last]),
      );
      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();

      verifyNever(
        () => rig.service.replaceEntryRecipe(
          plan: any(named: 'plan'),
          entryId: any(named: 'entryId'),
          recipeId: any(named: 'recipeId'),
          recipeTitle: any(named: 'recipeTitle'),
          recipeImageUrl: any(named: 'recipeImageUrl'),
        ),
      );
      expect(
        find.text('Veckan hade ändrats, så Ångra gick inte.'),
        findsOneWidget,
      );
      expect(find.text('Lägg tillbaka'), findsOneWidget);
    });

    weTest('Ångra of a count that someone else changed says the week had '
        'changed, without a button', (tester) async {
      final plan = hhWeek(two());
      final rig = await pumpWeekEdit(
        tester,
        plan,
        library: library,
        scope: milkScope,
      );
      await weSend(tester, 'vi blir 6 på lördag');
      await tester.tap(find.text('Ändra'));
      await tester.pumpAndSettle();

      await rig.otherSaves(
        tester,
        plan.copyWith(
          eaterCounts: {
            DayOfWeek.sat: {MealSlot.middag: 3},
          },
        ),
      );
      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();

      expect(
        find.text('Veckan hade ändrats, så Ångra gick inte.'),
        findsOneWidget,
      );
      expect(find.text('Lägg tillbaka'), findsNothing);
    });
  });
}
