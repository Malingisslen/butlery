/// What a household week costs in Firestore reads (BUT-2561 del 2 "Kostnad"),
/// counted at the Firestore boundary under the week menu's real stack: the
/// household repository, its listener, the router, the service and the view
/// model, two phones over one in-memory Firestore. The own-week baseline of
/// the same opening is measured on the same stack with the household flag off
/// and printed beside it; veckomeny_to_list_tap_count_test.dart holds the
/// whole-flow baseline.
///
/// A read is what Firestore bills: a `get` that reaches the server, and each
/// document the listener is sent. fake_cloud_firestore bills nothing, so the
/// counts are made by [HouseholdWeekEdge]; it also cannot say whether a
/// cache-first `get` of the household document hit the cache, so those are
/// counted apart as calls.
library;

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';

import '../../test_support/household_week_two_devices.dart';

const _malin = 'malin-uid';
const _erik = 'erik-uid';

WeeklyMenuPlanEntry _dish(String id, DayOfWeek day, String title) =>
    WeeklyMenuPlanEntry(
      id: id,
      day: day,
      slot: MealSlot.middag,
      recipeId: 'r-$id',
      recipeTitle: title,
    );

void _print(String what, String numbers) =>
    // ignore: avoid_print
    print('BASELINE household $what: $numbers');

String _show(EdgeCounts c) =>
    'weekGets=${c.weekGets} listenerDocs=${c.listenerDocs} '
    'householdServerGets=${c.householdServerGets} '
    'householdCacheGets=${c.householdCacheGets} billed=${c.billed}';

void main() {
  late FakeFirebaseFirestore server;
  late HouseholdWeekDevice phone1;
  late HouseholdWeekDevice phone2;

  setUp(registerSignedInLocator);
  tearDown(resetSignedInLocator);

  /// Phone 1 has opened the week and phone 2 is open on it too.
  Future<void> bothOpen(WidgetTester tester) async {
    server = await householdServer([_malin, _erik]);
    await seedHouseholdWeek(server, [
      _dish('a', DayOfWeek.mon, 'Pannkakor'),
      _dish('b', DayOfWeek.tue, 'Soppa'),
    ]);
    phone1 = HouseholdWeekDevice.on(server, uid: _malin);
    phone2 = HouseholdWeekDevice.on(server, uid: _erik);
    addTearDown(phone1.dispose);
    addTearDown(phone2.dispose);
    await driveFuture(tester, phone1.vm.loadWeek(hhWednesday));
    await driveFuture(tester, phone2.vm.loadWeek(hhWednesday));
    await pumpIdle(tester);
    expect(phone1.vm.plan!.entries, hasLength(2));
  }

  Future<void> change(
    WidgetTester tester,
    HouseholdWeekDevice by,
    String id,
    String title,
  ) async {
    await driveFuture(
      tester,
      by.vm.replaceEntryRecipe(
        entryId: id,
        recipeId: 'r-${title.toLowerCase()}',
        recipeTitle: title,
      ),
    );
    await pumpIdle(tester);
  }

  testWidgets('opening the week: the listener answers it, so the household '
      'week reads no more than the own week does', (tester) async {
    server = await householdServer([_malin, _erik]);
    await seedHouseholdWeek(server, [_dish('a', DayOfWeek.mon, 'Pannkakor')]);
    final own = HouseholdWeekDevice.on(
      server,
      uid: _malin,
      householdWeek: false,
    );
    addTearDown(own.dispose);
    await driveFuture(tester, own.vm.loadWeek(hhWednesday));
    await pumpIdle(tester);
    final ownReads = own.personal.fetches;
    _print('open, own week', 'weekReads=$ownReads edge=${_show(own.counts)}');

    phone1 = HouseholdWeekDevice.on(server, uid: _malin);
    addTearDown(phone1.dispose);
    await driveFuture(tester, phone1.vm.loadWeek(hhWednesday));
    await pumpIdle(tester);
    _print('open', _show(phone1.counts));

    expect(phone1.vm.plan!.entries.single.recipeTitle, 'Pannkakor');
    expect(ownReads, 1, reason: 'today: one read of the week');
    expect(phone1.counts.weekGets, 0, reason: 'no get of its own');
    expect(phone1.counts.listenerDocs, 1, reason: 'the first answer');
    expect(phone1.counts.billed, lessThanOrEqualTo(ownReads));
    expect(
      phone1.counts.householdServerGets,
      0,
      reason: 'the household is read cache-first, as the roster is today',
    );
  });

  testWidgets("another member's change while the week is open: one read, "
      'served by the listener', (tester) async {
    await bothOpen(tester);
    final before = phone1.counts.billed;
    final getsBefore = phone1.counts.weekGets;

    await change(tester, phone2, 'a', 'Gryta');
    final one = phone1.counts.billed - before;
    await change(tester, phone2, 'b', 'Pizza');
    final two = phone1.counts.billed - before;
    _print(
      'a change by someone else, while open',
      'readsForOne=$one readsForTwo=$two '
          'extraWeekGets=${phone1.counts.weekGets - getsBefore} '
          'writesByThisPhone=${phone1.counts.writes}',
    );

    expect(
      phone1.vm.plan!.entries.map((e) => e.recipeTitle),
      containsAll(['Gryta', 'Pizza']),
    );
    expect(one, 1, reason: 'one document sent to the listener');
    expect(two, 2, reason: 'one per change, not per screen');
    expect(phone1.counts.weekGets, getsBefore, reason: 'no get on top');
  });

  testWidgets('my own save comes back on the listener: one read, no get', (
    tester,
  ) async {
    await bothOpen(tester);
    final before = phone1.counts.billed;

    await change(tester, phone1, 'a', 'Gryta');
    _print('my own save', 'billed=${phone1.counts.billed - before}');

    expect(phone1.counts.writes, 1);
    expect(phone1.counts.billed - before, 1);
    expect(phone1.counts.weekGets, 0);
  });

  testWidgets('a conflict: the other save arrives on the listener and the '
      'refusal costs one server read', (tester) async {
    await bothOpen(tester);
    final before = phone1.counts.billed;
    final getsBefore = phone1.counts.weekGets;
    final docsBefore = phone1.counts.listenerDocs;

    await concurrentEdits(
      tester,
      held: phone1,
      first: () => phone1.vm.replaceEntryRecipe(
        entryId: 'a',
        recipeId: 'r-gryta',
        recipeTitle: 'Gryta',
      ),
      second: () => phone2.vm.replaceEntryRecipe(
        entryId: 'b',
        recipeId: 'r-pizza',
        recipeTitle: 'Pizza',
      ),
    );
    _print(
      'a conflict (both kept)',
      'weekGets=${phone1.counts.weekGets - getsBefore} '
          'listenerDocs=${phone1.counts.listenerDocs - docsBefore} '
          'billed=${phone1.counts.billed - before} '
          'refused=${phone1.counts.refused} writes=${phone1.counts.writes}',
    );

    expect(phone1.counts.refused, 1);
    expect(phone1.counts.writes, 2, reason: 'the refused save, then the merge');
    expect(
      phone1.counts.weekGets - getsBefore,
      1,
      reason: 'the triage reads the stored week once',
    );
    expect(
      phone1.counts.listenerDocs - docsBefore,
      2,
      reason: "the other phone's save, then the merge this phone saved",
    );
    expect(
      {for (final e in phone1.vm.plan!.entries) e.id: e.recipeTitle},
      {'a': 'Gryta', 'b': 'Pizza'},
    );
  });

  group('returning to the app', () {
    testWidgets('inside the grace period the listener is still open: no read', (
      tester,
    ) async {
      await bothOpen(tester);
      final before = phone1.counts.billed;

      phone1.live.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 10));
      phone1.live.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpIdle(tester);
      _print(
        'back inside the grace period',
        'billed=${phone1.counts.billed - before}',
      );

      expect(phone1.counts.billed - before, 0);
    });

    testWidgets('after the grace period the listener opens again: one read, '
        'and what changed meanwhile is on screen', (tester) async {
      await bothOpen(tester);
      final before = phone1.counts.billed;
      final getsBefore = phone1.counts.weekGets;

      phone1.live.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 31));
      await change(tester, phone2, 'a', 'Gryta');
      expect(
        phone1.counts.billed - before,
        0,
        reason: 'closed, so the change was not sent to this phone',
      );
      phone1.live.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpIdle(tester);
      _print(
        'back after the grace period',
        'billed=${phone1.counts.billed - before} '
            'weekGets=${phone1.counts.weekGets - getsBefore} '
            'householdCacheGets=${phone1.counts.householdCacheGets}',
      );

      expect(phone1.counts.billed - before, 1);
      expect(phone1.counts.weekGets, getsBefore);
      expect(
        phone1.vm.plan!.entries.firstWhere((e) => e.id == 'a').recipeTitle,
        'Gryta',
      );
    });
  });
}
