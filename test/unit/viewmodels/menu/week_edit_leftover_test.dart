/// BUT-2540: "Vad vill du ändra?" knows an evening of leftovers as that day's
/// middag: it can be swapped and taken out, with an Ångra, and "utan X" finds
/// it.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/week_edit_viewmodel.dart';

import 'leftover_dinner_vm_harness.dart';

const _mon = DayOfWeek.mon;
const _wed = DayOfWeek.wed;

final _pudding = dish('pudding', 'Kålpudding');

void main() {
  final h = LeftoverVmHarness();
  late WeekEditViewModel field;

  setUpAll(LeftoverVmHarness.setUpAll);
  tearDownAll(LeftoverVmHarness.tearDownAll);
  tearDown(() async {
    field.dispose();
    await h.close();
  });

  Future<void> open({List<Recipe>? library, MealAllergenScope? scope}) async {
    final recipes = library ?? [stew, soup, bake, _pudding];
    await h.open(stored: weekWithEvening(), library: recipes);
    field = WeekEditViewModel(
      week: h.vm,
      loadLexicon: () => const CodeLexiconProvider().load(),
      recipes: () => recipes,
      scope: () => scope ?? MealAllergenScope(household: avoidsNothing),
      random: Random.new,
    );
  }

  Future<WeekEditApplied?> typed(String text) => h.at(() async {
    await field.submit(text);
    return field.apply();
  });

  test('a swap cooks the dish instead, and Ångra brings the leftovers '
      'back', () async {
    await open();
    final before = h.picture();

    await h.at(() => field.submit('byt onsdag till kålpudding'));
    final preview = field.preview as SwapPreview;
    expect(preview.entry.recipeId, 'stew');
    expect(preview.entry.day, _wed);
    expect(preview.currentTitle, 'Linsgryta');

    final applied = (await h.at(field.apply))!;
    expect(h.recipeOn(_wed), 'pudding');
    expect(h.eveningOn(_wed), isNull);
    expect(h.recipeOn(_mon), 'stew', reason: 'the first evening stands');
    expect(applied.leftAsIs(h.vm.plan!), isTrue);

    expect(await h.at(() => field.undo(applied)), isTrue);
    expect(h.picture(), before);
  });

  test('taking it out leaves the day open, and Ångra puts it back', () async {
    await open();
    final before = h.picture();

    final applied = await typed('ta bort onsdag');

    expect(applied, isA<RemoveApplied>());
    expect(h.vm.plan!.isOccupied(_wed, MealSlot.middag), isFalse);
    expect(await h.at(() => field.undo(applied!)), isTrue);
    expect(h.picture(), before);
  });

  test('Ångra is refused once the week has changed', () async {
    await open();
    final applied = (await typed('ta bort onsdag'))!;

    await h.swap(_mon, bake);

    expect(applied.leftAsIs(h.vm.plan!), isFalse);
    expect(await h.at(() => field.undo(applied)), isFalse);
  });

  group('"utan gluten"', () {
    final wheat = dish('stew', 'Linsgryta', gluten: TriState.contains);

    test('lists the first evening and the leftovers', () async {
      await open(library: [wheat, soup, spare]);

      await h.at(() => field.submit('utan gluten'));

      final list = field.avoidQueue!.list;
      expect(list.containing.map((e) => e.day), [_mon, _wed]);
      expect(field.avoidQueue!.total, 2);
    });

    test('is done with the leftovers once the first evening is another '
        'dish', () async {
      await open(library: [wheat, soup, spare]);
      await h.at(() => field.submit('utan gluten'));

      await h.at(field.apply);

      expect(h.recipeOn(_mon), 'spare');
      expect(field.avoidQueue, isNull);
      expect((field.preview as AvoidPreview).containing, isEmpty);
    });

    test('does not ask about an evening that is leftovers of the new dish '
        'now', () async {
      await open(library: [wheat, soup, dish('chili', 'Chiligryta')]);
      await h.at(() => field.submit('utan gluten'));

      await h.at(field.apply);

      expect(h.recipeOn(_mon), 'chili');
      expect(h.eveningOn(_wed), isNotNull, reason: 'premise');
      expect(field.avoidQueue, isNull);
    });

    test(
      'goes on to the leftovers when the first evening is skipped',
      () async {
        await open(library: [wheat, soup, spare]);
        await h.at(() => field.submit('utan gluten'));

        field.skipQueued();

        expect((field.preview as SwapPreview).entry.day, _wed);
        await h.at(field.apply);
        expect(h.recipeOn(_wed), 'spare');
        expect(h.eveningOn(_wed), isNull);
      },
    );
  });
}
