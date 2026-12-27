/// BUT-2486 del 3: the calendar's verdict on each lunchbox. A box is judged
/// only by an allergen answer read for the week as it is now, so while one is
/// on its way, after a failed read, or when the dish cannot be found, the box
/// is "ej bedömd" — never drawn as safe.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/party_fixtures.dart';

const _nuts = UserAllergenPreferences(
  trackedAllergens: {'nötter'},
  trackedDietary: {},
);

Recipe _dish(String id, TriState nuts) {
  final base = RecipeFactory.build(id: id, title: id);
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: {'nötter': nuts},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

WeeklyMenuPlan _week(Map<BoxSlot, Lunchbox> boxes) => WeeklyMenuPlan.empty(
  userId: 'u1',
  date: DateTime(2026, 3, 2),
).copyWith(lunchboxes: boxes);

const _nutBox = Lunchbox(
  source: LunchboxSource.prepDay,
  recipeId: 'nuts',
  takerIds: ['kid'],
);
const _freeBox = Lunchbox(
  source: LunchboxSource.suggestion,
  recipeId: 'free',
  takerIds: ['kid'],
);

void main() {
  final dishes = {
    'nuts': _dish('nuts', TriState.contains),
    'free': _dish('free', TriState.free),
  };

  late List<Completer<MealAllergenScope>> reads;
  late WeeklyAllergenMarks marks;

  setUp(() {
    reads = [];
    marks = WeeklyAllergenMarks(
      resolve: (_) {
        final read = Completer<MealAllergenScope>();
        reads.add(read);
        return read.future;
      },
      recipeFor: (id) => dishes[id],
      onChanged: () {},
      scopeOn: () => true,
    );
  });

  /// The kid taking the box avoids nuts; nobody else does.
  MealAllergenScope kidAvoidsNuts(Iterable<DayOfWeek> days) =>
      MealAllergenScope(
        household: UserAllergenPreferences.none,
        byLunchbox: {
          for (final d in days)
            BoxSlots.lunch(d): const LunchboxTakerPrefs(_nuts, alone: true),
        },
      );

  test(
    'every box is unjudged until the first answer arrives, then judged',
    () async {
      final week = _week({
        BoxSlots.lunch(DayOfWeek.tue): _nutBox,
        BoxSlots.lunch(DayOfWeek.wed): _freeBox,
      });
      marks.refresh(week);
      expect(
        marks.lunchboxVerdict(week, DayOfWeek.tue),
        LunchboxVerdict.unjudged,
      );
      expect(
        marks.lunchboxVerdict(week, DayOfWeek.wed),
        LunchboxVerdict.unjudged,
      );

      reads.single.complete(kidAvoidsNuts([DayOfWeek.tue, DayOfWeek.wed]));
      await pumpEventQueue();
      marks.refresh(week);

      expect(
        marks.lunchboxVerdict(week, DayOfWeek.tue),
        LunchboxVerdict.unsafe,
      );
      expect(marks.lunchboxVerdict(week, DayOfWeek.wed), LunchboxVerdict.safe);
      expect(marks.lunchboxVerdict(week, DayOfWeek.thu), isNull);
    },
  );

  test('a dish missing from the library is unjudged, not safe', () async {
    final week = _week({
      BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
        source: LunchboxSource.prepDay,
        recipeId: 'gone',
        takerIds: ['kid'],
      ),
    });
    marks.refresh(week);
    reads.single.complete(kidAvoidsNuts([DayOfWeek.tue]));
    await pumpEventQueue();
    marks.refresh(week);

    expect(
      marks.lunchboxVerdict(week, DayOfWeek.tue),
      LunchboxVerdict.unjudged,
    );
  });

  test('a failed re-read leaves every box unjudged rather than keeping the '
      'last answer', () async {
    final week = _week({BoxSlots.lunch(DayOfWeek.wed): _freeBox});
    marks.refresh(week);
    reads.single.complete(kidAvoidsNuts([DayOfWeek.wed]));
    await pumpEventQueue();
    marks.refresh(week);
    expect(marks.lunchboxVerdict(week, DayOfWeek.wed), LunchboxVerdict.safe);

    marks.invalidate();
    marks.refresh(week);
    reads.last.completeError(Exception('offline'));
    await pumpEventQueue();
    marks.refresh(week);

    expect(reads, hasLength(2));
    expect(
      marks.lunchboxVerdict(week, DayOfWeek.wed),
      LunchboxVerdict.unjudged,
    );
  });

  test('a changed box is unjudged until its own answer arrives, so the old '
      "takers' verdict never stands in for the new ones", () async {
    final before = _week({BoxSlots.lunch(DayOfWeek.wed): _freeBox});
    marks.refresh(before);
    reads.single.complete(kidAvoidsNuts([DayOfWeek.wed]));
    await pumpEventQueue();
    marks.refresh(before);
    expect(marks.lunchboxVerdict(before, DayOfWeek.wed), LunchboxVerdict.safe);

    final after = _week({
      BoxSlots.lunch(DayOfWeek.wed): const Lunchbox(
        source: LunchboxSource.suggestion,
        recipeId: 'free',
        takerIds: ['grandma'],
      ),
    });
    marks.refresh(after);

    expect(reads, hasLength(2));
    expect(
      marks.lunchboxVerdict(after, DayOfWeek.wed),
      LunchboxVerdict.unjudged,
    );
  });

  test('a week that changes and comes back before the new answer lands is '
      'unjudged, not judged by the takerless stand-in', () async {
    final week = _week({BoxSlots.lunch(DayOfWeek.tue): _nutBox});
    marks.refresh(week);
    // Scoped by meal too, so the stand-in drops the takers' answer.
    reads.single.complete(
      MealAllergenScope(
        household: UserAllergenPreferences.none,
        byMeal: {
          (DayOfWeek.mon, MealSlot.middag): UserAllergenPreferences.none,
        },
        byLunchbox: {
          BoxSlots.lunch(DayOfWeek.tue): const LunchboxTakerPrefs(
            _nuts,
            alone: true,
          ),
        },
      ),
    );
    await pumpEventQueue();
    marks.refresh(week);
    expect(marks.lunchboxVerdict(week, DayOfWeek.tue), LunchboxVerdict.unsafe);

    // "Ingen matlåda", then Ångra, before the read for the boxless week.
    marks.refresh(_week(const {}));
    marks.refresh(week);

    expect(
      marks.lunchboxVerdict(week, DayOfWeek.tue),
      LunchboxVerdict.unjudged,
    );
  });

  group('the scope key', () {
    final base = _week({BoxSlots.lunch(DayOfWeek.tue): _nutBox});
    String key(WeeklyMenuPlan p) =>
        WeeklyAllergenMarks.keyFor(p, scopeOn: true);

    test('changes when a box is added, moved, or changes source, dish or '
        'takers', () {
      final variants = [
        _week(const {}),
        base,
        _week({BoxSlots.lunch(DayOfWeek.wed): _nutBox}),
        _week({
          BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
            source: LunchboxSource.suggestion,
            recipeId: 'nuts',
            takerIds: ['kid'],
          ),
        }),
        _week({
          BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
            source: LunchboxSource.prepDay,
            recipeId: 'free',
            takerIds: ['kid'],
          ),
        }),
        _week({
          BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
            source: LunchboxSource.prepDay,
            recipeId: 'nuts',
            takerIds: ['kid', 'mom'],
          ),
        }),
      ];
      expect(variants.map(key).toSet(), hasLength(variants.length));
    });

    test('changes when a dish gets a swap on one person\'s portion', () {
      WeeklyMenuPlan dish(List<EntryVariant> variants) => base.copyWith(
        entries: [
          WeeklyMenuPlanEntry(
            id: 'e',
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'nuts',
            recipeTitle: 'nuts',
            variants: variants,
          ),
        ],
      );
      const swap = EntryVariant(
        ingredientIndex: 0,
        lineHash: 'aaaaaaaaaaaaaaaa',
        chosen: 'solrosfrön',
        kind: EntryVariantKind.portionSwap,
        reasonKey: 'nötter',
      );
      expect(key(dish(const [swap])), isNot(key(dish(const []))));
    });

    test('does not change with the order takers were ticked in, or with the '
        'number of boxes', () {
      final reordered = _week({
        BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
          source: LunchboxSource.prepDay,
          recipeId: 'nuts',
          portions: 4,
          takerIds: ['mom', 'kid'],
        ),
      });
      final sorted = _week({
        BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
          source: LunchboxSource.prepDay,
          recipeId: 'nuts',
          takerIds: ['kid', 'mom'],
        ),
      });
      expect(key(reordered), key(sorted));
    });

    test('same-week leftovers key on the middag they follow', () {
      const box = Lunchbox(
        source: LunchboxSource.leftovers,
        fromDay: DayOfWeek.mon,
      );
      WeeklyMenuPlan withMiddag(String recipeId) =>
          _week({BoxSlots.lunch(DayOfWeek.tue): box}).copyWith(
            entries: [
              WeeklyMenuPlanEntry.create(
                day: DayOfWeek.mon,
                slot: MealSlot.middag,
                recipeId: recipeId,
                recipeTitle: recipeId,
              ),
            ],
          );
      expect(key(withMiddag('nuts')), isNot(key(withMiddag('free'))));
    });
  });

  group('boxes at middag and övrigt', () {
    const monMiddag = (day: DayOfWeek.mon, slot: MealSlot.middag);
    const monLunch = (day: DayOfWeek.mon, slot: MealSlot.lunch);
    const monOvrigt = (day: DayOfWeek.mon, slot: MealSlot.ovrigt);

    test('a box that moves from lunch to middag is read again, and each '
        'meal keeps its own verdict', () async {
      final atLunch = _week({monLunch: _nutBox, monOvrigt: _freeBox});
      marks.refresh(atLunch);
      reads.single.complete(
        MealAllergenScope(
          household: UserAllergenPreferences.none,
          byLunchbox: {
            monLunch: const LunchboxTakerPrefs(_nuts, alone: true),
            monMiddag: const LunchboxTakerPrefs(_nuts, alone: true),
          },
        ),
      );
      await pumpEventQueue();
      marks.refresh(atLunch);
      expect(marks.boxVerdict(atLunch, monLunch), LunchboxVerdict.unsafe);
      expect(marks.boxVerdict(atLunch, monOvrigt), LunchboxVerdict.safe);
      expect(marks.boxVerdict(atLunch, monMiddag), isNull);

      final atMiddag = _week({monMiddag: _nutBox, monOvrigt: _freeBox});
      marks.refresh(atMiddag);

      expect(reads, hasLength(2), reason: 'the move changed the scope key');
      expect(
        marks.boxVerdict(atMiddag, monMiddag),
        LunchboxVerdict.unjudged,
        reason: 'the old answer does not stand in for the moved box',
      );
      expect(marks.boxVerdict(atMiddag, monLunch), isNull);
    });

    test('the scope key tells a box at lunch, middag and övrigt apart', () {
      String key(BoxSlot at) => WeeklyAllergenMarks.keyFor(
        _week({at: _nutBox}),
        scopeOn: true,
      );

      expect({key(monLunch), key(monMiddag), key(monOvrigt)}, hasLength(3));
    });

    test(
      'an unresolved dish at middag is unjudged once the answer is in',
      () async {
        const unknown = Lunchbox(
          source: LunchboxSource.suggestion,
          recipeId: 'gone',
          takerIds: ['kid'],
        );
        final week = _week({monMiddag: unknown, monOvrigt: _nutBox});
        marks.refresh(week);
        reads.single.complete(
          MealAllergenScope(
            household: UserAllergenPreferences.none,
            byLunchbox: {
              monOvrigt: const LunchboxTakerPrefs(_nuts, alone: true),
            },
          ),
        );
        await pumpEventQueue();
        marks.refresh(week);

        expect(marks.boxVerdict(week, monMiddag), LunchboxVerdict.unjudged);
        expect(marks.boxVerdict(week, monOvrigt), LunchboxVerdict.unsafe);
      },
    );
  });

  test('a guest\'s need marks the box before the household is read and when '
      'who takes it eats anything; an unknown one is never safe', () async {
    dishes['unread'] = _dish('unread', TriState.unknown);
    addTearDown(() => dishes.remove('unread'));
    const unreadBox = Lunchbox(
      source: LunchboxSource.prepDay,
      recipeId: 'unread',
    );
    LunchboxVerdict? on(WeeklyMenuPlan week, DayOfWeek day) =>
        marks.lunchboxVerdict(week, day);
    // A need ends with its day, so the week lies ahead.
    final week =
        partyWeek(
          parties: {DayOfWeek.tue: nutFree, DayOfWeek.wed: nutFree},
        ).copyWith(
          lunchboxes: {
            BoxSlots.lunch(DayOfWeek.mon): _nutBox,
            BoxSlots.lunch(DayOfWeek.tue): _nutBox,
            BoxSlots.lunch(DayOfWeek.wed): unreadBox,
          },
        );

    marks.refresh(week);
    expect(on(week, DayOfWeek.tue), LunchboxVerdict.unsafe);
    expect(on(week, DayOfWeek.wed), LunchboxVerdict.unjudged);
    expect(on(week, DayOfWeek.mon), LunchboxVerdict.unjudged);

    reads.single.complete(
      MealAllergenScope(household: UserAllergenPreferences.none),
    );
    await pumpEventQueue();
    marks.refresh(week);
    expect(on(week, DayOfWeek.tue), LunchboxVerdict.unsafe);
    expect(on(week, DayOfWeek.wed), LunchboxVerdict.unjudged);
    expect(on(week, DayOfWeek.mon), LunchboxVerdict.safe);
  });
}
