// What the household week shows beyond the week: "Ändrad av", the one line
// for a big save, who may edit, and the notice for someone else's save.

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/household_week_merge.dart';
import 'package:butlery/services/menu/seen_changes_store.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/week_conflict_types.dart';
import 'package:butlery/widgets/menu/household_week_notices.dart';

final _now = DateTime(2026, 12, 9, 12);
final _monday = DateTime(2026, 12, 7);

WeeklyMenuPlanEntry _dish(
  String id,
  DayOfWeek day, {
  MealSlot slot = MealSlot.middag,
  String recipe = 'r',
  ChangeStamp? by,
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: slot,
  recipeId: '$recipe-$id',
  recipeTitle: 'Rätt $id',
  changed: by,
);

WeeklyMenuPlan _week(
  List<WeeklyMenuPlanEntry> entries, {
  String? householdId = 'h1',
  ChangeStamp? last,
}) => WeeklyMenuPlan(
  id: 'h1_2026-W50',
  userId: 'h1',
  weekStartDate: _monday,
  entries: entries,
  createdAt: _now,
  updatedAt: _now,
  householdId: householdId,
  lastChanged: last,
);

ChangeStamp _stamp(String by, {Duration ago = const Duration(hours: 1)}) =>
    ChangeStamp(by: by, at: _now.subtract(ago));

HouseholdRosterMember _member(String uid, String name) =>
    HouseholdRosterMember.fromUser(userId: uid, displayName: name);

HouseholdWeekViewModel _vm({
  bool adult = true,
  List<HouseholdRosterMember>? roster,
  SeenChangesStore? seen,
}) => HouseholdWeekViewModel(
  loadRoster: () async =>
      roster ?? [_member('me', 'Malin'), _member('erik', 'Erik')],
  currentUserId: () => 'me',
  isAdult: () => adult,
  seen: seen ?? SeenChangesStore(writeDelay: Duration.zero),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<HouseholdWeekViewModel> shown(
    WeeklyMenuPlan plan, {
    bool adult = true,
    List<HouseholdRosterMember>? roster,
  }) async {
    final vm = _vm(adult: adult, roster: roster);
    await vm.show(plan);
    return vm;
  }

  test("another member's dish from today reads \"Ändrad av Erik i dag\"", () {
    return withClock(Clock.fixed(_now), () async {
      final dish = _dish('a', DayOfWeek.mon, by: _stamp('erik'));
      final vm = await shown(_week([dish]));

      final note = vm.noteFor(_week([dish]), dish);
      expect(note, (name: 'Erik', today: true));
    });
  });

  test('yesterday reads as yesterday, older reads as nothing', () {
    return withClock(Clock.fixed(_now), () async {
      final yesterday = _dish(
        'a',
        DayOfWeek.mon,
        by: _stamp('erik', ago: const Duration(hours: 20)),
      );
      final older = _dish(
        'b',
        DayOfWeek.tue,
        by: _stamp('erik', ago: const Duration(days: 2)),
      );
      final plan = _week([yesterday, older]);
      final vm = await shown(plan);

      expect(vm.noteFor(plan, yesterday), (name: 'Erik', today: false));
      expect(vm.noteFor(plan, older), isNull);
    });
  });

  test(
    'my own change, an unknown author and a stamp-less dish give no line',
    () {
      return withClock(Clock.fixed(_now), () async {
        final mine = _dish('a', DayOfWeek.mon, by: _stamp('me'));
        final gone = _dish('b', DayOfWeek.tue, by: _stamp('left-uid'));
        final plain = _dish('c', DayOfWeek.wed);
        final plan = _week([mine, gone, plain]);
        final vm = await shown(plan);

        expect(vm.noteFor(plan, mine), isNull);
        expect(vm.noteFor(plan, gone), isNull, reason: 'never a uid');
        expect(vm.noteFor(plan, plain), isNull);
      });
    },
  );

  test('a personal week never gets a line', () {
    return withClock(Clock.fixed(_now), () async {
      final dish = _dish('a', DayOfWeek.mon, by: _stamp('erik'));
      final plan = _week([dish], householdId: null);
      final vm = await shown(plan);

      expect(vm.active, isFalse);
      expect(vm.noteFor(plan, dish), isNull);
    });
  });

  test(
    'opening a dish removes its line, and a newer change brings it back',
    () {
      return withClock(Clock.fixed(_now), () async {
        final dish = _dish('a', DayOfWeek.mon, by: _stamp('erik'));
        final plan = _week([dish]);
        final vm = await shown(plan);

        vm.markEntrySeen(dish);
        expect(vm.noteFor(plan, dish), isNull);

        final again = _dish(
          'a',
          DayOfWeek.mon,
          by: _stamp('erik', ago: const Duration(minutes: 1)),
        );
        expect(vm.noteFor(_week([again]), again), isNotNull);
      });
    },
  );

  test('leaving for another week counts the week as seen', () {
    return withClock(Clock.fixed(_now), () async {
      final dish = _dish('a', DayOfWeek.mon, by: _stamp('erik'));
      final plan = _week([dish]);
      final vm = await shown(plan);
      expect(vm.noteFor(plan, dish), isNotNull);

      await vm.show(
        WeeklyMenuPlan(
          id: 'h1_2026-W51',
          userId: 'h1',
          weekStartDate: _monday.add(const Duration(days: 7)),
          entries: const [],
          createdAt: _now,
          updatedAt: _now,
          householdId: 'h1',
        ),
      );
      await vm.show(plan);

      expect(vm.noteFor(plan, dish), isNull);
    });
  });

  group('a save that changed three dishes or more', () {
    test('shows one week line and no line per dish', () {
      return withClock(Clock.fixed(_now), () async {
        final at = _stamp('erik');
        final dishes = [
          _dish('a', DayOfWeek.mon, by: at),
          _dish('b', DayOfWeek.tue, by: at),
          _dish('c', DayOfWeek.wed, by: at),
        ];
        final plan = _week(dishes);
        final vm = await shown(plan);

        expect(vm.bulkNote(plan), (name: 'Erik', today: true));
        for (final d in dishes) {
          expect(vm.noteFor(plan, d), isNull);
        }
      });
    });

    test('two dishes keep their own lines and no week line', () {
      return withClock(Clock.fixed(_now), () async {
        final at = _stamp('erik');
        final dishes = [
          _dish('a', DayOfWeek.mon, by: at),
          _dish('b', DayOfWeek.tue, by: at),
        ];
        final plan = _week(dishes);
        final vm = await shown(plan);

        expect(vm.bulkNote(plan), isNull);
        expect(vm.noteFor(plan, dishes.first), isNotNull);
      });
    });

    test('three dishes from three different saves are not a big save', () {
      return withClock(Clock.fixed(_now), () async {
        final dishes = [
          _dish(
            'a',
            DayOfWeek.mon,
            by: _stamp('erik', ago: const Duration(minutes: 3)),
          ),
          _dish(
            'b',
            DayOfWeek.tue,
            by: _stamp('erik', ago: const Duration(minutes: 2)),
          ),
          _dish(
            'c',
            DayOfWeek.wed,
            by: _stamp('erik', ago: const Duration(minutes: 1)),
          ),
        ];
        final plan = _week(dishes);
        final vm = await shown(plan);

        expect(vm.bulkNote(plan), isNull);
      });
    });

    test('seeing the week removes the line', () {
      return withClock(Clock.fixed(_now), () async {
        final at = _stamp('erik');
        final dishes = [
          for (final (i, d) in DayOfWeek.values.take(3).indexed)
            _dish('d$i', d, by: at),
        ];
        final plan = _week(dishes);
        final vm = await shown(plan);
        expect(vm.bulkNote(plan), isNotNull);

        vm.leave();
        final fresh = _week(dishes);
        expect(vm.bulkNote(fresh), isNull);
      });
    });
  });

  test('an account that is not an adult gets the view without controls', () {
    return withClock(Clock.fixed(_now), () async {
      final plan = _week([]);
      final teen = await shown(plan, adult: false);
      final adult = await shown(plan);

      expect(teen.isTeen, isTrue);
      expect(adult.isTeen, isFalse);
    });
  });

  test('the roster is read once for every caller', () async {
    var reads = 0;
    final vm = HouseholdWeekViewModel(
      loadRoster: () async {
        reads++;
        return [_member('erik', 'Erik')];
      },
      currentUserId: () => 'me',
      isAdult: () => true,
      seen: SeenChangesStore(writeDelay: Duration.zero),
    );

    await vm.sharedRoster();
    await vm.sharedRoster();
    await vm.show(_week([]));

    expect(reads, 1);
    expect(vm.memberNames, ['Erik']);
  });

  group('a roster read again (BUT-2729)', () {
    late List<Future<List<HouseholdRosterMember>?>> answers;
    late StreamController<void> diners;
    late HouseholdWeekViewModel vm;
    final both = [_member('erik', 'Erik'), _member('barn', 'Elsa')];
    final one = [_member('erik', 'Erik')];

    setUp(() {
      answers = [];
      diners = StreamController<void>.broadcast();
      vm = HouseholdWeekViewModel(
        loadRoster: () => answers.removeAt(0),
        currentUserId: () => 'me',
        isAdult: () => true,
        seen: SeenChangesStore(writeDelay: Duration.zero),
        dinersChanged: diners.stream,
      );
    });

    tearDown(() async {
      vm.dispose();
      await diners.close();
    });

    test('replaces the one known, for later callers too', () async {
      answers = [Future.value(both), Future.value(one)];
      await vm.sharedRoster();
      expect(await vm.refreshRoster(), one);
      expect(await vm.sharedRoster(), one);
      expect(vm.memberNames, ['Erik']);
    });

    test('that fails replaces nothing', () async {
      answers = [Future.value(both), Future.value()];
      await vm.sharedRoster();
      expect(await vm.refreshRoster(), both);
      expect(await vm.sharedRoster(), both);
      expect(vm.memberNames, ['Erik', 'Elsa']);
    });

    test('after a first read that failed is a new read', () async {
      answers = [Future.value(), Future.value(both)];
      expect(await vm.sharedRoster(), isNull);
      expect(vm.rosterKnown, isFalse);
      expect(await vm.sharedRoster(), both);
    });

    test('that answers after a newer one is dropped', () async {
      final slow = Completer<List<HouseholdRosterMember>?>();
      answers = [Future.value(both), slow.future, Future.value(one)];
      await vm.sharedRoster();
      final older = vm.refreshRoster();
      await vm.refreshRoster();
      slow.complete(both);
      expect(await older, one);
      expect(vm.memberNames, ['Erik']);
    });

    test('follows a diner saved or deleted on this device, once the roster '
        'has been asked for', () async {
      diners.add(null);
      await pumpEventQueue();
      answers = [Future.value(both), Future.value(one)];
      await vm.sharedRoster();
      diners.add(null);
      await pumpEventQueue();
      expect(vm.memberNames, ['Erik']);
    });
  });

  group('someone else\'s save replacing the week on screen', () {
    final roster = [_member('me', 'Malin'), _member('erik', 'Erik')];

    HouseholdChangeNotice? classify(
      WeeklyMenuPlan before,
      WeeklyMenuPlan after, {
      bool savedHere = false,
    }) => classifyHouseholdChange(
      HouseholdWeekChange(before: before, after: after, savedHere: savedHere),
      me: 'me',
      roster: roster,
    );

    test('names them when the week stamp moved', () {
      final before = _week(
        [],
        last: _stamp('me', ago: const Duration(hours: 2)),
      );
      final after = _week([], last: _stamp('erik'));

      final notice = classify(before, after);
      expect(notice, isA<WeekChangedNotice>());
      expect((notice! as WeekChangedNotice).name, 'Erik');
    });

    test('says it without a name when the stamp did not move', () {
      final stamp = _stamp('erik');
      final notice = classify(_week([], last: stamp), _week([], last: stamp));

      expect((notice! as WeekChangedNotice).name, isNull);
    });

    test('says nothing for my own merge', () {
      expect(
        classify(_week([]), _week([], last: _stamp('erik')), savedHere: true),
        isNull,
      );
    });

    test('tells the loser of the same dish who changed it after them', () {
      final mine = _dish('a', DayOfWeek.mon, recipe: 'mine', by: _stamp('me'));
      final theirs = _dish(
        'b',
        DayOfWeek.mon,
        recipe: 'theirs',
        by: _stamp('erik', ago: const Duration(minutes: 1)),
      );
      final notice = classify(
        _week([mine], last: _stamp('me')),
        _week([theirs], last: theirs.changed),
      );

      expect(notice, isA<SameDishLostNotice>());
      expect((notice! as SameDishLostNotice).name, 'Erik');
    });

    test('a member who left is never named by uid', () {
      final notice = classify(
        _week([], last: _stamp('me')),
        _week([], last: _stamp('left-uid')),
      );

      expect((notice! as WeekChangedNotice).name, isNull);
    });
  });

  test('a household merge outcome is the one the notices switch on', () {
    expect(HouseholdMergeOutcome.values, hasLength(3));
  });
}
