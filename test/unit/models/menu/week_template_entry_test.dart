// BUT-2522: a week template is stored on a `menus` document whose rules bound
// nothing, so what comes back is parsed as untrusted, and the fields survive
// both the Firestore and the cache round trip.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/shared_menu.dart';

WeeklyMenuPlanEntry _entry(DayOfWeek day, MealSlot slot, String recipeId) =>
    WeeklyMenuPlanEntry.create(
      day: day,
      slot: slot,
      recipeId: recipeId,
      recipeTitle: 'Titel $recipeId',
    );

void main() {
  group('WeekTemplateEntry.fromPlan', () {
    test('stores the week in day and meal order, without ids that name '
        'another path', () {
      final plan = WeeklyMenuPlan.empty(userId: 'u', date: DateTime(2026, 4, 6))
          .copyWith(
            entries: [
              _entry(DayOfWeek.wed, MealSlot.middag, 'c'),
              _entry(DayOfWeek.mon, MealSlot.middag, 'b'),
              _entry(DayOfWeek.mon, MealSlot.lunch, 'a'),
              _entry(DayOfWeek.tue, MealSlot.middag, 'x/y'),
            ],
          );

      final entries = WeekTemplateEntry.fromPlan(plan);

      expect(entries.map((e) => e.recipeId), ['a', 'b', 'c']);
      expect(entries.first.recipeTitle, 'Titel a');
    });
  });

  group('an evening of leftovers (BUT-2540)', () {
    final plan = WeeklyMenuPlan.empty(userId: 'u', date: DateTime(2026, 4, 6))
        .copyWith(
          entries: [
            _entry(DayOfWeek.mon, MealSlot.lunch, 'soppa'),
            _entry(DayOfWeek.mon, MealSlot.middag, 'gryta'),
          ],
          lunchboxes: {
            (day: DayOfWeek.wed, slot: MealSlot.middag): const Lunchbox(
              source: LunchboxSource.leftovers,
              fromDay: DayOfWeek.mon,
              portions: 2,
              dinner: LeftoverDinner.suggested,
            ),
          },
        );

    test('is kept on the middag it comes from and reads back', () {
      final entries = WeekTemplateEntry.fromPlan(plan);

      expect(entries.map((e) => e.leftoverDay), [null, DayOfWeek.wed]);
      expect(
        WeekTemplateEntry.listFrom([for (final e in entries) e.toMap()]),
        entries,
      );
      expect(entries.first.toMap(), isNot(contains('leftoverDay')));
    });

    test('is not in what a shared week carries', () {
      final shared = WeekTemplateEntry.placementsFor(plan, {'gryta'});

      expect(shared.single.toMap(), isNot(contains('leftoverDay')));
    });

    test('a stored day that cannot be one is dropped, the dish kept', () {
      Map<String, dynamic> stored(Object? to, {String slot = 'middag'}) => {
        'day': 'wed',
        'slot': slot,
        'recipeId': 'gryta',
        'recipeTitle': 'Gryta',
        'leftoverDay': to,
      };

      for (final raw in [
        stored('wed'),
        stored('mon'),
        stored('someday'),
        stored(4),
        stored('thu', slot: 'lunch'),
      ]) {
        final entry = WeekTemplateEntry.listFrom([raw]).single;
        expect(entry.recipeId, 'gryta');
        expect(entry.leftoverDay, isNull, reason: '$raw');
      }
      expect(
        WeekTemplateEntry.listFrom([stored('sat')]).single.leftoverDay,
        DayOfWeek.sat,
      );
    });
  });

  group('WeekTemplateEntry.placementsFor', () {
    test('keeps the places of the shared dishes only, in week order, '
        'without their titles', () {
      final plan = WeeklyMenuPlan.empty(userId: 'u', date: DateTime(2026, 4, 6))
          .copyWith(
            entries: [
              _entry(DayOfWeek.wed, MealSlot.ovrigt, 'bulle'),
              _entry(DayOfWeek.mon, MealSlot.middag, 'lasagne'),
              _entry(DayOfWeek.tue, MealSlot.lunch, 'not-shared'),
              _entry(DayOfWeek.wed, MealSlot.ovrigt, 'kaka'),
              _entry(DayOfWeek.thu, MealSlot.middag, 'x/y'),
            ],
          );

      final entries = WeekTemplateEntry.placementsFor(plan, {
        'lasagne',
        'bulle',
        'kaka',
        'x/y',
      });

      expect(
        entries.map((e) => (e.day, e.slot, e.recipeId)),
        [
          (DayOfWeek.mon, MealSlot.middag, 'lasagne'),
          (DayOfWeek.wed, MealSlot.ovrigt, 'bulle'),
          (DayOfWeek.wed, MealSlot.ovrigt, 'kaka'),
        ],
      );
      expect(entries.map((e) => e.recipeTitle).toSet(), {''});
    });

    test('caps the places at the stored maximum', () {
      final plan = WeeklyMenuPlan.empty(userId: 'u', date: DateTime(2026, 4, 6))
          .copyWith(
            entries: [
              for (var i = 0; i < WeekTemplateEntry.maxEntries + 5; i++)
                _entry(DayOfWeek.sun, MealSlot.ovrigt, 'r$i'),
            ],
          );
      final ids = {for (final e in plan.entries) e.recipeId};

      expect(
        WeekTemplateEntry.placementsFor(plan, ids),
        hasLength(WeekTemplateEntry.maxEntries),
      );
    });
  });

  group('WeekTemplateEntry.listFrom', () {
    test('drops malformed entries instead of throwing', () {
      final parsed = WeekTemplateEntry.listFrom([
        {
          'day': 'mon',
          'slot': 'middag',
          'recipeId': 'ok',
          'recipeTitle': 'Laxpasta',
        },
        {'day': 'someday', 'slot': 'middag', 'recipeId': 'r1'},
        {'day': 'mon', 'slot': 'brunch', 'recipeId': 'r2'},
        {'day': 'mon', 'slot': 'middag', 'recipeId': '../users/other'},
        {'day': 'mon', 'slot': 'middag', 'recipeId': ''},
        {'day': 'mon', 'slot': 'middag', 'recipeId': 42},
        'not a map',
        null,
      ]);

      expect(parsed, [
        const WeekTemplateEntry(
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipeId: 'ok',
          recipeTitle: 'Laxpasta',
        ),
      ]);
    });

    test('a non-list value reads as no entries', () {
      expect(WeekTemplateEntry.listFrom('nope'), isEmpty);
      expect(WeekTemplateEntry.listFrom(null), isEmpty);
    });

    test('caps the number of entries and the title length', () {
      final raw = [
        for (var i = 0; i < WeekTemplateEntry.maxEntries + 10; i++)
          {
            'day': 'mon',
            'slot': 'ovrigt',
            'recipeId': 'r$i',
            'recipeTitle': 'x' * (WeekTemplateEntry.maxTitleLength + 50),
          },
      ];

      final parsed = WeekTemplateEntry.listFrom(raw);

      expect(parsed, hasLength(WeekTemplateEntry.maxEntries));
      expect(
        parsed.first.recipeTitle.length,
        WeekTemplateEntry.maxTitleLength,
      );
    });

    test('an id longer than the cap is dropped', () {
      final parsed = WeekTemplateEntry.listFrom([
        {
          'day': 'mon',
          'slot': 'middag',
          'recipeId': 'a' * (WeekTemplateEntry.maxRecipeIdLength + 1),
        },
      ]);
      expect(parsed, isEmpty);
    });
  });

  group('SharedMenu template fields', () {
    final entries = [
      const WeekTemplateEntry(
        day: DayOfWeek.fri,
        slot: MealSlot.middag,
        recipeId: 'pizza',
        recipeTitle: 'Pizza',
      ),
    ];

    SharedMenu template() => SharedMenu(
      id: 'm1',
      sharedByUserId: 'u',
      sharedByDisplayName: 'Malin',
      menuTitle: 'Sommarveckan',
      menuSnapshot: const {},
      templateKind: SharedMenu.weekTemplateKind,
      templateEntries: entries,
    );

    test('survive the Firestore round trip', () {
      final data = template().toFirestore();
      expect(data['templateKind'], 'week');
      expect(data['templateEntries'], [
        {
          'day': 'fri',
          'slot': 'middag',
          'recipeId': 'pizza',
          'recipeTitle': 'Pizza',
        },
      ]);

      final read = SharedMenu.fromMap('m1', data);
      expect(read.isWeekTemplate, isTrue);
      expect(read.templateEntries, entries);
      expect(read.totalRecipeCount, 0);
    });

    test('survive the cache round trip and copyWith', () {
      final read = SharedMenu.fromJson(template().toJson());
      expect(read.isWeekTemplate, isTrue);
      expect(read.templateEntries, entries);

      final copied = read.copyWith(viewCount: 3);
      expect(copied.isWeekTemplate, isTrue);
      expect(copied.templateEntries, entries);
    });

    test('a saved menu writes neither field and is not a template', () {
      final menu = SharedMenu(
        id: 'm2',
        sharedByUserId: 'u',
        sharedByDisplayName: 'Malin',
        menuTitle: 'Meny',
        menuSnapshot: const {},
      );
      final data = menu.toFirestore();
      expect(data.containsKey('templateKind'), isFalse);
      expect(data.containsKey('templateEntries'), isFalse);
      expect(SharedMenu.fromMap('m2', data).isWeekTemplate, isFalse);
    });

    test('a shared week keeps its places through both round trips and is '
        'not a template', () {
      final shared = SharedMenu(
        id: 'm3',
        sharedByUserId: 'u',
        sharedByDisplayName: 'Malin',
        menuTitle: 'Vecka 51',
        menuSnapshot: const {},
        templateEntries: entries,
      );

      final data = shared.toFirestore();
      expect(data.containsKey('templateKind'), isFalse);
      final read = SharedMenu.fromMap('m3', data);
      expect(read.templateEntries, entries);
      expect(read.isWeekTemplate, isFalse);

      final cached = SharedMenu.fromJson(shared.toJson());
      expect(cached.templateEntries, entries);
      expect(cached.isWeekTemplate, isFalse);
    });
  });
}
