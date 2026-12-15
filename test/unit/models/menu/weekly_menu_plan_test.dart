/// Direct unit tests for [WeeklyMenuPlan] + companions (BUT-1149 coverage
/// burndown — previously zero direct coverage).
///
/// Core weekly-plan model. Covers the MealSlot/DayOfWeek enums (isMulti,
/// isoWeekday, labels, fromName fallbacks, fromDateTime), WeeklyMenuPlanEntry
/// (create, map round-trip, copyWith, id equality), and WeeklyMenuPlan (the
/// empty factory, entryAt/entriesAt/isOccupied lookups, copyWith bumping
/// updatedAt, and the Firestore round-trip with schemaVersion default).
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

void main() {
  group('MealSlot', () {
    test('isMulti only for övrigt', () {
      expect(MealSlot.ovrigt.isMulti, isTrue);
      expect(MealSlot.lunch.isMulti, isFalse);
      expect(MealSlot.middag.isMulti, isFalse);
    });

    test('displayLabel is the lowercase Swedish label', () {
      expect(MealSlot.lunch.displayLabel, 'lunch');
      expect(MealSlot.middag.displayLabel, 'middag');
      expect(MealSlot.ovrigt.displayLabel, 'övrigt');
    });

    test('fromName parses or falls back to middag', () {
      expect(MealSlot.fromName('lunch'), MealSlot.lunch);
      expect(MealSlot.fromName('bogus'), MealSlot.middag);
    });
  });

  group('DayOfWeek', () {
    test('isoWeekday maps Mon=1..Sun=7', () {
      expect(DayOfWeek.mon.isoWeekday, 1);
      expect(DayOfWeek.sun.isoWeekday, 7);
    });

    test('displayLabel is the 3-letter Swedish day', () {
      expect(DayOfWeek.mon.displayLabel, 'mån');
      expect(DayOfWeek.sun.displayLabel, 'sön');
      for (final d in DayOfWeek.values) {
        expect(d.displayLabel.trim(), isNotEmpty);
      }
    });

    test('fromDateTime maps a real date to its weekday', () {
      // 2026-01-05 is a Monday, 2026-01-11 a Sunday.
      expect(DayOfWeek.fromDateTime(DateTime.utc(2026, 1, 5)), DayOfWeek.mon);
      expect(DayOfWeek.fromDateTime(DateTime.utc(2026, 1, 11)), DayOfWeek.sun);
    });

    test('fromName parses or falls back to mon', () {
      expect(DayOfWeek.fromName('fri'), DayOfWeek.fri);
      expect(DayOfWeek.fromName('bogus'), DayOfWeek.mon);
    });
  });

  group('WeeklyMenuPlanEntry', () {
    test('create generates an id and sets fields', () {
      final e = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'r1',
        recipeTitle: 'Pasta',
      );
      expect(e.id, isNotEmpty);
      expect(e.day, DayOfWeek.mon);
      expect(e.recipeTitle, 'Pasta');
    });

    group('titleFor', () {
      final entry = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'r1',
        recipeTitle: 'Gammalt namn',
      );

      Recipe recipeTitled(String title) =>
          RecipeFactory.build(id: 'r1', title: title);

      test('uses the loaded recipe title after a rename', () {
        expect(entry.titleFor(recipeTitled('Nytt namn')), 'Nytt namn');
      });

      test('uses the stored title when the recipe is not loaded', () {
        expect(entry.titleFor(null), 'Gammalt namn');
      });

      test('uses the stored title when the recipe title is blank', () {
        expect(entry.titleFor(recipeTitled('   ')), 'Gammalt namn');
      });
    });

    test('toMap → fromMap round-trips, omitting a null image', () {
      final e = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.fri,
        slot: MealSlot.ovrigt,
        recipeId: 'r2',
        recipeTitle: 'Kaka',
      );
      final map = e.toMap();
      expect(map.containsKey('recipeImageUrl'), isFalse);
      final restored = WeeklyMenuPlanEntry.fromMap(map);
      expect(restored.id, e.id);
      expect(restored.day, DayOfWeek.fri);
      expect(restored.slot, MealSlot.ovrigt);
      expect(restored.recipeId, 'r2');
    });

    // BUT-1971. Nothing executed either serializer arm for the provenance
    // fields: both `if (proposedBy != null)` and `if (votedInBy.isNotEmpty)`
    // could be deleted with every suite still green, and the screen's row would
    // simply never appear for a real user.
    test('toMap → fromMap round-trips the provenance fields', () {
      final e = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.tue,
        slot: MealSlot.middag,
        recipeId: 'r3',
        recipeTitle: 'Linsgryta',
        proposedBy: 'user-alice',
        votedInBy: const ['user-alice', 'user-bob'],
      );

      final map = e.toMap();
      expect(map['proposedBy'], 'user-alice');
      expect(map['votedInBy'], ['user-alice', 'user-bob']);

      final restored = WeeklyMenuPlanEntry.fromMap(map);
      expect(restored.proposedBy, 'user-alice');
      expect(restored.votedInBy, ['user-alice', 'user-bob']);
    });

    // The omission is a stated contract, not an accident: a personal plan must
    // not grow two dead fields on every entry.
    test('toMap omits provenance a dish does not carry', () {
      final e = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.tue,
        slot: MealSlot.middag,
        recipeId: 'r4',
        recipeTitle: 'Kaka',
      );

      final map = e.toMap();
      expect(map.containsKey('proposedBy'), isFalse);
      expect(map.containsKey('votedInBy'), isFalse);
      expect(WeeklyMenuPlanEntry.fromMap(map).votedInBy, isEmpty);
    });

    test(
      'withoutSwapMark clears "Bytt från" and keeps the household grant',
      () {
        const e = WeeklyMenuPlanEntry(
          id: 'e-swap',
          day: DayOfWeek.wed,
          slot: MealSlot.middag,
          recipeId: 'r-pasta',
          recipeTitle: 'Pasta',
          recipeOwnerId: 'user-alice',
          proposedBy: 'user-alice',
          votedInBy: ['user-bob'],
          previousRecipeId: 'r-tacos',
          previousRecipeTitle: 'Tacos',
        );

        final cleared = e.withoutSwapMark();

        expect(cleared.previousRecipeId, isNull);
        expect(cleared.previousRecipeTitle, isNull);
        expect(cleared.recipeOwnerId, 'user-alice');
        expect(cleared.proposedBy, 'user-alice');
        expect(cleared.votedInBy, ['user-bob']);
      },
    );

    test('toMap → fromMap round-trips the dish a swap replaced', () {
      const e = WeeklyMenuPlanEntry(
        id: 'e-swap',
        day: DayOfWeek.wed,
        slot: MealSlot.middag,
        recipeId: 'r-pasta',
        recipeTitle: 'Pasta',
        previousRecipeId: 'r-tacos',
        previousRecipeTitle: 'Tacos',
      );

      final map = e.toMap();
      expect(map['previousRecipeId'], 'r-tacos');
      expect(map['previousRecipeTitle'], 'Tacos');

      final restored = WeeklyMenuPlanEntry.fromMap(map);
      expect(restored.previousRecipeId, 'r-tacos');
      expect(restored.previousRecipeTitle, 'Tacos');
    });

    test('toMap omits the swap fields on a dish never swapped', () {
      final map = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.wed,
        slot: MealSlot.middag,
        recipeId: 'r-pasta',
        recipeTitle: 'Pasta',
      ).toMap();

      expect(map.containsKey('previousRecipeId'), isFalse);
      expect(map.containsKey('previousRecipeTitle'), isFalse);
      final restored = WeeklyMenuPlanEntry.fromMap(map);
      expect(restored.previousRecipeId, isNull);
      expect(restored.previousRecipeTitle, isNull);
    });

    test('copyWith keeps the dish a swap replaced, so a move carries it', () {
      const e = WeeklyMenuPlanEntry(
        id: 'e-swap',
        day: DayOfWeek.wed,
        slot: MealSlot.middag,
        recipeId: 'r-pasta',
        recipeTitle: 'Pasta',
        previousRecipeId: 'r-tacos',
        previousRecipeTitle: 'Tacos',
      );

      final moved = e.copyWith(day: DayOfWeek.fri, slot: MealSlot.lunch);
      expect(moved.previousRecipeId, 'r-tacos');
      expect(moved.previousRecipeTitle, 'Tacos');
    });

    test('copyWith changes day/slot, preserves identity + recipe', () {
      final e = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.mon,
        slot: MealSlot.lunch,
        recipeId: 'r1',
        recipeTitle: 'Soppa',
      );
      final moved = e.copyWith(day: DayOfWeek.tue, slot: MealSlot.middag);
      expect(moved.day, DayOfWeek.tue);
      expect(moved.slot, MealSlot.middag);
      expect(moved.id, e.id);
      expect(moved.recipeId, 'r1');
    });

    test('equality is by id', () {
      final a = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.mon,
        slot: MealSlot.lunch,
        recipeId: 'r1',
        recipeTitle: 'A',
      );
      expect(a, equals(a.copyWith(day: DayOfWeek.sun)));
    });
  });

  group('WeeklyMenuPlan', () {
    WeeklyMenuPlanEntry entry(DayOfWeek d, MealSlot s, String id) =>
        WeeklyMenuPlanEntry(
          id: id,
          day: d,
          slot: s,
          recipeId: 'r-$id',
          recipeTitle: 't-$id',
        );

    WeeklyMenuPlan planWith(List<WeeklyMenuPlanEntry> entries) =>
        WeeklyMenuPlan(
          id: 'u1_2026-W02',
          userId: 'u1',
          weekStartDate: DateTime.utc(2026, 1, 5),
          entries: entries,
          createdAt: DateTime.utc(2026, 1, 5),
          updatedAt: DateTime.utc(2026, 1, 5),
        );

    test('withoutEntriesFromToday keeps earlier days of the current week and '
        'empties any other week (BUT-2532)', () {
      final plan = planWith([
        for (final d in DayOfWeek.values) entry(d, MealSlot.middag, d.name),
      ]);
      final thursdayThisWeek = DateTime(2026, 1, 8, 12);

      expect(
        plan
            .withoutEntriesFromToday(thursdayThisWeek)
            .entries
            .map((e) => e.day),
        [DayOfWeek.mon, DayOfWeek.tue, DayOfWeek.wed],
      );
      expect(
        plan.withoutEntriesFromToday(DateTime(2025, 12, 31, 12)).entries,
        isEmpty,
      );
      expect(
        plan.withoutEntriesFromToday(DateTime(2026, 1, 15, 12)).entries,
        isEmpty,
      );
    });

    test('empty starts on a Monday with no entries (clock-pinned)', () {
      // `expect(plan.createdAt, t)` below is a GUARD, not a detail, and
      // `weekly-menu-plans-rules.test.ts` names this test as what holds it:
      // W2 asserts that a plan built here cannot overwrite a stored week,
      // which is true only while this factory stamps a fresh `createdAt`.
      // W2 builds its body from a literal, so it cannot catch that changing.
      // The group model test carries the same guard for its own factory.
      final t = DateTime.utc(2026, 1, 7); // the clock: a Wednesday
      // A DIFFERENT instant in the same ISO week. Passing the clock instant as
      // `date` too would let a `createdAt: date` mutant survive a test named
      // for the clock. Mirrors the group model test.
      final target = DateTime.utc(2026, 1, 9);
      withClock(Clock.fixed(t), () {
        final plan = WeeklyMenuPlan.empty(userId: 'u1', date: target);
        expect(plan.userId, 'u1');
        expect(plan.id, contains('u1'));
        expect(plan.weekStartDate.weekday, DateTime.monday);
        expect(plan.entries, isEmpty);
        expect(plan.createdAt, t);
        expect(plan.updatedAt, t);
        expect(plan.schemaVersion, 1);
      });
    });

    test('entryAt / isOccupied find a single-slot entry', () {
      final plan = planWith([entry(DayOfWeek.mon, MealSlot.middag, 'e1')]);
      expect(plan.entryAt(DayOfWeek.mon, MealSlot.middag)?.id, 'e1');
      expect(plan.entryAt(DayOfWeek.tue, MealSlot.middag), isNull);
      expect(plan.isOccupied(DayOfWeek.mon, MealSlot.middag), isTrue);
      expect(plan.isOccupied(DayOfWeek.tue, MealSlot.lunch), isFalse);
    });

    test('entriesAt returns all entries in a multi slot', () {
      final plan = planWith([
        entry(DayOfWeek.mon, MealSlot.ovrigt, 'a'),
        entry(DayOfWeek.mon, MealSlot.ovrigt, 'b'),
        entry(DayOfWeek.mon, MealSlot.lunch, 'c'),
      ]);
      final ovrigt = plan.entriesAt(DayOfWeek.mon, MealSlot.ovrigt);
      expect(ovrigt.map((e) => e.id), ['a', 'b']);
    });

    test('isEmpty / isNotEmpty', () {
      expect(planWith([]).isEmpty, isTrue);
      expect(
        planWith([entry(DayOfWeek.mon, MealSlot.lunch, 'x')]).isNotEmpty,
        isTrue,
      );
    });

    test('copyWith bumps updatedAt to now and keeps createdAt', () {
      final base = planWith([]);
      final t = DateTime.utc(2026, 2, 1);
      withClock(Clock.fixed(t), () {
        final updated = base.copyWith(
          entries: [entry(DayOfWeek.wed, MealSlot.lunch, 'z')],
        );
        expect(updated.updatedAt, t);
        expect(updated.createdAt, base.createdAt);
        expect(updated.entries, hasLength(1));
      });
    });

    test('toFirestore → fromMap round-trips', () {
      final plan = planWith([entry(DayOfWeek.mon, MealSlot.middag, 'e1')]);
      final restored = WeeklyMenuPlan.fromMap(
        'u1_2026-W02',
        plan.toFirestore(),
      );
      expect(restored.id, 'u1_2026-W02');
      expect(restored.userId, 'u1');
      expect(restored.entries, hasLength(1));
      expect(restored.schemaVersion, 1);
      expect(
        restored.weekStartDate.isAtSameMomentAs(DateTime.utc(2026, 1, 5)),
        isTrue,
      );
    });

    test('fromMap defaults schemaVersion to 1 when absent', () {
      final restored = WeeklyMenuPlan.fromMap('id', {
        'userId': 'u1',
        'weekStartDate': '2026-01-05T00:00:00.000Z',
        'createdAt': '2026-01-05T00:00:00.000Z',
        'updatedAt': '2026-01-05T00:00:00.000Z',
        'entries': const [],
      });
      expect(restored.schemaVersion, 1);
      expect(restored.entries, isEmpty);
    });

    // BUT-2215: the week's lineage, checked by `firestore.rules`.
    test('revId and baseRevId round-trip through toFirestore and fromMap', () {
      final plan = planWith([]).nextRevision().nextRevision();
      final data = plan.toFirestore();
      final restored = WeeklyMenuPlan.fromMap(plan.id, data);
      expect(data['revId'], plan.revId);
      expect(data['baseRevId'], plan.baseRevId);
      expect(restored.revId, plan.revId);
      expect(restored.baseRevId, plan.baseRevId);
    });

    test('a document without revId reads as null and writes neither key', () {
      final restored = WeeklyMenuPlan.fromMap('id', {
        'userId': 'u1',
        'weekStartDate': '2026-01-05T00:00:00.000Z',
        'createdAt': '2026-01-05T00:00:00.000Z',
        'updatedAt': '2026-01-05T00:00:00.000Z',
        'entries': const [],
      });
      expect(restored.revId, isNull);
      expect(restored.baseRevId, isNull);
      expect(restored.toFirestore().containsKey('revId'), isFalse);
      expect(restored.toFirestore().containsKey('baseRevId'), isFalse);
      expect(
        WeeklyMenuPlan.empty(userId: 'u1', date: DateTime(2026)).revId,
        isNull,
      );
    });

    test('nextRevision mints a fresh revId, names the old one as its base and '
        'changes nothing else; copyWith keeps both', () {
      final base = planWith([
        entry(DayOfWeek.mon, MealSlot.middag, 'e1'),
      ]).nextRevision();
      final next = base.nextRevision();
      expect(next.revId, isA<String>());
      expect(next.revId, isNot(base.revId));
      expect(next.baseRevId, base.revId);
      expect(next.id, base.id);
      expect(next.entries, base.entries);
      expect(next.createdAt, base.createdAt);
      expect(next.updatedAt, base.updatedAt);
      final copied = base.copyWith(entries: const []);
      expect(copied.revId, base.revId);
      expect(copied.baseRevId, base.baseRevId);
    });

    test('the first revision of a week without revId names no base', () {
      final first = planWith([]).nextRevision();
      expect(first.revId, isNotNull);
      expect(first.baseRevId, isNull);
      expect(first.toFirestore().containsKey('baseRevId'), isFalse);
    });
  });

  group('WeeklyMenuPlan per-slot presence (BUT-1611)', () {
    WeeklyMenuPlan planWithPresence(
      Map<DayOfWeek, Map<MealSlot, List<String>>> presence,
    ) => WeeklyMenuPlan(
      id: 'u1_2026-W02',
      userId: 'u1',
      weekStartDate: DateTime.utc(2026, 1, 5),
      entries: const [],
      createdAt: DateTime.utc(2026, 1, 5),
      updatedAt: DateTime.utc(2026, 1, 5),
      presenceBySlot: presence,
    );

    test('presence round-trips through Firestore serialization', () {
      // Intent: the per-(day, slot) selection a user makes must come back
      // exactly — including a diner home for middag but away at lunch on the
      // same day, and an explicitly-emptied slot ("nobody home"), which is a
      // real selection distinct from an unset slot.
      final plan = planWithPresence({
        DayOfWeek.mon: {
          MealSlot.lunch: ['m1'],
          MealSlot.middag: ['m1', 'm2'],
        },
        DayOfWeek.fri: {MealSlot.lunch: []},
      });
      final restored = WeeklyMenuPlan.fromMap(
        'u1_2026-W02',
        plan.toFirestore(),
      );
      expect(restored.presentMemberIdsFor(DayOfWeek.mon, MealSlot.lunch), [
        'm1',
      ]);
      expect(restored.presentMemberIdsFor(DayOfWeek.mon, MealSlot.middag), [
        'm1',
        'm2',
      ]);
      expect(
        restored.presentMemberIdsFor(DayOfWeek.fri, MealSlot.lunch),
        isEmpty,
      );
      expect(
        restored.presentMemberIdsFor(DayOfWeek.mon, MealSlot.ovrigt),
        isNull,
      );
      expect(
        restored.presentMemberIdsFor(DayOfWeek.tue, MealSlot.lunch),
        isNull,
      );
    });

    test('docs saved before the field parse to no presence', () {
      final legacy = planWithPresence(const {});
      final map = legacy.toFirestore();
      expect(map.containsKey('presenceBySlot'), isFalse);
      final restored = WeeklyMenuPlan.fromMap('u1_2026-W02', map);
      expect(restored.presenceBySlot, isEmpty);
      expect(
        restored.presentMemberIdsFor(DayOfWeek.mon, MealSlot.lunch),
        isNull,
      );
    });

    test('malformed presence values are dropped, not corrupted', () {
      final restored = WeeklyMenuPlan.fromMap('u1_2026-W02', {
        ...planWithPresence(const {}).toFirestore(),
        'presenceBySlot': {
          'mon': {
            'lunch': ['m1', 42],
            'notaslot': ['m9'],
            'middag': 'not-a-list',
          },
          'notaday': {
            'lunch': ['m9'],
          },
          'tue': 'not-a-map',
        },
      });
      expect(restored.presentMemberIdsFor(DayOfWeek.mon, MealSlot.lunch), [
        'm1',
      ]);
      expect(
        restored.presentMemberIdsFor(DayOfWeek.mon, MealSlot.middag),
        isNull,
      );
      expect(
        restored.presentMemberIdsFor(DayOfWeek.tue, MealSlot.lunch),
        isNull,
      );
      expect(restored.presenceBySlot.keys, [DayOfWeek.mon]);
    });

    test('copyWith(entries:) preserves the presence map', () {
      // Intent: every existing plan mutation (add/move/clear entries) goes
      // through copyWith — a presence selection must survive them all.
      final plan = planWithPresence({
        DayOfWeek.wed: {
          MealSlot.middag: ['m1'],
        },
      });
      final mutated = plan.copyWith(entries: const []);
      expect(mutated.presentMemberIdsFor(DayOfWeek.wed, MealSlot.middag), [
        'm1',
      ]);
    });
  });
  group('WeeklyMenuPlan away lists (BUT-2362)', () {
    WeeklyMenuPlan plan({
      Map<DayOfWeek, Map<MealSlot, List<String>>> presence = const {},
      Map<DayOfWeek, Map<MealSlot, List<String>>> away = const {},
    }) => WeeklyMenuPlan(
      id: 'u1_2026-W02',
      userId: 'u1',
      weekStartDate: DateTime.utc(2026, 1, 5),
      entries: const [],
      createdAt: DateTime.utc(2026, 1, 5),
      updatedAt: DateTime.utc(2026, 1, 5),
      presenceBySlot: presence,
      awayBySlot: away,
    );

    test('a selection with an away list leaves out exactly the people '
        'marked away, so someone added to the family later counts as home', () {
      final week = plan(
        presence: {
          DayOfWeek.tue: {
            MealSlot.middag: ['mom'],
          },
        },
        away: {
          DayOfWeek.tue: {
            MealSlot.middag: ['kid'],
          },
        },
      );
      expect(week.allergenAwayIdsFor(DayOfWeek.tue, MealSlot.middag), {'kid'});
    });

    test('an unset slot, an emptied slot and a selection saved without an '
        'away list leave nobody out', () {
      final week = plan(
        presence: {
          DayOfWeek.mon: {MealSlot.middag: []},
          DayOfWeek.wed: {
            MealSlot.middag: ['mom'],
          },
        },
        away: {
          DayOfWeek.mon: {
            MealSlot.middag: ['kid'],
          },
          DayOfWeek.thu: {
            MealSlot.middag: ['kid'],
          },
        },
      );
      expect(week.allergenAwayIdsFor(DayOfWeek.mon, MealSlot.middag), isEmpty);
      expect(week.allergenAwayIdsFor(DayOfWeek.wed, MealSlot.middag), isEmpty);
      expect(week.allergenAwayIdsFor(DayOfWeek.thu, MealSlot.middag), isEmpty);
    });

    test('someone on both lists counts as home', () {
      final week = plan(
        presence: {
          DayOfWeek.tue: {
            MealSlot.lunch: ['kid'],
          },
        },
        away: {
          DayOfWeek.tue: {
            MealSlot.lunch: ['kid', 'dad'],
          },
        },
      );
      expect(week.allergenAwayIdsFor(DayOfWeek.tue, MealSlot.lunch), {'dad'});
    });

    test('away lists round-trip, are left out when empty, and survive '
        'copyWith and nextRevision', () {
      final week = plan(
        presence: {
          DayOfWeek.tue: {
            MealSlot.middag: ['mom'],
          },
        },
        away: {
          DayOfWeek.tue: {
            MealSlot.middag: ['kid'],
          },
        },
      );
      final restored = WeeklyMenuPlan.fromMap(
        'u1_2026-W02',
        week.toFirestore(),
      );
      expect(restored.awayBySlot[DayOfWeek.tue]?[MealSlot.middag], ['kid']);
      expect(plan().toFirestore().containsKey('awayBySlot'), isFalse);
      expect(
        week.copyWith(entries: const []).awayBySlot,
        week.awayBySlot,
      );
      expect(week.nextRevision().awayBySlot, week.awayBySlot);
    });
  });

  group('WeeklyMenuPlan full serialization round-trip', () {
    test('every field a week can carry survives toFirestore and fromMap', () {
      // Intent: the week's save format is read back whole: presence, away
      // lists, lunchboxes, eater counts, lineage and per-dish provenance.
      final entry = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.wed,
        slot: MealSlot.middag,
        recipeId: 'r9',
        recipeTitle: 'Gryta',
        proposedBy: 'user-alice',
        votedInBy: const ['user-alice', 'user-bob'],
      );
      final plan = WeeklyMenuPlan(
        id: 'u1_2026-W02',
        userId: 'u1',
        weekStartDate: DateTime.utc(2026, 1, 5),
        entries: [entry],
        createdAt: DateTime.utc(2026, 1, 5),
        updatedAt: DateTime.utc(2026, 1, 6),
        presenceBySlot: {
          DayOfWeek.mon: {
            MealSlot.middag: ['m1', 'm2'],
          },
        },
        awayBySlot: {
          DayOfWeek.tue: {
            MealSlot.lunch: ['m3'],
          },
        },
        lunchboxes: {
          (day: DayOfWeek.thu, slot: MealSlot.lunch): const Lunchbox(
            source: LunchboxSource.leftovers,
            fromDay: DayOfWeek.wed,
            portions: 2,
            takerIds: ['m1'],
          ),
        },
        eaterCounts: {
          DayOfWeek.fri: {MealSlot.middag: 6},
        },
      ).nextRevision().nextRevision();

      final restored = WeeklyMenuPlan.fromMap(plan.id, plan.toFirestore());

      expect(restored.presentMemberIdsFor(DayOfWeek.mon, MealSlot.middag), [
        'm1',
        'm2',
      ]);
      expect(restored.awayBySlot[DayOfWeek.tue]?[MealSlot.lunch], ['m3']);
      final box =
          restored.lunchboxes[(day: DayOfWeek.thu, slot: MealSlot.lunch)];
      expect(box?.source, LunchboxSource.leftovers);
      expect(box?.fromDay, DayOfWeek.wed);
      expect(box?.portions, 2);
      expect(box?.takerIds, ['m1']);
      expect(restored.eaterCountFor(DayOfWeek.fri, MealSlot.middag), 6);
      expect(restored.revId, plan.revId);
      expect(restored.baseRevId, plan.baseRevId);
      expect(restored.revId, isNotNull);
      expect(restored.entries.single.proposedBy, 'user-alice');
      expect(restored.entries.single.votedInBy, ['user-alice', 'user-bob']);
      expect(restored.schemaVersion, plan.schemaVersion);
    });
  });
}
