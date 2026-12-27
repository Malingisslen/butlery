/// A household week save refused because the server took somebody out of the
/// week (BUT-2729): the merge asks the roster who is gone before it takes my
/// unsent edits in, and never calls anyone gone it could not check.
library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/services/menu/household_week_removed_people.dart';

import '../../services/menu/household_week_merge_fixtures.dart';
import 'week_conflict_manager_harness.dart';

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _middag = MealSlot.middag;

Map<DayOfWeek, Map<MealSlot, List<String>>> _eats(List<String> ids) => {
  _mon: {_middag: ids},
};

final _soup = mergeDish('a', _mon, _middag, 'r1');
final _tuesday = mergeDish('t', _tue, _middag, 'r-me');

void main() {
  late ConflictScreen screen;

  void start() {
    screen = ConflictScreen()
      ..start(mergeWeek([_soup], presence: _eats(['anna', 'bo', 'child'])))
      ..readRoster = () async => ['anna', 'bo'];
  }

  /// The server's own write: [gone] out of the stored week.
  void scrub([Set<String> gone = const {'child'}]) {
    screen.server.stored = HouseholdWeekRemovedPeople.without(
      screen.server.stored!,
      gone,
    ).nextRevision();
  }

  /// I say who eats on Monday, on the week on screen.
  Future<void> tick(List<String> ids) => screen.publishThenSave(
    screen.plan!.copyWith(presenceBySlot: _eats(ids)),
    screen.plan!,
  );

  List<String>? storedMonday() =>
      screen.server.stored!.presenceBySlot[_mon]?[_middag];

  setUp(start);

  test('my edit of the same meal stands without the one removed', () async {
    scrub();
    await tick(['anna', 'child']);
    expect(storedMonday(), ['anna']);
    expect(screen.plan, same(screen.server.stored));
    expect(screen.rosterReads, 1);
    expect(screen.errors, isEmpty);
  });

  test('"alla äter" emptied the meal and the child still lives there: my '
      'edit keeps the child', () async {
    screen.readRoster = () async => ['anna', 'bo', 'child'];
    screen.server.stored = screen.server.stored!
        .copyWith(presenceBySlot: const {})
        .nextRevision();
    await tick(['anna', 'child']);
    expect(storedMonday(), ['anna', 'child']);
  });

  test('a roster unread, empty or throwing removes nobody', () async {
    for (final read in <Future<List<String>?> Function()>[
      () async => null,
      () async => const [],
      () async => throw StateError('offline'),
    ]) {
      start();
      screen.readRoster = read;
      scrub();
      await tick(['anna', 'child']);
      expect(storedMonday(), ['anna', 'child']);
      expect(screen.errors, isEmpty);
    }
  });

  test('nobody missing from theirs: the roster is not read', () async {
    screen.theyStore([_soup, _tuesday]);
    await tick(['anna', 'child']);
    expect(storedMonday(), ['anna', 'child']);
    expect(screen.rosterReads, 0);
  });

  test('a child another member unticked, still in the household, is judged '
      'by today\'s rule', () async {
    screen.readRoster = () async => ['anna', 'bo', 'child'];
    screen.server.stored = screen.server.stored!
        .copyWith(presenceBySlot: _eats(['anna', 'bo']))
        .nextRevision();
    await tick(['anna', 'child']);
    expect(storedMonday(), ['anna', 'child']);
  });

  test('an edit made while the roster is read goes along', () async {
    final roster = Completer<List<String>?>();
    screen.readRoster = () => roster.future;
    scrub();
    final first = tick(['anna', 'child']);
    await pumpEventQueue();
    expect(screen.rosterReads, 1);
    final second = screen.edit([_soup, _tuesday]);
    await pumpEventQueue();
    // The listener's copy waits too, or it would put my edits off screen.
    screen.watcher.weeks.add(screen.server.stored!);
    await pumpEventQueue();
    roster.complete(['anna', 'bo']);
    await Future.wait([first, second]);

    expect(storedMonday(), ['anna']);
    expect(
      dishesOf(screen.server.stored),
      dishesOf(mergeWeek([_soup, _tuesday])),
    );
    expect(screen.plan, same(screen.server.stored));
    expect(screen.errors, isEmpty);
  });

  test('a roster that never answers holds my edit for a while only', () {
    fakeAsync((async) {
      start();
      screen.readRoster = () => Completer<List<String>?>().future;
      scrub();
      unawaited(tick(['anna', 'child']));
      async.elapse(const Duration(seconds: 4));
      expect(storedMonday(), ['anna', 'child']);
      expect(screen.plan, same(screen.server.stored));
    });
  });

  test('removed between two refusals: the second merge asks, once', () async {
    screen.theyStore([_soup, mergeDish('w', DayOfWeek.wed, _middag, 'r-t')]);
    var refusals = 0;
    screen.server.beforeSave = (_) {
      if (++refusals == 2) scrub();
      if (refusals == 3) screen.theyStore(screen.server.stored!.entries);
    };
    await tick(['anna', 'child']);
    expect(refusals, 4);
    expect(storedMonday(), ['anna']);
    expect(screen.rosterReads, 1);
  });

  test('a queued save refused late does not bring the child back', () {
    fakeAsync((async) {
      start();
      final gate = screen.server.gate = Completer<void>();
      final sent = screen.server.stored!
          .copyWith(
            entries: [_soup, _tuesday],
            presenceBySlot: _eats(['anna', 'child']),
          )
          .nextRevision();
      unawaited(screen.service.saveRevisionQueued(sent));
      async.elapse(queuedWritePatience);
      scrub();
      screen.server.gate = null;
      gate.complete();
      async.flushMicrotasks();

      expect(storedMonday(), ['anna']);
      expect(
        dishesOf(screen.server.stored),
        dishesOf(mergeWeek([_soup, _tuesday])),
      );
      expect(screen.rosterReads, 1);
    });
  });
}
