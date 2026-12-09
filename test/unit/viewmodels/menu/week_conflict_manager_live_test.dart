/// The household week listener's copies and late refusals reaching the week
/// on screen (BUT-2561 del 2b): a copy with a new revision replaces it, an
/// echo does not, a copy is held while a save of mine is unsent, and a
/// queued save refused late is merged.
library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/services/menu/household_week_merge.dart';

import '../../services/menu/household_week_merge_fixtures.dart';
import 'week_conflict_manager_harness.dart';

final _soup = mergeDish('a', DayOfWeek.mon, MealSlot.middag, 'r1');
final _tuesday = mergeDish('t', DayOfWeek.tue, MealSlot.middag, 'r-them');
final _wednesday = mergeDish('w', DayOfWeek.wed, MealSlot.middag, 'r-me');
final _thursday = mergeDish('h', DayOfWeek.thu, MealSlot.middag, 'r-h');

/// [body] with a screen on the stored household week. The screen is built
/// inside the fake zone: its listeners run in the zone they were made in,
/// and work they start outside it is never flushed.
void _onScreen(void Function(FakeAsync async, ConflictScreen screen) body) {
  fakeAsync((async) {
    body(async, ConflictScreen()..start(mergeWeek([_soup])));
  });
}

/// Another caller's queued save of [entries] on the stored week, still
/// unanswered when the wait runs out, then refused because someone else's
/// save of [theirEntries] landed first. [meanwhile] runs before the refusal.
WeeklyMenuPlan _refusedLate(
  FakeAsync async,
  ConflictScreen screen,
  List<WeeklyMenuPlanEntry> entries,
  List<WeeklyMenuPlanEntry> theirEntries, {
  void Function(WeeklyMenuPlan sent)? meanwhile,
}) {
  final gate = screen.server.gate = Completer<void>();
  final sent = screen.server.stored!.copyWith(entries: entries).nextRevision();
  unawaited(screen.service.saveRevisionQueued(sent));
  async.elapse(queuedWritePatience);
  meanwhile?.call(sent);
  async.flushMicrotasks();
  screen.server.stored = screen.server.stored!
      .copyWith(entries: theirEntries)
      .nextRevision();
  screen.server.gate = null;
  gate.complete();
  async.flushMicrotasks();
  return sent;
}

void main() {
  group('copies from the server', () {
    test('someone else\'s save replaces the week and is reported', () {
      _onScreen((async, screen) {
        final before = screen.plan!;
        final theirs = screen.theyStore([_soup, _tuesday]);
        screen.watcher.weeks.add(theirs);
        async.flushMicrotasks();
        expect(screen.plan, same(theirs));
        expect(screen.changes.single.before, same(before));
        expect(screen.changes.single.after, same(theirs));
        expect(screen.changes.single.savedHere, isFalse);
      });
    });

    test('a merge saved here off screen comes back marked as saved here', () {
      _onScreen((async, screen) {
        _refusedLate(async, screen, [_soup, _wednesday], [_soup, _tuesday]);
        final merged = screen.server.stored!;
        expect(dishesOf(merged), hasLength(3), reason: 'premise: merged');
        expect(screen.plan, isNot(same(merged)), reason: 'premise: off screen');

        screen.watcher.weeks.add(merged);
        async.flushMicrotasks();
        expect(screen.plan, same(merged));
        expect(screen.changes.single.savedHere, isTrue);
      });
    });

    test('a new revision with the same content is taken without a word', () {
      _onScreen((async, screen) {
        final unchanged = screen.theyStore([_soup]);
        screen.watcher.weeks.add(unchanged);
        async.flushMicrotasks();
        expect(screen.plan, same(unchanged));
        expect(screen.changes, isEmpty);
      });
    });

    test('the revision on screen coming back is an echo', () {
      _onScreen((async, screen) {
        final shown = screen.plan!;
        screen.watcher.weeks.add(
          mergeWeek([_soup, _tuesday], rev: shown.revId!),
        );
        async.flushMicrotasks();
        expect(screen.plan, same(shown));
        expect(screen.changes, isEmpty);
      });
    });

    test('my own earlier revision coming back never replaces mine', () {
      _onScreen((async, screen) {
        final base = screen.plan!;
        unawaited(screen.edit([_soup, _wednesday]));
        async.flushMicrotasks();
        final mine = screen.plan!;
        expect(screen.server.stored, same(mine));
        screen.watcher.weeks
          ..add(base)
          ..add(mine);
        async.flushMicrotasks();
        expect(screen.plan, same(mine));
        expect(screen.changes, isEmpty);
      });
    });

    test('another week\'s copy is not taken', () {
      _onScreen((async, screen) {
        final shown = screen.plan!;
        screen.watcher.weeks.add(ownWeek([_tuesday]));
        async.flushMicrotasks();
        expect(screen.plan, same(shown));
      });
    });

    test('a copy arriving while my save is unsent waits for its answer', () {
      _onScreen((async, screen) {
        final gate = screen.server.gate = Completer<void>();
        unawaited(screen.edit([_soup, _wednesday]));
        async.flushMicrotasks();
        final mine = screen.plan!;

        final onTopOfMine = mine
            .copyWith(entries: [_soup, _wednesday, _tuesday])
            .nextRevision();
        screen.watcher.weeks.add(onTopOfMine);
        async.flushMicrotasks();
        expect(screen.plan, same(mine));

        screen.server.gate = null;
        gate.complete();
        async.flushMicrotasks();
        expect(screen.plan, same(onTopOfMine));
        expect(screen.changes.single.after, same(onTopOfMine));
      });
    });

    test('a copy after a save that failed outright is taken at once', () {
      _onScreen((async, screen) {
        screen.server.failure = StateError('rules');
        Object? thrown;
        unawaited(
          screen.edit([_soup, _wednesday]).catchError((Object e) => thrown = e),
        );
        async.flushMicrotasks();
        expect(thrown, isStateError);
        final theirs = mergeWeek([_soup, _tuesday], rev: 'rev-them');
        screen.watcher.weeks.add(theirs);
        async.flushMicrotasks();
        expect(screen.plan, same(theirs));
      });
    });
  });

  group('a queued save refused after the wait (BUT-2289)', () {
    test('on screen: merged and saved, and the merge goes on screen', () {
      _onScreen((async, screen) {
        _refusedLate(
          async,
          screen,
          [_soup, _wednesday],
          [_soup, _tuesday],
          meanwhile: (sent) => screen.plan = sent,
        );
        expect(
          dishesOf(screen.server.stored),
          dishesOf(mergeWeek([_soup, _tuesday, _wednesday])),
        );
        expect(screen.plan, same(screen.server.stored));
        expect(screen.merges.single.outcome, HouseholdMergeOutcome.merged);
        expect(screen.conflicts, isEmpty);
      });
    });

    test('off screen: merged and saved, the week on screen untouched', () {
      _onScreen((async, screen) {
        final elsewhere = ownWeek(const []);
        screen.plan = elsewhere;
        _refusedLate(async, screen, [_soup, _wednesday], [_soup, _tuesday]);
        expect(
          dishesOf(screen.server.stored),
          dishesOf(mergeWeek([_soup, _tuesday, _wednesday])),
        );
        expect(screen.plan, same(elsewhere));
      });
    });

    test('an edit made on top of it is merged in, not the refused copy '
        'alone', () {
      _onScreen((async, screen) {
        Object? thrown;
        _refusedLate(
          async,
          screen,
          [_soup, _wednesday],
          [_soup, _tuesday],
          meanwhile: (sent) {
            screen.plan = sent;
            unawaited(
              screen
                  .edit([_soup, _wednesday, _thursday])
                  .catchError((Object e) => thrown = e),
            );
          },
        );
        expect(
          dishesOf(screen.server.stored),
          dishesOf(mergeWeek([_soup, _tuesday, _wednesday, _thursday])),
        );
        // The two refusals can arrive in either order; in one of them the
        // last merge is saved off screen and comes back through the listener.
        screen.watcher.weeks.add(screen.server.stored!);
        async.flushMicrotasks();
        expect(screen.plan, same(screen.server.stored));
        expect(screen.errors, isEmpty);
        expect(thrown, isNull);
      });
    });

    test('a person\'s own week still gets "Behåll min" and a fresh read', () {
      fakeAsync((async) {
        final screen = ConflictScreen()..start(ownWeek([_soup]));
        final sent = _refusedLate(
          async,
          screen,
          [_soup, _wednesday],
          [_soup, _tuesday],
        );
        expect(screen.conflicts.single.local, same(sent));
        expect(screen.refreshed, [sent.id]);
        expect(screen.merges, isEmpty);
      });
    });
  });
}
