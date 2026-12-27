/// A save of the week meeting a save made elsewhere first (BUT-2561 del 2b):
/// on a household week mine is laid on theirs and saved on it, within a
/// budget; a person's own week keeps BUT-2215's "Behåll min".
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/household_week_merge.dart';
import 'package:butlery/viewmodels/menu/household_put_back.dart';

import '../../services/menu/household_week_merge_fixtures.dart';
import 'week_conflict_manager_harness.dart';

/// The week of the fixtures: a need ends with its day.
final _thatMonday = Clock.fixed(DateTime(2026, 12, 7, 9));

void main() {
  late ConflictScreen screen;

  final soup = mergeDish('a', DayOfWeek.mon, MealSlot.middag, 'r1');
  final tuesday = mergeDish('t', DayOfWeek.tue, MealSlot.middag, 'r-them');
  final wednesday = mergeDish('w', DayOfWeek.wed, MealSlot.middag, 'r-me');

  setUp(() {
    screen = ConflictScreen();
    screen.start(mergeWeek([soup]));
  });

  group('a household week', () {
    test('their save first: mine is laid on theirs and saved on it', () async {
      final theirs = screen.theyStore([soup, tuesday]);
      await screen.edit([soup, wednesday]);

      final stored = screen.server.stored!;
      expect(dishesOf(stored), dishesOf(mergeWeek([soup, tuesday, wednesday])));
      expect(stored.baseRevId, theirs.revId);
      expect(screen.plan, same(stored));
      expect(screen.merges.single.outcome, HouseholdMergeOutcome.merged);
      expect(screen.events, ['merged']);
      expect(screen.traces, ['household_week_merge']);
      expect(screen.errors, isEmpty);
    });

    test(
      'a week nobody had stored: my party and its needs meet theirs',
      () => withClock(_thatMonday, () async {
        final theirs = mergeWeek([tuesday], rev: 'rev-them');
        screen.plan = WeeklyMenuPlan(
          id: theirs.id,
          userId: theirs.userId,
          weekStartDate: theirs.weekStartDate,
          entries: const [],
          createdAt: theirs.createdAt,
          updatedAt: theirs.updatedAt,
          householdId: theirs.householdId,
        );
        screen.server.stored = theirs;

        await screen.publishThenSave(
          screen.plan!.copyWith(
            entries: [soup],
            parties: {
              DayOfWeek.mon: {'nötter'},
            },
          ),
          screen.plan!,
        );

        final stored = screen.server.stored!;
        expect(dishesOf(stored), dishesOf(mergeWeek([soup, tuesday])));
        expect(stored.storedNeedsOn(DayOfWeek.mon), {'nötter'});
      }),
    );

    test('a week nobody had stored: who I set as eating by the usual week '
        'meets theirs', () async {
      final theirs = mergeWeek([tuesday], rev: 'rev-them');
      screen.plan = WeeklyMenuPlan.emptyHousehold(
        householdId: 'hh1',
        date: theirs.weekStartDate,
      );
      screen.server.stored = WeeklyMenuPlan(
        id: screen.plan!.id,
        userId: 'hh1',
        weekStartDate: theirs.weekStartDate,
        entries: theirs.entries,
        createdAt: theirs.createdAt,
        updatedAt: theirs.updatedAt,
        householdId: 'hh1',
        revId: 'rev-them',
      );
      final usual = {
        DayOfWeek.mon: {
          MealSlot.middag: MealEaters.members(const [mergeMe]),
        },
      };

      await screen.publishThenSave(
        screen.plan!.copyWith(entries: [soup], usualEaters: usual),
        screen.plan!,
      );

      expect(screen.server.stored!.usualEaters, usual);
      expect(dishesOf(screen.server.stored), hasLength(2));
    });

    test('the same dish changed by both: the later saver\'s stands', () async {
      screen.theyStore([
        mergeDish('a', DayOfWeek.mon, MealSlot.middag, 'r-them'),
      ]);
      await screen.edit([
        mergeDish('a', DayOfWeek.mon, MealSlot.middag, 'r-me'),
      ]);

      expect(screen.server.stored!.entries.single.recipeId, 'r-me');
      final merge = screen.merges.single;
      expect(merge.outcome, HouseholdMergeOutcome.sameDish);
      expect(merge.overridden.single.recipeId, 'r-them');
      expect(screen.events, ['same_dish']);
    });

    test('without the revision mine was built on, theirs stands and my '
        'dishes are reported lost', () async {
      screen.watcher.kept.clear();
      final theirs = screen.theyStore([soup, tuesday]);

      await expectLater(
        screen.edit([soup, wednesday]),
        throwsA(isA<WeekPlanConflictException>()),
      );
      expect(screen.server.stored, same(theirs));
      expect(screen.server.saves, hasLength(1));
      expect(screen.plan, same(theirs));
      final merge = screen.merges.single;
      expect(merge.outcome, HouseholdMergeOutcome.lost);
      expect(merge.lost.map(showDish), [showDish(wednesday)]);
      expect(screen.changes, isEmpty);
    });

    test('three refused merges, then "Veckan kunde inte sparas" with the '
        'server\'s week on screen', () async {
      var day = 0;
      final days = [DayOfWeek.tue, DayOfWeek.thu, DayOfWeek.fri, DayOfWeek.sat];
      screen.server.beforeSave = (_) => screen.theyStore([
        ...screen.server.stored!.entries,
        mergeDish('d$day', days[day++], MealSlot.lunch, 'r$day'),
      ]);

      await expectLater(
        screen.edit([soup, wednesday]),
        throwsA(isA<WeekPlanConflictException>()),
      );
      expect(screen.server.saves, hasLength(1 + screen.maxAttempts));
      expect(screen.errors, [AppLocale.current.weeklyMenuSaveFailed]);
      expect(screen.plan, same(screen.server.stored));
      expect(screen.merges, isEmpty);
    });

    test('a merge stops retrying once the time budget is spent', () async {
      var now = DateTime(2026, 12, 7, 9);
      await withClock(Clock(() => now), () async {
        screen = ConflictScreen()..start(mergeWeek([soup]));
        var n = 0;
        screen.server.beforeSave = (_) {
          now = now.add(const Duration(seconds: 9));
          screen.theyStore([
            ...screen.server.stored!.entries,
            mergeDish('d$n', DayOfWeek.values[n++], MealSlot.lunch, 'r$n'),
          ]);
        };
        await expectLater(
          screen.edit([soup, wednesday]),
          throwsA(isA<WeekPlanConflictException>()),
        );
      });
      expect(screen.server.saves, hasLength(2));
      expect(screen.errors, [AppLocale.current.weeklyMenuSaveFailed]);
    });

    test('a save refused for another reason is not merged', () async {
      screen.server.failure = StateError('offline rules');
      await expectLater(screen.edit([soup, wednesday]), throwsStateError);
      expect(screen.merges, isEmpty);
      expect(screen.traces, isEmpty);
    });

    test(
      'two quick edits both refused: one merge, built on the first base',
      () async {
        screen.theyStore([soup, tuesday]);
        final first = screen.edit([soup, wednesday]);
        final thursday = mergeDish('h', DayOfWeek.thu, MealSlot.middag, 'r-h');
        final second = screen.edit([soup, wednesday, thursday]);
        await Future.wait([first, second]);

        expect(
          dishesOf(screen.server.stored),
          dishesOf(mergeWeek([soup, tuesday, wednesday, thursday])),
        );
        expect(screen.merges, hasLength(1));
        expect(screen.plan, same(screen.server.stored));
      },
    );

    test('closing the week menu lets the listener go', () {
      screen.manager.dispose();
      expect(screen.watcher.calls, ['stop']);
    });
  });

  group('a person\'s own week (BUT-2215, unchanged)', () {
    setUp(() => screen.start(ownWeek([soup])));

    test(
      'the server\'s week goes on screen and "Behåll min" is offered',
      () async {
        final remote = screen.server.stored!
            .copyWith(entries: [soup, tuesday])
            .nextRevision();
        screen.server.stored = remote;

        await expectLater(
          screen.edit([soup, wednesday]),
          throwsA(isA<WeekPlanConflictException>()),
        );
        expect(screen.plan, same(remote));
        final conflict = screen.conflicts.single;
        expect(dishesOf(conflict.local), dishesOf(ownWeek([soup, wednesday])));
        expect(screen.merges, isEmpty);
        expect(screen.traces, isEmpty);

        expect(await screen.manager.keepMine(conflict), isTrue);
        expect(
          dishesOf(screen.server.stored),
          dishesOf(ownWeek([soup, wednesday])),
        );
        expect(screen.server.stored!.baseRevId, remote.revId);
      },
    );
  });

  group('a person\'s own week with a party (BUT-2546)', () {
    setUp(() => screen.start(ownWeek([soup])));

    test(
      '"Behåll min" writes my party and its needs',
      () => withClock(_thatMonday, () async {
        screen.server.stored = screen.server.stored!
            .copyWith(entries: [soup, tuesday])
            .nextRevision();

        await expectLater(
          screen.publishThenSave(
            screen.plan!.copyWith(
              entries: [soup, wednesday],
              parties: {
                DayOfWeek.mon: {'nötter'},
              },
            ),
            screen.plan!,
          ),
          throwsA(isA<WeekPlanConflictException>()),
        );
        expect(await screen.manager.keepMine(screen.conflicts.single), isTrue);

        expect(screen.server.stored!.storedNeedsOn(DayOfWeek.mon), {'nötter'});
      }),
    );
  });

  group('Ångra after "Rensa veckan" on a household week', () {
    final lunch = mergeDish('l', DayOfWeek.mon, MealSlot.lunch, 'r-l');

    test('comes back on top of what others added at other meals', () {
      final now = mergeWeek([tuesday]);
      final restored = HouseholdPutBack.restoreOnTop(now, [soup, lunch]);
      expect(dishesOf(restored), dishesOf(mergeWeek([tuesday, soup, lunch])));
    });

    test('"Lägg tillbaka" never adds a dish id the week already holds', () {
      final snack = mergeDish('o', DayOfWeek.mon, MealSlot.ovrigt, 'r-o');
      final put = HouseholdPutBack.onTop(
        mergeWeek([snack]),
        [snack, snack],
        inTray: {},
        recipeFor: (_) => null,
      );
      expect(dishesOf(put.plan), dishesOf(mergeWeek([snack])));
      expect(put.pending, isEmpty);

      final twice = HouseholdPutBack.onTop(
        mergeWeek(const []),
        [snack, snack],
        inTray: {},
        recipeFor: (_) => null,
      );
      expect(twice.plan.entries.where((e) => e.id == 'o'), hasLength(1));
    });

    test('"Lägg tillbaka" lays an övrigt dish beside what stands there', () {
      final theirs = mergeDish('x', DayOfWeek.mon, MealSlot.ovrigt, 'r-x');
      final mine = mergeDish('o', DayOfWeek.mon, MealSlot.ovrigt, 'r-o');
      final put = HouseholdPutBack.onTop(
        mergeWeek([theirs]),
        [mine],
        inTray: {},
        recipeFor: (_) => null,
      );
      expect(dishesOf(put.plan), dishesOf(mergeWeek([theirs, mine])));
      expect(put.pending, isEmpty);
    });

    test('"Lägg tillbaka" sends a recipe to the tray once', () {
      final theirs = mergeDish('x', DayOfWeek.mon, MealSlot.middag, 'r-x');
      final them2 = mergeDish('y', DayOfWeek.tue, MealSlot.middag, 'r-y');
      final mine = mergeDish('a', DayOfWeek.mon, MealSlot.middag, 'r-a');
      final mine2 = mergeDish('b', DayOfWeek.tue, MealSlot.middag, 'r-a');
      final week = mergeWeek([theirs, them2]);
      final put = HouseholdPutBack.onTop(
        week,
        [mine, mine2],
        inTray: {},
        recipeFor: (_) => null,
      );
      expect(put.plan, same(week));
      expect(put.pending, ['r-a']);

      final already = HouseholdPutBack.onTop(
        week,
        [mine],
        inTray: {'r-a'},
        recipeFor: (_) => null,
      );
      expect(already.pending, isEmpty);
    });

    test('two refused in a row keep every need of the same party', () {
      const mon = DayOfWeek.mon;
      screen.manager
        ..refuseUndo(
          [soup],
          {
            mon: {'nötter'},
          },
        )
        ..refuseUndo(
          [lunch],
          {
            mon: {'laktos'},
          },
        );

      final refused = screen.manager.takeRefusedUndo();
      expect(refused.entries, [soup, lunch]);
      expect(refused.parties, {
        mon: {'nötter', 'laktos'},
      });
    });

    test('is refused when a dish now stands at a cleared meal', () {
      final now = mergeWeek([
        mergeDish('x', DayOfWeek.mon, MealSlot.middag, 'r-x'),
      ]);
      expect(HouseholdPutBack.restoreOnTop(now, [soup, lunch]), isNull);
    });

    group('when someone else saved first', () {
      final theirDish = mergeDish('x', DayOfWeek.mon, MealSlot.middag, 'r-x');
      final thursday = mergeDish('h', DayOfWeek.thu, MealSlot.middag, 'r-h');

      setUp(() async {
        screen.start(mergeWeek([soup, lunch]));
        await screen.edit(const []);
      });

      test(
        'a change at another meal: the Ångra is laid on top of it',
        () async {
          screen.theyStore([tuesday]);

          expect(await screen.undo([soup, lunch]), isTrue);
          expect(
            dishesOf(screen.server.stored),
            dishesOf(mergeWeek([soup, lunch, tuesday])),
          );
          expect(screen.plan, same(screen.server.stored));
        },
      );

      test(
        'a dish at a cleared meal refuses the Ångra and keeps theirs',
        () async {
          final theirs = screen.theyStore([theirDish]);

          expect(await screen.undo([soup, lunch]), isFalse);
          expect(screen.server.stored, same(theirs));
          expect(screen.plan, same(theirs));
          expect(screen.merges, isEmpty);
          expect(screen.events, isEmpty);
          expect(screen.changes.single.after, same(theirs));
          expect(screen.changes.single.savedHere, isFalse);
        },
      );

      test('an edit made after the refused Ångra is still merged', () async {
        final gate = screen.server.gate = Completer<void>();
        final undone = screen.undo([soup, lunch]);
        final edited = screen.edit([...screen.plan!.entries, thursday]);
        await Future<void>.delayed(Duration.zero);
        screen.theyStore([theirDish]);
        screen.server.gate = null;
        gate.complete();

        expect(await undone, isFalse);
        await edited;
        expect(
          dishesOf(screen.server.stored),
          dishesOf(mergeWeek([theirDish, thursday])),
        );
        expect(screen.plan, same(screen.server.stored));
        expect(screen.errors, isEmpty);
      });
    });
  });
}
