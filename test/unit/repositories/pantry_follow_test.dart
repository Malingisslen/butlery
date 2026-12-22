/// BUT-2615: a household pantry that keeps refusing its listener ends instead
/// of being asked forever, at a bounded number of listens and standing reads.
library;

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_async/fake_async.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/repositories/firebase/firebase_pantry_repository.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/repositories/pantry_router.dart';

/// Past this many listens a fake falls silent, so a listener that restarts
/// forever fails the test instead of hanging it.
const _runaway = 50;

HouseholdShareStanding _member(String householdId) => (
  householdId: householdId,
  shared: true,
  pantryMerged: false,
  mealBoxesMerged: false,
);

PantryItem _item(String name) => PantryItem(
  id: name,
  ingredientName: name,
  quantity: 1,
  unit: 'st',
  location: PantryLocation.pantry,
  addedAt: DateTime(2026, 12, 16),
);

void main() {
  late HouseholdShareStanding? standing;
  late int lookups;
  late HouseholdPantryScope? scope;
  late Map<String, _Pantry> households;
  late _Pantry own;
  late PantryRouter router;

  HouseholdPantryScope newScope() => HouseholdPantryScope(
    weekEnabled: () => true,
    listEnabled: () => true,
    standing: (_) async {
      lookups++;
      return standing;
    },
  );

  setUp(() {
    final db = FakeFirebaseFirestore();
    standing = _member('h1');
    lookups = 0;
    scope = newScope();
    households = {
      for (final id in ['h1', 'h2', 'h3']) id: _Pantry(id, db),
    };
    own = _Pantry(null, db)..accept('Salt');
    router = PantryRouter(
      personal: own,
      scope: () => scope,
      household: (id) => households[id]!,
    );
  });

  ({List<List<String>> rows, List<Object> errors, StreamSubscription<void> sub})
  listen() {
    final rows = <List<String>>[];
    final errors = <Object>[];
    // ignore: cancel_subscriptions - every test cancels the one it is given
    final sub = router
        .watchAll('u1')
        .listen(
          (items) => rows.add([for (final i in items) i.ingredientName]),
          onError: errors.add,
        );
    return (rows: rows, errors: errors, sub: sub);
  }

  test('a household that always refuses is asked twice, then left alone', () {
    fakeAsync((async) {
      final h1 = households['h1']!..refuse();
      final seen = listen();

      async.elapse(const Duration(seconds: 1));
      expect(h1.listens, 1);
      expect(lookups, 2);

      async.elapse(const Duration(hours: 1));
      expect(h1.listens, 2);
      expect(lookups, 3);
      expect(seen.errors, hasLength(2));
      expect(own.listens, 0);
      expect(h1.open, 0);
      expect(async.pendingTimers, isEmpty);
      seen.sub.cancel();
    });
  });

  test('cached rows before every refusal do not start the count over', () {
    fakeAsync((async) {
      final h1 = households['h1']!..refuse(cachedFirst: 'Mjölk');
      final seen = listen();

      async.elapse(const Duration(hours: 1));
      expect(h1.listens, 2);
      expect(seen.rows, [
        ['Mjölk'],
        ['Mjölk'],
      ]);
      expect(async.pendingTimers, isEmpty);
      seen.sub.cancel();
    });
  });

  test('the listener with source changes ends the same way', () {
    fakeAsync((async) {
      final h1 = households['h1']!..refuse(cachedFirst: 'Mjölk');
      final sub = router
          .watchAllWithSource('u1')
          .listen((_) {}, onError: (_) {});

      async.elapse(const Duration(hours: 1));
      expect(h1.listens, 2);
      expect(async.pendingTimers, isEmpty);
      sub.cancel();
    });
  });

  test('refused listeners share the standing reads and all end', () {
    fakeAsync((async) {
      final h1 = households['h1']!..refuse();
      final all = [for (var i = 0; i < 4; i++) listen()];

      async.elapse(const Duration(hours: 1));
      expect(h1.listens, 8);
      expect(lookups, 3);
      expect(async.pendingTimers, isEmpty);
      for (final s in all) {
        s.sub.cancel();
      }
    });
  });

  test('a household that keeps changing while each refuses ends after three '
      'refusals, waiting longer each time', () {
    fakeAsync((async) {
      for (final h in households.values) {
        h.refuse();
      }
      final order = ['h1', 'h2', 'h3', 'h1'];
      scope = HouseholdPantryScope(
        weekEnabled: () => true,
        listEnabled: () => true,
        standing: (_) async => _member(order[lookups++ % order.length]),
      );
      final seen = listen();
      int listens() => households.values.fold(0, (n, h) => n + h.listens);

      async.elapse(const Duration(milliseconds: 1999));
      expect(listens(), 1);
      async.elapse(const Duration(milliseconds: 1));
      expect(listens(), 2);
      async.elapse(const Duration(milliseconds: 9999));
      expect(listens(), 2);
      async.elapse(const Duration(milliseconds: 1));
      expect(listens(), 3);
      async.elapse(const Duration(hours: 1));
      expect(listens(), 3);
      expect(async.pendingTimers, isEmpty);
      seen.sub.cancel();
    });
  });

  test('someone removed from the household gets their own pantry at once, for '
      'one standing read', () {
    fakeAsync((async) {
      final h1 = households['h1']!..accept('Mjölk');
      final seen = listen();
      async.flushMicrotasks();
      expect(seen.rows.last, ['Mjölk']);

      standing = null;
      h1
        ..refuse()
        ..refuseOpen();
      async.flushMicrotasks();

      expect(seen.rows.last, ['Salt']);
      expect(lookups, 2);
      expect(h1.listens, 1);
      expect(own.listens, 1);
      expect(async.pendingTimers, isEmpty);
      seen.sub.cancel();
    });
  });

  test('rows from the server start the count over', () {
    fakeAsync((async) {
      final h1 = households['h1']!..accept('Mjölk');
      final seen = listen();
      async.flushMicrotasks();

      for (var i = 2; i < 6; i++) {
        h1.refuseOpen();
        async.elapse(const Duration(seconds: 2));
        expect(h1.listens, i);
        expect(seen.rows, hasLength(i));
      }
      seen.sub.cancel();
    });
  });

  test('the server confirming the cached rows starts the count over, and is '
      'not a change to the reader', () {
    fakeAsync((async) {
      final h1 = households['h1']!..accept('Mjölk', cachedFirst: true);
      final seen = listen();
      async.flushMicrotasks();
      expect(seen.rows, hasLength(1));

      for (var i = 2; i < 6; i++) {
        h1.refuseOpen();
        async.elapse(const Duration(seconds: 2));
        expect(h1.listens, i);
        expect(seen.rows, hasLength(i));
      }
      seen.sub.cancel();
    });
  });

  test('a join after the listener stopped starts it again', () {
    fakeAsync((async) {
      final h1 = households['h1']!..refuse();
      final seen = listen();
      async.elapse(const Duration(hours: 1));
      expect(h1.listens, 2);

      h1.accept('Mjölk');
      scope!.invalidate();
      async.flushMicrotasks();

      expect(seen.rows.last, ['Mjölk']);
      seen.sub.cancel();
    });
  });

  test('a scope change that names the same pantry leaves the listener be', () {
    fakeAsync((async) {
      final h1 = households['h1']!..accept('Mjölk');
      final seen = listen();
      async.flushMicrotasks();

      scope!.invalidate();
      async.elapse(const Duration(minutes: 1));

      expect(h1.listens, 1);
      expect(seen.rows, hasLength(1));
      seen.sub.cancel();
    });
  });

  test('cancel during the wait leaves no timer and no listener', () {
    fakeAsync((async) {
      final h1 = households['h1']!..refuse();
      final seen = listen();
      async.elapse(const Duration(seconds: 1));
      expect(async.pendingTimers, hasLength(1));

      seen.sub.cancel();
      expect(async.pendingTimers, isEmpty);
      scope!.invalidate();
      async.elapse(const Duration(hours: 1));
      expect(h1.listens, 1);
      expect(own.listens, 0);
    });
  });

  test('sign-out during the wait starts nothing for the old account', () {
    fakeAsync((async) {
      final h1 = households['h1']!..refuse();
      final seen = listen();
      async.elapse(const Duration(seconds: 1));

      scope = null;
      async.elapse(const Duration(hours: 1));

      expect(h1.listens, 1);
      expect(own.listens, 0);
      expect(async.pendingTimers, isEmpty);
      seen.sub.cancel();
    });
  });

  test('a join during the wait listens at once, and only once', () {
    fakeAsync((async) {
      final h1 = households['h1']!..refuse();
      final seen = listen();
      async.elapse(const Duration(seconds: 1));
      expect(h1.listens, 1);

      h1.accept('Mjölk');
      scope!.invalidate();
      async.flushMicrotasks();
      expect(h1.listens, 2);

      async.elapse(const Duration(hours: 1));
      expect(h1.listens, 2);
      seen.sub.cancel();
    });
  });

  test('cancel or sign-out while the standing is being read starts no '
      'listener', () {
    for (final signOut in [false, true]) {
      fakeAsync((async) {
        final pending = Completer<HouseholdShareStanding?>();
        scope = HouseholdPantryScope(
          weekEnabled: () => true,
          listEnabled: () => true,
          standing: (_) => pending.future,
        );
        final seen = listen();

        signOut ? scope = null : seen.sub.cancel();
        pending.complete(_member('h1'));
        async.flushMicrotasks();

        expect(households['h1']!.listens, 0, reason: 'signOut: $signOut');
        expect(own.listens, 0);
        if (signOut) seen.sub.cancel();
      });
    }
  });

  test('a failed standing read reaches the listener, and the next scope '
      'change listens', () {
    fakeAsync((async) {
      final h1 = households['h1']!..accept('Mjölk');
      var fail = true;
      scope = HouseholdPantryScope(
        weekEnabled: () => true,
        listEnabled: () => true,
        standing: (_) async => fail
            ? throw const HouseholdShareStandingUnknownException()
            : standing,
      );
      final seen = listen();
      async.flushMicrotasks();
      expect(seen.errors.single, isA<HouseholdShareStandingUnknownException>());

      fail = false;
      scope!.invalidate();
      async.flushMicrotasks();

      expect(h1.listens, 1);
      expect(seen.rows.last, ['Mjölk']);
      seen.sub.cancel();
    });
  });

  test('a listener refused because of the sign-out asks nothing more', () {
    fakeAsync((async) {
      final h1 = households['h1']!..accept('Mjölk');
      final seen = listen();
      async.flushMicrotasks();

      var told = 0;
      final old = scope!.changes.listen((_) => told++);
      scope = null;
      h1.refuseOpen();
      async.elapse(const Duration(hours: 1));

      expect(told, 0);
      expect(seen.errors, hasLength(1));
      expect(lookups, 1);
      expect(h1.listens, 1);
      expect(own.listens, 0);
      old.cancel();
      seen.sub.cancel();
    });
  });
}

/// A pantry whose listeners are answered as [accept] or [refuse] last said. A
/// refusal ends the listener, as Firestore does.
class _Pantry extends FirebasePantryRepository {
  factory _Pantry(String? householdId, FirebaseFirestore db) =>
      householdId == null
      ? _Pantry._own(db)
      : _Pantry._household(householdId, db);
  _Pantry._own(FirebaseFirestore db) : super(firestore: db);
  _Pantry._household(super.id, FirebaseFirestore db)
    : super.household(currentUserId: () => 'u1', firestore: db);

  final _open = <StreamController<PantrySnapshot>>[];
  int listens = 0;
  String? _served;
  String? _cachedFirst;
  bool _confirms = false;

  int get open => _open.where((c) => c.hasListener).length;

  /// With [cachedFirst], the cache's copy and then the server's confirmation,
  /// which carries the same list as `watchAllWithSource` promises.
  void accept(String name, {bool cachedFirst = false}) {
    _served = name;
    _confirms = cachedFirst;
  }

  void refuse({String? cachedFirst}) {
    _served = null;
    _cachedFirst = cachedFirst;
  }

  void refuseOpen() => [..._open].forEach(_refuse);

  void _refuse(StreamController<PantrySnapshot> c) {
    _open.remove(c);
    c.addError(
      FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
    );
    unawaited(c.close());
  }

  @override
  Stream<PantrySnapshot> watchAllWithSource(String userId) {
    late final StreamController<PantrySnapshot> c;
    c = StreamController<PantrySnapshot>(
      onListen: () {
        if (++listens > _runaway) return;
        _open.add(c);
        final served = _served;
        if (served != null) {
          final items = [_item(served)];
          if (_confirms) c.add((items: items, fromCache: true));
          c.add((items: items, fromCache: false));
          return;
        }
        final cached = _cachedFirst;
        if (cached != null) c.add((items: [_item(cached)], fromCache: true));
        _refuse(c);
      },
      onCancel: () => _open.remove(c),
    );
    return c.stream;
  }
}
