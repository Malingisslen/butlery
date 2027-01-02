/// A person's own week refused because the server took somebody who left out
/// of it (BUT-2738): my edit goes on top without a word, and "Behåll min"
/// after another device's save does not write that person back.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/household_week_removed_people.dart';
import 'package:butlery/viewmodels/menu/own_week_saves.dart';
import 'package:butlery/viewmodels/menu/week_conflict_types.dart';

import '../../../test_support/party_fixtures.dart';
import '../../services/menu/household_week_merge_fixtures.dart';
import 'week_conflict_manager_harness.dart';

const _mon = DayOfWeek.mon;
const _middag = MealSlot.middag;

Map<DayOfWeek, Map<MealSlot, List<String>>> _eats(List<String> ids) => {
  _mon: {_middag: ids},
};

final _soup = mergeDish('a', _mon, _middag, 'r1');
final _tuesday = mergeDish('t', DayOfWeek.tue, _middag, 'r-me');
final _wednesday = mergeDish('w', DayOfWeek.wed, _middag, 'r-t');

WeeklyMenuPlan _stored(WeeklyMenuPlan week) => WeeklyMenuPlan(
  id: week.id,
  userId: week.userId,
  weekStartDate: week.weekStartDate,
  entries: week.entries,
  createdAt: week.createdAt,
  updatedAt: week.updatedAt,
  presenceBySlot: _eats(['anna', 'bo', 'child']),
  revId: week.revId,
);

void main() {
  late ConflictScreen screen;

  setUp(() {
    screen = ConflictScreen()
      ..start(_stored(ownWeek([_soup])))
      ..readRoster = () async => ['anna', 'bo'];
  });

  /// The server's own write, which leaves `updatedAt`
  /// (`functions/src/family/week-people-scrub.ts`).
  void scrub([Set<String> gone = const {'child'}]) {
    final held = screen.server.stored!;
    final without = HouseholdWeekRemovedPeople.without(held, gone);
    screen.server.stored = without
        .copyWith(updatedAt: held.updatedAt)
        .nextRevision();
  }

  List<String>? storedMonday() =>
      screen.server.stored!.presenceBySlot[_mon]?[_middag];

  void expectQuiet() {
    expect(screen.plan, same(screen.server.stored));
    expect(screen.conflicts, isEmpty);
    expect(screen.errors, isEmpty);
  }

  test('my edit lands without the one removed, and nothing is said', () async {
    scrub();
    await screen.edit([_soup, _tuesday]);
    expect(storedMonday(), ['anna', 'bo']);
    expect(
      dishesOf(screen.server.stored),
      dishesOf(ownWeek([_soup, _tuesday])),
    );
    expectQuiet();
  });

  test('my edit of the meal they were at stands without them', () async {
    scrub();
    await screen.publishThenSave(
      screen.plan!.copyWith(presenceBySlot: _eats(['anna', 'child'])),
      screen.plan!,
    );
    expect(storedMonday(), ['anna']);
    expectQuiet();
  });

  test('two edits unsent when the server wrote both go on top', () async {
    final gate = screen.server.gate = Completer<void>();
    // The first is superseded on screen; the second reports for both.
    final first = expectLater(
      screen.edit([_soup, _tuesday]),
      throwsA(isA<WeekPlanConflictException>()),
    );
    final second = screen.edit([_soup, _tuesday, _wednesday]);
    scrub();
    screen.server.gate = null;
    gate.complete();
    await Future.wait([first, second]);
    expect(storedMonday(), ['anna', 'bo']);
    expect(
      dishesOf(screen.server.stored),
      dishesOf(ownWeek([_soup, _tuesday, _wednesday])),
    );
    expectQuiet();
  });

  test('the server writes between my two unsent edits', () async {
    var arrived = 0;
    screen.server.beforeSave = (_) {
      if (++arrived == 2) scrub();
    };
    final first = screen.edit([_soup, _tuesday]);
    final second = screen.edit([_soup, _tuesday, _wednesday]);
    await Future.wait([first, second]);
    expect(storedMonday(), ['anna', 'bo']);
    expect(
      dishesOf(screen.server.stored),
      dishesOf(ownWeek([_soup, _tuesday, _wednesday])),
    );
    expectQuiet();
  });

  test('another write of the server meets the save on top', () async {
    scrub();
    var refusals = 0;
    screen.server.beforeSave = (_) {
      if (++refusals == 2) scrub({'bo'});
    };
    await screen.edit([_soup, _tuesday]);
    expect(refusals, 3);
    expect(storedMonday(), ['anna']);
    expectQuiet();
  });

  group('a save on top refused every time', () {
    // An endless run of refusals is microtasks alone, which no test timeout
    // gets to stop, so the server ends it.
    void refuseAtMost(int saves, {void Function()? onTop}) {
      var arrived = 0;
      screen.server.beforeSave = (_) {
        if (++arrived > saves) throw StateError('no bound');
        if (arrived > 1) onTop?.call();
      };
    }

    Future<void> expectTold(int saves) async {
      await expectLater(
        screen.edit([_soup, _tuesday]),
        throwsA(isA<WeekPlanConflictException>()),
      );
      expect(screen.server.saves, hasLength(saves));
      expect(screen.plan, same(screen.server.stored));
      final told = screen.conflicts.single;
      expect(told.remote, same(screen.server.stored));
      expect(dishesOf(told.local), dishesOf(ownWeek([_soup, _tuesday])));
      expect(screen.errors, isEmpty);

      screen.server
        ..beforeSave = null
        ..failure = null;
      expect(await screen.manager.keepMine(told), isTrue);
      expect(
        dishesOf(screen.server.stored),
        dishesOf(ownWeek([_soup, _tuesday])),
      );
      expect(storedMonday(), ['anna', 'bo']);
    }

    test('though the stored week is the same is told at once', () async {
      scrub();
      screen.server.failure = WeekPlanConflictException(screen.server.stored!);
      refuseAtMost(50);
      await expectTold(2);
    });

    test('by a week written again each time is told after a few', () async {
      scrub();
      refuseAtMost(50, onTop: scrub);
      await expectTold(1 + OwnWeekSaves.maxAttempts);
    });
  });

  test('a save on top that fails shows the stored week and says so', () async {
    scrub();
    var arrived = 0;
    screen.server.beforeSave = (_) {
      if (++arrived == 2) screen.server.failure = StateError('refused');
    };
    await expectLater(
      screen.edit([_soup, _tuesday]),
      throwsA(isA<WeekPlanConflictException>()),
    );
    expect(screen.plan, same(screen.server.stored));
    expect(screen.errors, hasLength(1));
    expect(screen.conflicts, isEmpty);
  });

  test('a box only the one removed took is not written back', () async {
    const at = (day: DayOfWeek.wed, slot: MealSlot.lunch);
    final week = screen.plan!.copyWith(
      lunchboxes: {
        at: const Lunchbox(
          source: LunchboxSource.suggestion,
          recipeId: 'r1',
          recipeTitle: 'Soppa',
          portions: 1,
          takerIds: ['child'],
        ),
      },
      updatedAt: screen.plan!.updatedAt,
    );
    screen.start(week);
    scrub();
    expect(screen.server.stored!.lunchboxes, isEmpty);
    await screen.edit([_soup, _tuesday]);
    expect(screen.server.stored!.lunchboxes, isEmpty);
    expectQuiet();
  });

  for (final (friday, source) in [
    ('nut', DayOfWeek.wed),
    ('unread', DayOfWeek.wed),
    ('safe', DayOfWeek.fri),
  ]) {
    test('a party\'s box whose middag I took away is made from $source\'s, '
        'Friday\'s being $friday', () async {
      await withClock(Clock.fixed(DateTime(2026, 12, 8)), () async {
        final thursday = mergeDish('th', DayOfWeek.thu, _middag, 'safe');
        final others = [
          mergeDish('w', DayOfWeek.wed, _middag, 'safe'),
          mergeDish('f', DayOfWeek.fri, _middag, friday),
        ];
        final at = BoxSlots.lunch(DayOfWeek.sat);
        screen
          ..recipes = {'safe': safeDish, 'nut': nutDish}
          ..start(
            _stored(ownWeek([thursday, ...others])).copyWith(
              parties: {DayOfWeek.sat: nutFree},
              lunchboxes: {
                at: const Lunchbox(
                  source: LunchboxSource.leftovers,
                  fromDay: DayOfWeek.thu,
                ),
              },
            ),
          );
        scrub();
        await screen.edit(others);

        expect(screen.server.stored!.lunchboxes[at]?.fromDay, source);
        expect(storedMonday(), ['anna', 'bo']);
        expectQuiet();
      });
    });
  }

  group('another device saved after the server', () {
    Future<void> meetTheirs() async {
      scrub();
      screen.theyStore([_soup, _wednesday]);
      await expectLater(
        screen.edit([_soup, _tuesday]),
        throwsA(isA<WeekPlanConflictException>()),
      );
      expect(screen.plan, same(screen.server.stored));
      expect(screen.conflicts, hasLength(1));
    }

    test(
      'it is still told, and "Behåll min" leaves the one removed out',
      () async {
        await meetTheirs();
        expect(await screen.manager.keepMine(screen.conflicts.single), isTrue);
        expect(storedMonday(), ['anna', 'bo']);
        expect(
          dishesOf(screen.server.stored),
          dishesOf(ownWeek([_soup, _tuesday])),
        );
      },
    );

    test('somebody they unticked who still lives here comes back', () async {
      screen.readRoster = () async => ['anna', 'bo', 'child'];
      await meetTheirs();
      expect(await screen.manager.keepMine(screen.conflicts.single), isTrue);
      expect(storedMonday(), ['anna', 'bo', 'child']);
    });

    test('a roster that cannot be read removes nobody', () async {
      screen.readRoster = () async => null;
      await meetTheirs();
      expect(await screen.manager.keepMine(screen.conflicts.single), isTrue);
      expect(storedMonday(), ['anna', 'bo', 'child']);
    });

    test(
      '"Behåll min" is saved though the week menu closes meanwhile',
      () async {
        final roster = Completer<List<String>?>();
        screen.readRoster = () => roster.future;
        await meetTheirs();
        final kept = screen.manager.keepMine(screen.conflicts.single);
        screen.disposed = true;
        roster.complete(['anna', 'bo']);
        expect(await kept, isTrue);
        expect(storedMonday(), ['anna', 'bo']);
        expect(
          dishesOf(screen.server.stored),
          dishesOf(ownWeek([_soup, _tuesday])),
        );
      },
    );
  });

  group('a save left for another week on purpose', () {
    final sent = ownWeek([_soup, _tuesday]).nextRevision();
    late WeeklyMenuPlan theirs;
    late List<WeekConflict> told;

    Future<void> refusedWith(WeeklyMenuPlan? shown) async {
      theirs = screen.theyStore([_wednesday]);
      told = [];
      screen.plan = shown;
      await screen.manager.onConflict(
        sent,
        WeekPlanConflictException(theirs),
        onElsewhere: told.add,
      );
      await pumpEventQueue();
      expect(screen.plan, same(shown));
      expect(screen.conflicts, isEmpty);
    }

    test('is told of to its caller, the week on screen untouched', () async {
      await refusedWith(
        WeeklyMenuPlan.empty(userId: 'me', date: DateTime(2026, 12, 14)),
      );
      expect(told.single.local, same(sent));
      expect(told.single.remote, same(theirs));
    });

    test('also when that week has been read again meanwhile', () async {
      await refusedWith(sent.copyWith());
      expect(told, hasLength(1));
    });

    test('but not when a later edit of it reports for itself', () async {
      await refusedWith(sent.nextRevision());
      expect(told, isEmpty);
    });
  });
}
