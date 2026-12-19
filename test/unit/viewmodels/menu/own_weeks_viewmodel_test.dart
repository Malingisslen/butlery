// "Dina egna veckor" (hushållet del 5a-ii): which of a person's own weeks the
// saved-menus sheet may list while the household week applies, and when it
// must stay silent.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/own_upcoming_weeks_reader.dart';
import 'package:butlery/viewmodels/menu/own_weeks_viewmodel.dart';

class _FakeReader implements OwnUpcomingWeeksReader {
  List<WeeklyMenuPlan> weeks = const [];
  Object? error;
  final calls = <({String userId, DateTime from})>[];

  @override
  Future<List<WeeklyMenuPlan>> fetchOwnUpcomingWeeks({
    required String userId,
    required DateTime fromWeekStart,
    int limit = 12,
  }) async {
    calls.add((userId: userId, from: fromWeekStart));
    final e = error;
    if (e != null) throw e;
    return weeks;
  }
}

WeeklyMenuPlan _week(DateTime monday) =>
    WeeklyMenuPlan.empty(userId: 'me', date: monday).copyWith(
      entries: [
        WeeklyMenuPlanEntry.create(
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipeId: 'r1',
          recipeTitle: 'Linsgryta',
        ),
      ],
    );

void main() {
  late _FakeReader reader;
  late Future<String?> Function(String) resolve;
  String? uid;
  bool adult = true;
  DateTime now = DateTime(2026, 12, 9, 12); // a Wednesday

  OwnWeeksViewModel build() => OwnWeeksViewModel(
    reader: reader,
    scope: HouseholdWeekScope(enabled: () => true, resolve: (u) => resolve(u)),
    currentUserId: () => uid,
    isAdult: () => adult,
    now: () => now,
  );

  setUp(() {
    reader = _FakeReader();
    resolve = (_) async => 'hh-1';
    uid = 'me';
    adult = true;
    now = DateTime(2026, 12, 9, 12);
  });

  test('starts loading, then ready with the person\'s weeks', () async {
    reader.weeks = [_week(DateTime(2026, 12, 14))];
    final vm = build();
    addTearDown(vm.dispose);
    expect(vm.state, OwnWeeksState.loading);
    expect(vm.hasContent, isFalse);

    await vm.load();

    expect(vm.state, OwnWeeksState.ready);
    expect(vm.weeks, hasLength(1));
    expect(vm.hasContent, isTrue);
    expect(reader.calls.single.userId, 'me');
  });

  test('ready with no weeks has nothing to show', () async {
    final vm = build();
    addTearDown(vm.dispose);

    await vm.load();

    expect(vm.state, OwnWeeksState.ready);
    expect(vm.hasContent, isFalse);
  });

  test('reads from the Monday of the week it is now', () async {
    final vm = build();
    addTearDown(vm.dispose);

    await vm.load();
    expect(reader.calls.last.from, DateTime(2026, 12, 7));

    now = DateTime(2026, 12, 13, 23, 30); // Sunday, still the same week
    await vm.load();
    expect(reader.calls.last.from, DateTime(2026, 12, 7));

    now = DateTime(2026, 12, 14, 0, 5); // Monday: the next week
    await vm.load();
    expect(reader.calls.last.from, DateTime(2026, 12, 14));
  });

  group('hidden, and the reader is never asked', () {
    test('nobody is signed in', () async {
      uid = null;
      final vm = build();
      addTearDown(vm.dispose);
      await vm.load();
      expect(vm.state, OwnWeeksState.hidden);
      expect(vm.hasContent, isFalse);
      expect(reader.calls, isEmpty);
    });

    test('a teen does not change the household week', () async {
      adult = false;
      var scopeAsked = false;
      resolve = (_) async {
        scopeAsked = true;
        return 'hh-1';
      };
      final vm = build();
      addTearDown(vm.dispose);
      await vm.load();
      expect(vm.state, OwnWeeksState.hidden);
      expect(reader.calls, isEmpty);
      expect(scopeAsked, isFalse);
    });

    test('the person plans in their own week (no household)', () async {
      resolve = (_) async => null;
      reader.weeks = [_week(DateTime(2026, 12, 14))];
      final vm = build();
      addTearDown(vm.dispose);
      await vm.load();
      expect(vm.state, OwnWeeksState.hidden);
      expect(vm.hasContent, isFalse);
      expect(reader.calls, isEmpty);
    });

    test('the household cannot be established yet', () async {
      resolve = (_) async => throw const HouseholdWeekScopeUnknownException();
      final vm = build();
      addTearDown(vm.dispose);
      await vm.load();
      expect(vm.state, OwnWeeksState.hidden);
      expect(reader.calls, isEmpty);
    });
  });

  group('failed, with a retry', () {
    test('a failed read shows the retry row', () async {
      reader.error = Exception('offline');
      final vm = build();
      addTearDown(vm.dispose);
      await vm.load();
      expect(vm.state, OwnWeeksState.failed);
      expect(vm.hasContent, isTrue);
    });

    test('another scope error is a failure, not a hidden section', () async {
      resolve = (_) async => throw StateError('boom');
      final vm = build();
      addTearDown(vm.dispose);
      await vm.load();
      expect(vm.state, OwnWeeksState.failed);
      expect(reader.calls, isEmpty);
    });

    test('load again after a failure recovers', () async {
      reader.error = Exception('offline');
      reader.weeks = [_week(DateTime(2026, 12, 14))];
      final vm = build();
      addTearDown(vm.dispose);
      await vm.load();
      reader.error = null;

      await vm.load();

      expect(vm.state, OwnWeeksState.ready);
      expect(vm.weeks, hasLength(1));
    });
  });

  test('listeners hear loading and then the answer', () async {
    final seen = <OwnWeeksState>[];
    final vm = build();
    addTearDown(vm.dispose);
    vm.addListener(() => seen.add(vm.state));

    await vm.load();

    expect(seen, [OwnWeeksState.loading, OwnWeeksState.ready]);
  });

  test('a read that finishes after dispose notifies nobody', () async {
    final vm = build();
    var notified = 0;
    vm.addListener(() => notified++);
    final loading = vm.load();
    vm.dispose();
    notified = 0;

    await loading;

    expect(notified, 0);
  });
}
