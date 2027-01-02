/// BUT-2548 B2: the order of a run over two weeks, what each week is asked
/// for, and what becomes of it when a step fails, is cancelled or the user
/// changes week.
library;

import 'dart:async';

import 'package:butlery/models/menu/menu_week_pass.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/viewmodels/menu/leftover_outcome.dart';
import 'package:butlery/viewmodels/menu/two_week_run.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/week_pass.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

final _first = DateTime(2026, 12, 28);
final _second = DateTime(2027, 1, 4);

WeeklyMenuPlan _plan(DateTime week, {int dinners = 0, String dish = 'old'}) =>
    WeeklyMenuPlan.empty(userId: 'u', date: week).copyWith(
      entries: [
        for (var i = 0; i < dinners; i++)
          WeeklyMenuPlanEntry(
            id: '$dish-$week-$i',
            day: DayOfWeek.values[i],
            slot: MealSlot.middag,
            recipeId: '$dish$i',
            recipeTitle: '$dish$i',
          ),
      ],
    );

ParsedMenuRequest _wish(String text) => MenuConstraintParser.parse(
  text,
  CodeLexiconProvider.lexicon,
  readsWeeks: true,
  readsParties: true,
);

void main() {
  late Map<DateTime, WeeklyMenuPlan> plans;
  late DateTime shown;
  late List<String> log;
  late List<String> tray;
  late List<WeekPassRequest> requests;
  late Set<DateTime> unreadable;

  /// What a pass does in place of publishing and saving.
  Future<WeekPassEnd> Function(WeekPassRequest request)? instead;

  setUp(() {
    plans = {_first: _plan(_first), _second: _plan(_second)};
    shown = _first;
    log = [];
    tray = [];
    requests = [];
    unreadable = {};
    instead = null;
  });

  WeekPlacement place(WeekPassRequest request) {
    final week = request.week!;
    final base = plans[week]!;
    final published = plans[week] = base
        .copyWith(
          entries: [
            ...base.entries,
            ..._plan(week, dinners: 7, dish: 'new-${week.day}-').entries.where(
              (e) => !base.isOccupied(e.day, e.slot),
            ),
          ],
        )
        .nextRevision();
    return WeekPlacement(
      action: request.action,
      base: base,
      published: published,
      leftovers: LeftoverOutcome.none,
    );
  }

  MenuWeekScope scopeOf(WeekAction action, WeeklyMenuPlan plan) =>
      WeekFillRest.scopeFor(
        action,
        plan,
        now: _first,
        dinnerDays: DayOfWeek.values.toSet(),
      );

  TwoWeekRun newRun() => TwoWeekRun(
    runPass: (request) async {
      requests.add(request);
      shown = request.week!;
      log.add('pass ${shown.day}');
      if (instead case final other?) return other(request);
      request.onPlaced!(place(request));
      return WeekPassEnd.placed;
    },
    loadWeek: (week) async {
      log.add('load ${week.day}');
      shown = week;
    },
    shownWeek: () => shown,
    shownPlan: () => unreadable.contains(shown) ? null : plans[shown],
    readWeek: (week) async => unreadable.contains(week) ? null : plans[week],
    stateOf: (plan) => WeekFillRest.stateOf(
      plan,
      now: _first,
      dinnerDays: DayOfWeek.values.toSet(),
    ),
    scopeOf: scopeOf,
    keepScreen: () {
      log.add('keep');
      return () => log.add('put back');
    },
    keepTray: () {
      tray.add('kept on ${shown.day}');
      return ({required adds}) {
        if (adds) tray.add('added to on ${shown.day}');
        return () => tray.add('put back');
      };
    },
  );

  Future<TwoWeekOutcome> fill(
    TwoWeekRun run, {
    String text = '14 middagar på två veckor',
    DateTime? startWeek,
  }) => run.fill(
    first: _first,
    startWeek: startWeek ?? _first,
    typed: text,
    wish: _wish(text),
  );

  test('two empty weeks: this week, then the next, and back to where it '
      'began with this week’s suggestion', () async {
    final outcome = await fill(newRun());

    expect(log, [
      'load 28',
      'pass 28',
      'keep',
      'pass 4',
      'put back',
      'load 28',
    ]);
    expect(outcome.end, TwoWeekEnd.placed);
    expect(outcome.placements, hasLength(2));
    expect(outcome.secondFailed, isFalse);
    expect(requests.map((r) => r.action), everyElement(WeekAction.suggest));
    expect(requests.map((r) => r.pass!.isFirst), [true, false]);
    expect(requests.map((r) => r.quiet), [false, true]);
  });

  test('each week is told what the other holds', () async {
    plans[_second] = _plan(_second, dinners: 2);
    await fill(newRun());

    expect(requests.first.repeatRecipeIds, {'old0', 'old1'});
    expect(requests.last.repeatRecipeIds, {
      for (var i = 0; i < 7; i++) 'new-28-$i',
    });
  });

  test('a partly filled week is filled where it is open, a full one is left '
      'and the other gets its room', () async {
    plans[_first] = _plan(_first, dinners: 7);
    plans[_second] = _plan(_second, dinners: 3);
    final before = plans[_first];
    const text = '10 middagar på två veckor';
    final outcome = await fill(newRun(), text: text);

    final request = requests.single;
    expect(request.week, _second);
    expect(request.action, WeekAction.fillRest);
    expect(request.quiet, isTrue, reason: 'the run tells of it');
    expect(
      _wish(text).forPassCount(request),
      greaterThanOrEqualTo(4),
      reason: 'four middagar are open',
    );
    expect(plans[_first], same(before));
    expect(outcome.firstWasFull, isTrue);
    expect(outcome.first, isNull);
    expect(outcome.second, isNotNull);
    expect(shown, _first, reason: 'back where it began');
  });

  test('a week with no room for any of the luncher asked for is passed by, '
      'and the other is asked for them all', () async {
    plans[_first] = _plan(_first, dinners: 1).copyWith(
      entries: [
        for (final e in _plan(_first, dinners: 7).entries)
          e.copyWith(slot: MealSlot.lunch),
      ],
    );
    await fill(newRun(), text: '8 luncher');

    expect([for (final r in requests) r.week], [_second]);
    final wish = _wish('8 luncher').forPass(requests.single.pass);
    expect(wish.countOf('lunch'), 8);
    expect(requests.single.keepsTray, isTrue);
  });

  test('the tray of the first week is added to after the second', () async {
    await fill(newRun(), text: '17 middagar');

    expect(tray, ['kept on 28', 'added to on 4']);
  });

  test('nothing open in either week makes no pass', () async {
    plans[_first] = _plan(_first, dinners: 7);
    plans[_second] = _plan(_second, dinners: 7);
    final outcome = await fill(newRun());

    expect(outcome.end, TwoWeekEnd.bothFull);
    expect(requests, isEmpty);
  });

  test('a first week that is not placed stops the run', () async {
    instead = (_) async => WeekPassEnd.notPlaced;
    final outcome = await fill(newRun());

    expect(outcome.end, TwoWeekEnd.stopped);
    expect(requests, hasLength(1));
  });

  test('a first week whose save is refused stops the run', () async {
    instead = (request) async {
      request.onPlaced!(place(request));
      return WeekPassEnd.notPlaced;
    };
    final outcome = await fill(newRun());

    expect(outcome.end, TwoWeekEnd.stopped);
    expect(outcome.placements, isEmpty);
    expect(requests, hasLength(1));
  });

  test('a second week that fails leaves the first and says so', () async {
    instead = (request) async {
      if (request.week == _second) return WeekPassEnd.notPlaced;
      request.onPlaced!(place(request));
      return WeekPassEnd.placed;
    };
    final outcome = await fill(newRun());

    expect(outcome.end, TwoWeekEnd.placed);
    expect(outcome.first, isNotNull);
    expect(outcome.secondFailed, isTrue);
    expect(log.reversed.take(2), ['load 28', 'put back']);
  });

  test('the second week alone that fails shows the start week again and is '
      'to be told', () async {
    plans[_first] = _plan(_first, dinners: 7);
    instead = (_) async => WeekPassEnd.notPlaced;
    final outcome = await fill(newRun());

    expect(outcome.end, TwoWeekEnd.stopped);
    expect(outcome.pair, isNotNull, reason: 'what the message names');
    expect(shown, _first);
    expect(log.reversed.take(2), ['load 28', 'put back']);
  });

  test('the second week alone, cancelled, has nothing to tell', () async {
    plans[_first] = _plan(_first, dinners: 7);
    final run = newRun();
    instead = (_) async {
      run.cancel();
      return WeekPassEnd.notPlaced;
    };
    final outcome = await fill(run);

    expect(outcome.end, TwoWeekEnd.stopped);
    expect(outcome.pair, isNull);
    expect(shown, _first);
  });

  test(
    'a second week that could not be read beforehand is still tried',
    () async {
      unreadable.add(_second);
      final outcome = await fill(newRun());

      expect(requests.map((r) => r.week), [_first, _second]);
      expect(requests.first.repeatRecipeIds, isEmpty);
      expect(outcome.placements, hasLength(2));
    },
  );

  test(
    'cancelled during the second week: the first stays, nothing failed',
    () async {
      final run = newRun();
      instead = (request) async {
        if (request.week == _second) {
          run.cancel();
          expect(request.isCancelled!(), isTrue);
          return WeekPassEnd.notPlaced;
        }
        request.onPlaced!(place(request));
        return WeekPassEnd.placed;
      };
      final outcome = await fill(run);

      expect(outcome.first, isNotNull);
      expect(outcome.cancelled, isTrue);
      expect(outcome.secondFailed, isFalse);
      expect(shown, _first);
    },
  );

  test(
    'cancelled while the first week is saved: the second never starts',
    () async {
      final run = newRun();
      instead = (request) async {
        request.onPlaced!(place(request));
        run.cancel();
        return WeekPassEnd.placed;
      };
      final outcome = await fill(run);

      expect(requests, hasLength(1));
      expect(outcome.first, isNotNull);
      expect(outcome.second, isNull);
    },
  );

  test('the user moved to another week: the run stops there and does not '
      'jump back', () async {
    final elsewhere = DateTime(2027, 2, 1);
    instead = (request) async {
      request.onPlaced!(place(request));
      shown = elsewhere;
      return WeekPassEnd.placed;
    };
    final outcome = await fill(newRun());

    expect(requests, hasLength(1));
    expect(outcome.secondFailed, isTrue);
    expect(shown, elsewhere);
  });

  group('a save the server does not answer', () {
    test('of the first week: it counts, and the second is not tried', () {
      fakeAsync((async) {
        instead = (request) {
          request.onPlaced!(place(request));
          return Completer<WeekPassEnd>().future;
        };
        TwoWeekOutcome? outcome;
        unawaited(fill(newRun()).then((o) => outcome = o));
        async.elapse(const Duration(seconds: 9));
        expect(outcome, isNull);
        async.elapse(const Duration(seconds: 2));

        expect(outcome!.first, isNotNull);
        expect(outcome!.secondFailed, isTrue);
        expect(outcome!.unsaved, isNotNull, reason: 'a refusal is told');
        expect(requests, hasLength(1));
      });
    });

    test('of the second week: it counts, and a later refusal can be told', () {
      fakeAsync((async) {
        final save = Completer<WeekPassEnd>();
        instead = (request) async {
          request.onPlaced!(place(request));
          return request.week == _second ? save.future : WeekPassEnd.placed;
        };
        TwoWeekOutcome? outcome;
        unawaited(fill(newRun()).then((o) => outcome = o));
        async.elapse(const Duration(seconds: 11));
        expect(outcome!.placements, hasLength(2));

        WeekPassEnd? late;
        unawaited(outcome!.unsaved!.then((end) => late = end));
        save.complete(WeekPassEnd.notPlaced);
        async.flushMicrotasks();
        expect(late, WeekPassEnd.notPlaced);
      });
    });

    test('of the second week is not waited for at all, and its tray goes '
        'with a refusal', () async {
      final save = Completer<WeekPassEnd>();
      instead = (request) async {
        request.onPlaced!(place(request));
        return request.week == _second ? save.future : WeekPassEnd.placed;
      };
      final outcome = await fill(newRun());

      expect(outcome.bothPlanned, isTrue);
      expect(shown, _first, reason: 'back where it began');
      expect(tray, isNot(contains('put back')));
      save.complete(WeekPassEnd.notPlaced);
      await pumpEventQueue();
      expect(tray.last, 'put back');
    });

    test('a retry after the run is over keeps its own receipt', () async {
      await fill(newRun());
      expect(requests.last.onPlaced!(place(requests.last)), isFalse);
    });
  });

  group('guests on a day that is planned already', () {
    Future<Set<DayOfWeek>> kept(String text) async =>
        (await fill(newRun(), text: text)).guestDaysKept;

    test('are named', () async {
      plans[_first] = _plan(_first, dinners: 6);
      expect(await kept('två veckor, vi blir 8 på lördag'), {DayOfWeek.sat});
    });

    test('and not when the day is open', () async {
      plans[_first] = _plan(_first, dinners: 5);
      expect(await kept('två veckor, vi blir 8 på lördag'), isEmpty);
    });

    test('also when that whole week is full', () async {
      plans[_first] = _plan(_first, dinners: 7);
      expect(await kept('två veckor, vi blir 8 på lördag'), {DayOfWeek.sat});
    });
  });
}

extension on ParsedMenuRequest {
  int forPassCount(WeekPassRequest request) => [
    for (final slot in forPass(request.pass).slotRequests) slot.totalCount,
  ].fold(0, (int a, b) => a + b);
}
