// BUT-2530: the pure half of Fyll i resten av veckan and Börja planera om —
// the week's state, what a suggestion may fill, and the Ångra arm.
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/menu/thrift_wish.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/leftover_wish.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

final _monday = DateTime(2026, 4, 13);
final _thursday = DateTime(2026, 4, 16, 9);
const _everyDay = {...DayOfWeek.values};

WeeklyMenuPlan _week({
  DateTime? start,
  List<WeeklyMenuPlanEntry> entries = const [],
  Map<BoxSlot, Lunchbox> lunchboxes = const {},
  Map<DayOfWeek, Map<MealSlot, int>> eaterCounts = const {},
  String? revId,
}) {
  final weekStart = IsoWeekUtils.weekStartOf(start ?? _monday);
  return WeeklyMenuPlan(
    id: IsoWeekUtils.weekIdFor('u1', weekStart),
    userId: 'u1',
    weekStartDate: weekStart,
    entries: entries,
    lunchboxes: lunchboxes,
    eaterCounts: eaterCounts,
    createdAt: DateTime(2026, 4, 1),
    updatedAt: DateTime(2026, 4, 1),
    revId: revId,
  );
}

WeeklyMenuPlanEntry _middag(DayOfWeek day, {String? recipeId}) =>
    WeeklyMenuPlanEntry(
      id: 'e-${day.name}',
      day: day,
      slot: MealSlot.middag,
      recipeId: recipeId ?? 'r-${day.name}',
      recipeTitle: day.name,
    );

const _leftovers = Lunchbox(
  source: LunchboxSource.leftovers,
  fromDay: DayOfWeek.mon,
  portions: 2,
);

void main() {
  group('stateOf', () {
    WeekFillState state(
      WeeklyMenuPlan? plan, {
      DateTime? now,
      Set<DayOfWeek> dinnerDays = _everyDay,
      Set<DayOfWeek> lunchboxDays = const {},
    }) => WeekFillRest.stateOf(
      plan,
      now: now ?? _thursday,
      dinnerDays: dinnerDays,
      lunchboxDays: lunchboxDays,
    );

    test('a week that was not read is unknown', () {
      expect(state(null), WeekFillState.unknown);
    });

    test('a week with no dish is empty', () {
      expect(state(_week()), WeekFillState.empty);
    });

    test('Thursday with Monday to Wednesday filled and the rest empty is '
        'partial', () {
      final week = _week(
        entries: [for (final d in DayOfWeek.values.take(3)) _middag(d)],
      );
      expect(state(week), WeekFillState.partial);
    });

    test('every middag filled from today is full, even with earlier days '
        'empty', () {
      final week = _week(
        entries: [for (final d in DayOfWeek.values.skip(3)) _middag(d)],
      );
      expect(state(week), WeekFillState.full);
    });

    test('a week that has ended is past, whatever it holds', () {
      final lastWeek = _monday.subtract(const Duration(days: 7));
      expect(state(_week(start: lastWeek)), WeekFillState.past);
      expect(
        state(_week(start: lastWeek, entries: [_middag(DayOfWeek.mon)])),
        WeekFillState.past,
      );
    });

    test('only the usual middag days count as open', () {
      final week = _week(
        entries: [_middag(DayOfWeek.thu), _middag(DayOfWeek.fri)],
      );
      expect(
        state(week, dinnerDays: {DayOfWeek.thu, DayOfWeek.fri}),
        WeekFillState.full,
      );
      expect(
        state(week, dinnerDays: {DayOfWeek.thu, DayOfWeek.sat}),
        WeekFillState.partial,
      );
    });

    test('a lunchbox day is open until it has a box, and a box fills it', () {
      final dinners = [for (final d in DayOfWeek.values.skip(3)) _middag(d)];
      expect(
        state(_week(entries: dinners), lunchboxDays: {DayOfWeek.fri}),
        WeekFillState.partial,
      );
      expect(
        state(
          _week(
            entries: dinners,
            lunchboxes: {BoxSlots.lunch(DayOfWeek.fri): _leftovers},
          ),
          lunchboxDays: {DayOfWeek.fri},
        ),
        WeekFillState.full,
      );
    });

    test('a box on a middag fills that middag', () {
      final week = _week(
        entries: [for (final d in DayOfWeek.values.skip(4)) _middag(d)],
        lunchboxes: {(day: DayOfWeek.thu, slot: MealSlot.middag): _leftovers},
      );
      expect(state(week), WeekFillState.full);
    });

    test('a later week counts from Monday', () {
      final next = _monday.add(const Duration(days: 7));
      final week = _week(
        start: next,
        entries: [for (final d in DayOfWeek.values.skip(3)) _middag(d)],
      );
      expect(state(week), WeekFillState.partial);
    });
  });

  group('targetWeek', () {
    test('the week on screen, unless it has ended', () {
      final next = _monday.add(const Duration(days: 7));
      expect(WeekFillRest.targetWeek(next, _thursday), next);
      expect(WeekFillRest.targetWeek(_monday, _thursday), _monday);
      expect(
        WeekFillRest.targetWeek(
          _monday.subtract(const Duration(days: 7)),
          _thursday,
        ),
        _monday,
      );
    });
  });

  group('scopeFor', () {
    final week = _week(
      entries: [
        _middag(DayOfWeek.mon, recipeId: 'r-past'),
        _middag(DayOfWeek.fri, recipeId: 'r-friday'),
      ],
      lunchboxes: {(day: DayOfWeek.sat, slot: MealSlot.middag): _leftovers},
    );

    test('Fyll i resten opens the empty middagar from today and keeps every '
        'dish in the week out of the pool', () {
      final scope = WeekFillRest.scopeFor(
        WeekAction.fillRest,
        week,
        now: _thursday,
        dinnerDays: _everyDay,
      );
      expect(scope.dinnerDays, {4, 7});
      expect(scope.fromWeekday, 4);
      expect(scope.excludeRecipeIds, {'r-past', 'r-friday'});
    });

    test('Börja planera om opens every middag from today and keeps only the '
        'dishes of the days that have passed out of the pool', () {
      final scope = WeekFillRest.scopeFor(
        WeekAction.replan,
        week,
        now: _thursday,
        dinnerDays: _everyDay,
      );
      expect(scope.dinnerDays, {4, 5, 7});
      expect(scope.excludeRecipeIds, {'r-past'});
    });

    test('wishes come along to an empty week or a later one, never to Fyll i '
        'resten or this week planned over (BUT-2541)', () {
      bool takes(WeekAction action, WeeklyMenuPlan plan) =>
          WeekFillRest.scopeFor(
            action,
            plan,
            now: _thursday,
            dinnerDays: _everyDay,
          ).takesWishes;
      final next = _monday.add(const Duration(days: 7));
      final nextPlanned = _week(start: next, entries: [_middag(DayOfWeek.mon)]);

      expect(takes(WeekAction.fillRest, week), isFalse);
      expect(takes(WeekAction.fillRest, nextPlanned), isFalse);
      expect(takes(WeekAction.replan, week), isFalse);
      expect(takes(WeekAction.suggest, _week()), isTrue);
      expect(takes(WeekAction.suggest, _week(start: next)), isTrue);
      expect(takes(WeekAction.replan, nextPlanned), isTrue);
    });

    test('only the usual middag days are opened', () {
      final scope = WeekFillRest.scopeFor(
        WeekAction.fillRest,
        week,
        now: _thursday,
        dinnerDays: {DayOfWeek.mon, DayOfWeek.sun},
      );
      expect(scope.dinnerDays, {7});
    });

    test('a later week is counted from Monday', () {
      final scope = WeekFillRest.scopeFor(
        WeekAction.suggest,
        _week(start: _monday.add(const Duration(days: 7))),
        now: _thursday,
        dinnerDays: _everyDay,
      );
      expect(scope.dinnerDays, {1, 2, 3, 4, 5, 6, 7});
      expect(scope.fromWeekday, 1);
      expect(scope.excludeRecipeIds, isEmpty);
    });

    test('a week whose middagar are all filled opens none', () {
      final full = _week(
        entries: [for (final d in DayOfWeek.values) _middag(d)],
      );
      final scope = WeekFillRest.scopeFor(
        WeekAction.fillRest,
        full,
        now: _thursday,
        dinnerDays: _everyDay,
      );
      expect(scope.dinnerDays, isEmpty);
    });
  });

  group('narrow', () {
    ParsedMenuRequest wish({
      List<DayPin> pins = const [],
      List<EaterCountPin> counts = const [],
    }) => ParsedMenuRequest(
      slotRequests: const [
        SlotRequest(
          mealType: 'middag',
          subRequests: [RecipeConstraint(count: 3)],
        ),
      ],
      globalAllergenAvoid: const {'nötter'},
      globalDietaryRequire: const {},
      dayPins: pins,
      eaterCounts: counts,
      dinnerDays: const {4, 6, 7},
      novelty: const NoveltyWish(safeOnly: true),
      leftovers: const LeftoverWish(off: true),
      trace: const ExtractionTrace(),
      rawPrompt: 'tacolördag, vi blir 8 på lördag',
    );

    final week = _week(entries: [_middag(DayOfWeek.sat)]);
    final scope = WeekFillRest.scopeFor(
      WeekAction.fillRest,
      week,
      now: _thursday,
      dinnerDays: _everyDay,
    );

    test('drops a day pin and an eater count on a filled middag', () {
      final narrowed = WeekFillRest.narrow(
        wish(
          pins: const [
            DayPin(
              weekdayIndex: 6,
              mealType: 'middag',
              constraint: RecipeConstraint(count: 1),
            ),
          ],
          counts: const [
            EaterCountPin(weekdayIndex: 6, mealType: 'middag', count: 8),
          ],
        ),
        week,
        scope,
      );
      expect(narrowed.dayPins, isEmpty);
      expect(narrowed.eaterCounts, isEmpty);
    });

    test('keeps them on an open middag, and keeps the rest of the wish', () {
      final narrowed = WeekFillRest.narrow(
        wish(
          pins: const [
            DayPin(
              weekdayIndex: 7,
              mealType: 'middag',
              constraint: RecipeConstraint(count: 1),
            ),
          ],
          counts: const [
            EaterCountPin(weekdayIndex: 7, mealType: 'middag', count: 8),
            EaterCountPin(weekdayIndex: 6, mealType: 'lunch', count: 3),
          ],
        ),
        week,
        scope,
      );
      expect(narrowed.dayPins.single.weekdayIndex, 7);
      expect(narrowed.novelty.safeOnly, isTrue);
      expect(narrowed.leftovers.off, isTrue);
      expect(narrowed.eaterCounts.map((c) => (c.weekdayIndex, c.mealType)), [
        (7, 'middag'),
        (6, 'lunch'),
      ]);
      expect(narrowed.slotRequests.single.totalCount, 3);
      expect(narrowed.globalAllergenAvoid, {'nötter'});
      expect(narrowed.dinnerDays, {4, 6, 7});
      expect(narrowed.rawPrompt, 'tacolördag, vi blir 8 på lördag');
    });

    test('drops what names a day before the first day of the scope', () {
      final narrowed = WeekFillRest.narrow(
        wish(
          counts: const [
            EaterCountPin(weekdayIndex: 2, mealType: 'middag', count: 8),
          ],
        ),
        week,
        scope,
      );
      expect(narrowed.eaterCounts, isEmpty);
    });
  });

  group('defaultWish', () {
    test('one middag, or N middagar', () {
      expect(WeekFillRest.defaultWish(1), '1 middag');
      expect(WeekFillRest.defaultWish(4), '4 middagar');
    });
  });

  group('Storsparvecka', () {
    Recipe dish(String id, {bool cheap = false}) {
      final base = RecipeFactory.build(id: id);
      return base.copyWith(
        tagResult: TagResult(
          tags: {if (cheap) 'budgetvänlig'},
          allergenStatus: const {},
          dietaryStatus: const {},
          coverage: 1,
          generatedAt: DateTime(2026),
        ),
      );
    }

    test('the ready-made wish names its dinners', () {
      expect(WeekFillRest.cheapWish(1), '1 billig middag');
      expect(WeekFillRest.cheapWish(5), '5 billiga middagar');
    });

    test('the rest of a cheap week is cheap too', () {
      expect(
        WeekFillRest.restWish(3, const ThriftWish(wholeWeek: true), [
          dish('a', cheap: true),
        ]),
        '3 billiga middagar',
      );
    });

    test('the rest asks for the cheap dishes the week still lacks', () {
      const two = ThriftWish(dishes: 2);
      final cheap = dish('a', cheap: true);
      String rest(int n, List<Recipe> dishes) =>
          WeekFillRest.restWish(n, two, dishes);
      expect(rest(3, [dish('b')]), '3 middagar varav 2 billiga');
      expect(rest(3, [cheap]), '3 middagar varav 1 billiga');
      expect(rest(2, [dish('b')]), '2 billiga middagar');
      expect(rest(3, [cheap, dish('c', cheap: true)]), '3 middagar');
    });

    test('a typed cheap week stays cheap when narrowed to open days', () async {
      final parsed = MenuConstraintParser.parse(
        'billigt',
        await const CodeLexiconProvider().load(),
      );
      final narrowed = WeekFillRest.narrow(
        parsed,
        _week(),
        const MenuWeekScope(dinnerDays: {4, 5}, fromWeekday: 4),
      );
      expect(narrowed.cheapWeek, isTrue);
    });

    test('an ordinary week asks for ordinary dinners', () {
      expect(
        WeekFillRest.restWish(3, ThriftWish.none, [dish('a')]),
        '3 middagar',
      );
    });

    test('every one of these is read as it is meant', () async {
      final lexicon = await const CodeLexiconProvider().load();
      for (final (text, cheap, dinners) in [
        ('1 billig middag', 1, 1),
        ('5 billiga middagar', 5, 5),
        ('3 middagar varav 1 billiga', 1, 3),
        ('3 middagar varav 2 billiga', 2, 3),
      ]) {
        final parsed = MenuConstraintParser.parse(text, lexicon);
        expect(parsed.thrift.dishes, cheap, reason: text);
        expect(parsed.slotRequests.single.totalCount, dinners, reason: text);
        expect(parsed.trace.notUnderstood, isEmpty, reason: text);
      }
    });
  });

  group('WeekRewind', () {
    final before = _week(
      entries: [_middag(DayOfWeek.mon)],
      lunchboxes: {
        BoxSlots.lunch(DayOfWeek.tue): _leftovers,
        (day: DayOfWeek.wed, slot: MealSlot.middag): const Lunchbox(
          source: LunchboxSource.leftovers,
          fromDay: DayOfWeek.mon,
          portions: 1,
        ),
      },
      eaterCounts: {
        DayOfWeek.mon: {MealSlot.middag: 6},
      },
      revId: 'rev-before',
    );
    final published = _week(
      entries: [_middag(DayOfWeek.mon), _middag(DayOfWeek.thu)],
      revId: 'rev-published',
    );
    final rewind = WeekRewind(before: before, publishedRevId: 'rev-published');

    test('is armed on the revision it published', () {
      expect(rewind.armedOn(published), isTrue);
    });

    test('is disarmed by another revision, another week or none', () {
      expect(rewind.armedOn(published.nextRevision()), isFalse);
      expect(
        rewind.armedOn(
          _week(
            start: _monday.add(const Duration(days: 7)),
            revId: 'rev-published',
          ),
        ),
        isFalse,
      );
      expect(rewind.armedOn(null), isFalse);
    });

    test('restoredOn gives back the dishes, the boxes with their fromDay and '
        'the eater counts, on the revision on screen', () {
      final restored = rewind.restoredOn(published);
      expect(restored.entries.map((e) => e.id), ['e-mon']);
      expect(restored.lunchboxes.keys, before.lunchboxes.keys);
      for (final at in before.lunchboxes.keys) {
        expect(
          restored.lunchboxes[at]!.toMap(),
          before.lunchboxes[at]!.toMap(),
        );
      }
      expect(
        restored
            .lunchboxes[(day: DayOfWeek.wed, slot: MealSlot.middag)]!
            .fromDay,
        DayOfWeek.mon,
      );
      expect(restored.eaterCounts, before.eaterCounts);
      expect(restored.revId, 'rev-published');
    });
  });

  group('ReceiptCounts', () {
    test('counts the dishes and boxes the published week added', () {
      final before = _week(entries: [_middag(DayOfWeek.mon)]);
      final published = _week(
        entries: [
          _middag(DayOfWeek.mon),
          _middag(DayOfWeek.thu),
          _middag(DayOfWeek.fri),
        ],
        lunchboxes: {BoxSlots.lunch(DayOfWeek.fri): _leftovers},
      );
      final counts = ReceiptCounts.between(before, published);
      expect(counts.dishes, 2);
      expect(counts.boxes, 1);
      expect(counts.leftoverEvenings, 0);
    });

    test('an evening of leftovers is counted apart from the boxes', () {
      const evening = Lunchbox(
        source: LunchboxSource.leftovers,
        fromDay: DayOfWeek.mon,
        portions: 2,
        dinner: LeftoverDinner.suggested,
      );
      final before = _week(
        entries: [_middag(DayOfWeek.mon)],
        lunchboxes: {
          (day: DayOfWeek.wed, slot: MealSlot.middag): evening,
        },
      );
      final published = _week(
        entries: [_middag(DayOfWeek.mon)],
        lunchboxes: {
          ...before.lunchboxes,
          BoxSlots.lunch(DayOfWeek.fri): _leftovers,
          (day: DayOfWeek.thu, slot: MealSlot.middag): evening,
        },
      );

      final counts = ReceiptCounts.between(before, published);

      expect(counts.boxes, 1);
      expect(counts.leftoverEvenings, 1);
    });
  });
}
