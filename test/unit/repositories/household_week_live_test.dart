/// The one listener on the household week on screen (BUT-2561 del 2b): when
/// it starts and closes, what answers a read of the week, and what it keeps
/// and forwards.
library;

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/household_week_base_copies.dart';
import 'package:butlery/repositories/household_week_live.dart';

import '../services/menu/household_week_merge_fixtures.dart';

const _hid = 'hh1';
final _week = DateTime(2026, 12, 7);
final _key = HouseholdWeekLive.weekKeyOf(_week);
final _nextWeek = DateTime(2026, 12, 14);

class _Source {
  final listens = <String>[];
  final controllers = <StreamController<HouseholdWeekSnapshot>>[];
  int cancels = 0;
  int membershipChecks = 0;
  bool member = true;

  StreamController<HouseholdWeekSnapshot> get last => controllers.last;

  Stream<HouseholdWeekSnapshot> listen(String hid, String week) {
    listens.add('$hid/$week');
    final c = StreamController<HouseholdWeekSnapshot>(
      onCancel: () => cancels++,
    );
    controllers.add(c);
    return c.stream;
  }

  Future<bool> mayListen(String hid) async {
    membershipChecks++;
    return member;
  }
}

HouseholdWeekSnapshot _server(WeeklyMenuPlan? week) =>
    (week: week, fromCache: false, pendingWrites: false);

HouseholdWeekSnapshot _cache(WeeklyMenuPlan? week) =>
    (week: week, fromCache: true, pendingWrites: false);

HouseholdWeekSnapshot _pending(WeeklyMenuPlan week) =>
    (week: week, fromCache: false, pendingWrites: true);

void main() {
  late _Source source;
  late HouseholdWeekBaseCopies copies;
  late String? uid;
  late HouseholdWeekLive live;

  setUp(() {
    source = _Source();
    copies = HouseholdWeekBaseCopies();
    uid = mergeMe;
    live = HouseholdWeekLive(
      listen: source.listen,
      mayListen: source.mayListen,
      baseCopies: copies,
      currentUserId: () => uid,
    );
  });

  final stored = mergeWeek([
    mergeDish('a', DayOfWeek.mon, MealSlot.middag, 'r1'),
  ], rev: 'rev-1');

  /// Watches the week and lets the debounce run out.
  void startWatching(FakeAsync async, [DateTime? week]) {
    unawaited(live.watchWeek(userId: _hid, weekStart: week ?? _week));
    async.elapse(live.debounce);
    async.flushMicrotasks();
  }

  HouseholdWeekLiveRead? readNow(FakeAsync async) {
    HouseholdWeekLiveRead? answer;
    unawaited(live.read(_hid, _key).then((r) => answer = r));
    async.flushMicrotasks();
    return answer;
  }

  group('starting', () {
    test('a watched week checks membership, then listens once', () {
      fakeAsync((async) {
        startWatching(async);
        expect(source.membershipChecks, 1);
        expect(source.listens, ['$_hid/$_key']);
        expect(live.isListening, isTrue);

        unawaited(live.watchWeek(userId: _hid, weekStart: _week));
        async.elapse(live.debounce);
        expect(source.listens, hasLength(1));
      });
    });

    test('nothing is listened to before the debounce has run out', () {
      fakeAsync((async) {
        unawaited(live.watchWeek(userId: _hid, weekStart: _week));
        async.elapse(live.debounce - const Duration(milliseconds: 1));
        expect(source.listens, isEmpty);
      });
    });

    test('a week flipped past within the debounce is never listened to', () {
      fakeAsync((async) {
        unawaited(live.watchWeek(userId: _hid, weekStart: _nextWeek));
        async.elapse(const Duration(milliseconds: 100));
        startWatching(async);
        expect(source.listens, ['$_hid/$_key']);
      });
    });

    test('a refused membership check never listens', () {
      fakeAsync((async) {
        source.member = false;
        startWatching(async);
        expect(source.membershipChecks, 1);
        expect(source.listens, isEmpty);
        expect(readNow(async), (answered: false, week: null));
      });
    });

    test('moving to another week closes the old listener first', () {
      fakeAsync((async) {
        startWatching(async);
        startWatching(async, _nextWeek);
        expect(source.listens, hasLength(2));
        expect(source.cancels, 1);
        expect(source.membershipChecks, 2);
      });
    });
  });

  group('answering a read', () {
    test('a week that is not watched is not answered', () {
      fakeAsync((async) {
        expect(readNow(async), (answered: false, week: null));
      });
    });

    test('a copy from the cache never answers; the server copy does', () {
      fakeAsync((async) {
        startWatching(async);
        final answer = <HouseholdWeekLiveRead>[];
        unawaited(live.read(_hid, _key).then(answer.add));
        source.last.add(_cache(stored));
        async.flushMicrotasks();
        expect(answer, isEmpty);

        source.last.add(_server(stored));
        async.flushMicrotasks();
        expect(answer.single.answered, isTrue);
        expect(answer.single.week?.revId, 'rev-1');
      });
    });

    test('an absent week on the server answers with no week', () {
      fakeAsync((async) {
        startWatching(async);
        source.last.add(_server(null));
        async.flushMicrotasks();
        expect(readNow(async), (answered: true, week: null));
      });
    });

    test('reads waiting meanwhile share the one wait', () {
      fakeAsync((async) {
        startWatching(async);
        final answers = <HouseholdWeekLiveRead>[];
        for (var i = 0; i < 3; i++) {
          unawaited(live.read(_hid, _key).then(answers.add));
        }
        source.last.add(_server(stored));
        async.flushMicrotasks();
        expect(answers, hasLength(3));
        expect(answers.every((a) => a.answered), isTrue);
        expect(source.listens, hasLength(1));
      });
    });

    test('a read during the debounce starts the listener at once', () {
      fakeAsync((async) {
        unawaited(live.watchWeek(userId: _hid, weekStart: _week));
        final answer = <HouseholdWeekLiveRead>[];
        unawaited(live.read(_hid, _key).then(answer.add));
        async.flushMicrotasks();
        expect(source.listens, hasLength(1));
        source.last.add(_server(stored));
        async.flushMicrotasks();
        expect(answer.single.answered, isTrue);

        async.elapse(live.debounce);
        expect(source.listens, hasLength(1));
      });
    });

    test('no server answer within the timeout leaves the read unanswered', () {
      fakeAsync((async) {
        startWatching(async);
        final answer = <HouseholdWeekLiveRead>[];
        unawaited(live.read(_hid, _key).then(answer.add));
        async.elapse(
          live.firstAnswerTimeout - const Duration(milliseconds: 1),
        );
        expect(answer, isEmpty);
        async.elapse(const Duration(milliseconds: 1));
        expect(answer.single, (answered: false, week: null));
        expect(live.isListening, isTrue);
      });
    });

    test('after the first answer, later reads take the newest copy', () {
      fakeAsync((async) {
        startWatching(async);
        source.last.add(_server(stored));
        final newer = mergeWeek(const [], rev: 'rev-2', baseRev: 'rev-1');
        source.last.add(_server(newer));
        async.flushMicrotasks();
        expect(readNow(async)?.week?.revId, 'rev-2');
      });
    });

    test('this device\'s unsent save is what a read gets meanwhile', () {
      fakeAsync((async) {
        startWatching(async);
        source.last.add(_server(stored));
        final mine = mergeWeek(const [], rev: 'rev-mine', baseRev: 'rev-1');
        source.last.add(_pending(mine));
        async.flushMicrotasks();
        expect(readNow(async)?.week?.revId, 'rev-mine');
      });
    });

    test('the time to the first answer is reported once', () {
      fakeAsync((async) {
        final times = <Duration>[];
        live.firstAnswerTimes.listen(times.add);
        startWatching(async);
        async.elapse(const Duration(milliseconds: 250));
        source.last.add(_server(stored));
        source.last.add(_server(stored));
        async.flushMicrotasks();
        expect(times, hasLength(1));
      });
    });
  });

  group('what it keeps and forwards', () {
    test('a server copy is kept as a merge base and forwarded', () {
      fakeAsync((async) {
        final forwarded = <WeeklyMenuPlan>[];
        live.watchedWeeks.listen(forwarded.add);
        startWatching(async);
        source.last.add(_server(stored));
        async.flushMicrotasks();
        expect(forwarded.map((w) => w.revId), ['rev-1']);
        expect(live.knownRevision(stored.id, 'rev-1')?.revId, 'rev-1');
      });
    });

    test('a copy with pending writes or from the cache is not forwarded', () {
      fakeAsync((async) {
        final forwarded = <WeeklyMenuPlan>[];
        live.watchedWeeks.listen(forwarded.add);
        startWatching(async);
        source.last.add(_server(stored));
        source.last.add(
          _pending(mergeWeek(const [], rev: 'rev-p', baseRev: 'rev-1')),
        );
        source.last.add(
          _cache(mergeWeek(const [], rev: 'rev-c', baseRev: 'rev-1')),
        );
        async.flushMicrotasks();
        expect(forwarded.map((w) => w.revId), ['rev-1']);
        expect(live.knownRevision(stored.id, 'rev-p'), isNull);
        expect(live.knownRevision(stored.id, 'rev-c'), isNull);
      });
    });

    test('nothing is kept for nobody signed in', () {
      fakeAsync((async) {
        uid = null;
        startWatching(async);
        source.last.add(_server(stored));
        async.flushMicrotasks();
        uid = mergeMe;
        expect(live.knownRevision(stored.id, 'rev-1'), isNull);
      });
    });
  });

  group('the app in the background', () {
    test('the listener stays open through the grace, then closes', () {
      fakeAsync((async) {
        startWatching(async);
        live.pauseWatching();
        async.elapse(live.pauseGrace - const Duration(seconds: 1));
        expect(live.isListening, isTrue);
        async.elapse(const Duration(seconds: 1));
        expect(live.isListening, isFalse);
        expect(source.cancels, 1);
      });
    });

    test('back within the grace keeps the same listener', () {
      fakeAsync((async) {
        startWatching(async);
        live.pauseWatching();
        async.elapse(const Duration(seconds: 5));
        live.resumeWatching();
        async.elapse(live.pauseGrace);
        expect(live.isListening, isTrue);
        expect(source.listens, hasLength(1));
      });
    });

    test('back after the grace listens again, after a new check', () {
      fakeAsync((async) {
        startWatching(async);
        live.pauseWatching();
        async.elapse(live.pauseGrace);
        live.resumeWatching();
        async.flushMicrotasks();
        expect(source.listens, hasLength(2));
        expect(source.membershipChecks, 2);
      });
    });

    test('a week shown while paused is not listened to until resumed', () {
      fakeAsync((async) {
        live.pauseWatching();
        startWatching(async);
        expect(source.listens, isEmpty);
        live.resumeWatching();
        async.flushMicrotasks();
        expect(source.listens, hasLength(1));
      });
    });
  });

  group('stopping', () {
    test('stop closes the listener and keeps the merge bases', () {
      fakeAsync((async) {
        startWatching(async);
        source.last.add(_server(stored));
        async.flushMicrotasks();
        live.stopWatching();
        expect(live.isListening, isFalse);
        expect(readNow(async), (answered: false, week: null));
        expect(live.knownRevision(stored.id, 'rev-1'), isNotNull);
      });
    });

    test('a read waiting when the listener closes is let go', () {
      fakeAsync((async) {
        startWatching(async);
        final answer = <HouseholdWeekLiveRead>[];
        unawaited(live.read(_hid, _key).then(answer.add));
        async.flushMicrotasks();
        live.stopWatching();
        async.flushMicrotasks();
        expect(answer.single, (answered: false, week: null));
      });
    });

    test('reset also drops the merge bases', () {
      fakeAsync((async) {
        startWatching(async);
        source.last.add(_server(stored));
        async.flushMicrotasks();
        live.resetWatching();
        expect(live.knownRevision(stored.id, 'rev-1'), isNull);
      });
    });

    test('a stop during the membership check never listens', () {
      fakeAsync((async) {
        final check = Completer<bool>();
        live = HouseholdWeekLive(
          listen: source.listen,
          mayListen: (_) => check.future,
          baseCopies: copies,
          currentUserId: () => uid,
        );
        startWatching(async);
        live.stopWatching();
        check.complete(true);
        async.flushMicrotasks();
        expect(source.listens, isEmpty);
      });
    });
  });

  group('errors', () {
    FirebaseException failure(String code) =>
        FirebaseException(plugin: 'cloud_firestore', code: code);

    test('a refusal closes, reports and never listens again', () {
      fakeAsync((async) {
        final errors = <Object>[];
        live.watchedWeeks.listen((_) {}, onError: errors.add);
        startWatching(async);
        source.last.addError(failure('permission-denied'));
        async.flushMicrotasks();
        expect(live.isListening, isFalse);
        expect(errors.single, isA<PermissionDeniedException>());

        startWatching(async, _nextWeek);
        startWatching(async);
        live.resumeWatching();
        async.flushMicrotasks();
        expect(source.listens, hasLength(1));
        expect(readNow(async), (answered: false, week: null));
      });
    });

    test('after a reset a refused household is tried again', () {
      fakeAsync((async) {
        live.watchedWeeks.listen((_) {}, onError: (_) {});
        startWatching(async);
        source.last.addError(failure('permission-denied'));
        async.flushMicrotasks();
        live.resetWatching();
        startWatching(async);
        expect(source.listens, hasLength(2));
      });
    });

    test('any other error closes; the next read is the caller\'s own', () {
      fakeAsync((async) {
        final errors = <Object>[];
        live.watchedWeeks.listen((_) {}, onError: errors.add);
        startWatching(async);
        source.last.addError(failure('unavailable'));
        async.flushMicrotasks();
        expect(live.isListening, isFalse);
        expect(errors, isEmpty);
        expect(readNow(async), (answered: false, week: null));
      });
    });

    test('a failed membership check never listens', () {
      fakeAsync((async) {
        live = HouseholdWeekLive(
          listen: source.listen,
          mayListen: (_) async => throw failure('unavailable'),
          baseCopies: copies,
          currentUserId: () => uid,
        );
        startWatching(async);
        expect(source.listens, isEmpty);
      });
    });
  });
}
