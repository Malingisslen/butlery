/// BUT-2540: "Laga något annat" on an evening of leftovers and its Ångra,
/// what the calendar says about the evening, and what the receipt is told.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/viewmodels/menu/leftover_outcome.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import 'leftover_dinner_vm_harness.dart';

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _wed = DayOfWeek.wed;

ParsedMenuRequest _wish(String text) => MenuConstraintParser.parse(
  text,
  CodeLexiconProvider.lexicon,
  readsLeftovers: true,
);

void main() {
  final h = LeftoverVmHarness();

  setUpAll(LeftoverVmHarness.setUpAll);
  tearDownAll(LeftoverVmHarness.tearDownAll);
  tearDown(h.close);

  test('the evening gets the dish in one save, and Ångra gives exactly the '
      'earlier week back', () async {
    await h.open(stored: weekWithEvening());
    final before = h.picture();

    final rewind = await h.at(() => h.vm.replaceLeftoverEvening(_wed, spare));

    expect(h.saves, hasLength(1));
    expect(h.recipeOn(_wed), 'spare');
    expect(h.eveningOn(_wed), isNull);
    expect(h.recipeOn(_mon), 'stew');

    expect(await h.at(() => h.vm.rewindWeek(rewind!)), isTrue);
    expect(h.picture(), before);
    expect(h.vm.plan!.leftoverEvenings[_wed]!.dinner, LeftoverDinner.suggested);
  });

  test('Ångra does nothing once the week has been changed again', () async {
    await h.open(stored: weekWithEvening());
    final rewind = await h.at(() => h.vm.replaceLeftoverEvening(_wed, spare));
    await h.swap(_tue, fish);
    final changed = h.picture();

    expect(rewind!.armedOn(h.vm.plan), isFalse);
    expect(await h.at(() => h.vm.rewindWeek(rewind)), isFalse);
    expect(h.picture(), changed);
  });

  test('taking the leftovers out leaves the evening open, and no dish is put '
      'there', () async {
    await h.open(stored: weekWithEvening());
    final before = h.picture();

    final rewind = await h.at(() => h.vm.removeLeftoverEvening(_wed));

    expect(h.vm.plan!.isOccupied(_wed, MealSlot.middag), isFalse);
    expect(await h.at(() => h.vm.rewindWeek(rewind!)), isTrue);
    expect(h.picture(), before);
  });

  test('a day that is no evening of leftovers is left alone', () async {
    await h.open(stored: weekWithEvening());

    expect(
      await h.at(() => h.vm.replaceLeftoverEvening(_tue, spare)),
      isNull,
    );
    expect(h.saves, isEmpty);
  });

  test('Ångra keeps the marks of the latest suggestion', () async {
    await h.open();
    await h.suggest([stew, soup, bake]);
    final evening = h.vm.lastLeftovers.placed.single;
    final placed = [
      for (final e in h.vm.plan!.entries)
        if (h.vm.isRecentlyPlaced(e.id)) e.id,
    ];
    expect(placed, hasLength(2), reason: 'premise');

    final rewind = await h.at(
      () => h.vm.replaceLeftoverEvening(evening, spare),
    );
    await h.at(() => h.vm.rewindWeek(rewind!));

    expect(h.eveningOn(evening), isNotNull);
    expect(placed.every(h.vm.isRecentlyPlaced), isTrue);
  });

  group('the verdict in the calendar', () {
    test('is unjudged until the allergens are read', () async {
      await h.open(stored: weekWithEvening(), scopeArrives: false);

      expect(
        h.vm.leftoverEvening(_wed)!.verdict,
        LunchboxVerdict.unjudged,
      );
    });

    test('is that of those eating the evening', () async {
      await h.open(
        stored: weekWithEvening(),
        scope: MealAllergenScope(household: avoidsGluten),
      );

      final seen = h.vm.leftoverEvening(_wed)!;
      expect(seen.verdict, LunchboxVerdict.safe);
      expect(seen.fromDay, _mon);
      expect(h.vm.leftoverEvening(_tue), isNull);
    });
  });

  group('a changed eater count', () {
    test('on the evening is followed by its portions', () async {
      await h.open(stored: weekWithEvening());

      await h.at(() => h.vm.setEaterCount(_wed, MealSlot.middag, 1));

      expect(h.eveningOn(_wed)!.portions, 1);
      expect(h.vm.leftoverEvening(_wed)!.portions, 1);
    });

    test('on the first day cooks for both evenings', () async {
      await h.open(stored: weekWithEvening());
      expect(h.vm.cookedPortionsOf(h.entryOn(_mon), stew), 4);
      expect(h.vm.cookedPortionsOf(h.entryOn(_tue), soup), isNull);

      await h.at(() => h.vm.setEaterCount(_mon, MealSlot.middag, 1));

      expect(h.eveningOn(_wed)!.portions, 2);
      expect(h.vm.cookedPortionsOf(h.entryOn(_mon), stew), 3);
    });
  });

  group('what the receipt is told', () {
    test('the evening placed and the dish it took the place of', () async {
      await h.open();
      await h.suggest([stew, soup, bake]);

      final outcome = h.vm.lastLeftovers;
      expect(outcome.placed, h.vm.plan!.leftoverEvenings.keys.toSet());
      expect(outcome.placed, hasLength(1));
      expect(outcome.replacedRecipeIds, hasLength(1));
      expect(
        h.vm.plan!.entries.map((e) => e.recipeId),
        isNot(contains(outcome.replacedRecipeIds.single)),
      );
      expect(outcome.missesSome, isFalse);
    });

    test('a day asked for that no dish could give leftovers', () async {
      await h.open(library: [fish, spare]);
      await h.suggest(
        [fish, spare],
        request: _wish('rester på onsdag'),
      );

      expect(h.vm.lastLeftovers.missingDays, {_wed});
      expect(h.vm.lastLeftovers.missesSome, isTrue);
      expect(h.vm.plan!.leftoverEvenings, isEmpty);
    });

    test('is forgotten by the next suggestion', () async {
      await h.open();
      await h.suggest([stew, soup, bake]);
      expect(h.vm.lastLeftovers.placed, isNotEmpty, reason: 'premise');

      await h.suggest(
        [fish],
        request: _wish('inga rester'),
        replace: true,
      );

      expect(h.vm.lastLeftovers, same(LeftoverOutcome.none));
    });
  });

  group('turned off in the usual week', () {
    test('no evening is suggested', () async {
      await h.open(wanted: false);
      await h.suggest([stew, soup, bake]);

      expect(h.vm.plan!.leftoverEvenings, isEmpty);
      expect(h.vm.plan!.entries, hasLength(3));
    });

    test('an evening the wish asks for is made all the same', () async {
      await h.open(wanted: false);
      await h.suggest(
        [stew, soup],
        request: _wish('rester på onsdag'),
      );

      expect(h.vm.plan!.leftoverEvenings.keys, [_wed]);
    });
  });

  test('allergens nobody could read give no evening', () async {
    await h.open(
      scope: MealAllergenScope(household: avoidsNothing, isComplete: false),
    );
    await h.suggest([stew, soup, bake]);

    expect(h.vm.plan!.leftoverEvenings, isEmpty);
    expect(h.vm.plan!.entries, hasLength(3));
  });
}
