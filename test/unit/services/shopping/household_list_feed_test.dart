/// Whether the signed-in person has the household's shared list, and that
/// list live (del 4).
library;

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/firebase/household_shopping_repository.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/shopping/household_list_feed.dart';

class _MockScope extends Mock implements HouseholdPantryScope {}

class _MockRepository extends Mock
    implements FirebaseHouseholdShoppingRepository {}

const _hid = 'hh1';

HouseholdShareStanding _standing({bool shared = true, bool merged = false}) => (
  householdId: _hid,
  shared: shared,
  pantryMerged: merged,
  mealBoxesMerged: false,
);

void main() {
  late _MockScope scope;
  late _MockRepository repository;
  late StreamController<List<UnifiedShoppingItem>> rows;
  late StreamController<void> scopeChanges;
  late HouseholdListFeed feed;
  late List<UnifiedShoppingList?> emitted;
  late StreamSubscription<UnifiedShoppingList?> sub;

  void answerStanding(HouseholdShareStanding? standing) => when(
    () => scope.standingFor(any()),
  ).thenAnswer((_) async => standing);

  Future<void> start() async {
    sub = feed.watch().listen(emitted.add);
    await pumpEventQueue();
  }

  setUp(() {
    scope = _MockScope();
    repository = _MockRepository();
    rows = StreamController<List<UnifiedShoppingItem>>();
    scopeChanges = StreamController<void>.broadcast();
    emitted = [];
    when(() => scope.listEnabled).thenReturn(true);
    when(() => scope.changes).thenAnswer((_) => scopeChanges.stream);
    when(() => scope.invalidate()).thenReturn(null);
    when(() => repository.householdId).thenReturn(_hid);
    when(() => repository.answeredByServer).thenReturn(false);
    when(() => repository.watch()).thenAnswer((_) => rows.stream);
    feed = HouseholdListFeed(
      scope: () => scope,
      currentUserId: () => 'u1',
      repositoryFor: (_) => repository,
    );
  });

  tearDown(() async {
    await sub.cancel();
    feed.stop();
    unawaited(rows.close());
    await scopeChanges.close();
  });

  test('a household with the list switched on and shared shows its rows as '
      'a household list', () async {
    answerStanding(_standing());
    await start();

    rows.add([UnifiedShoppingItem(id: 'r1', name: 'Mjölk', amount: 1)]);
    await pumpEventQueue();

    final list = emitted.single!;
    expect(list.id, UnifiedShoppingList.householdListId);
    expect(list.type, ListType.household);
    expect(list.items.single.id, 'r1');
    expect(
      feed.repositoryFor(UnifiedShoppingList.householdListId),
      same(repository),
    );
    expect(feed.repositoryFor('some-personal-list'), isNull);
  });

  test('a pantry merged into the household without sharing the list shows '
      'no list', () async {
    answerStanding(_standing(shared: false, merged: true));
    await start();

    verifyNever(() => repository.watch());
    expect(emitted.whereType<UnifiedShoppingList>(), isEmpty);
    expect(feed.repositoryFor(UnifiedShoppingList.householdListId), isNull);
  });

  test('with the list switched off nothing is shown and the standing is '
      'not even read', () async {
    when(() => scope.listEnabled).thenReturn(false);
    answerStanding(_standing());
    await start();

    verifyNever(() => scope.standingFor(any()));
    verifyNever(() => repository.watch());
    expect(feed.repositoryFor(UnifiedShoppingList.householdListId), isNull);
  });

  test('switching the list off while it is shown takes it away', () async {
    answerStanding(_standing());
    await start();
    expect(feed.repositoryFor(UnifiedShoppingList.householdListId), isNotNull);

    when(() => scope.listEnabled).thenReturn(false);
    scopeChanges.add(null);
    await pumpEventQueue();

    expect(emitted.last, isNull);
    expect(feed.repositoryFor(UnifiedShoppingList.householdListId), isNull);
  });

  test('an unknown standing shows no list when none was shown', () async {
    when(
      () => scope.standingFor(any()),
    ).thenAnswer(
      (_) async => throw const HouseholdShareStandingUnknownException(),
    );
    await start();

    expect(emitted, isEmpty);
    verifyNever(() => repository.watch());
  });

  test('an unknown standing keeps the list that is shown instead of taking '
      'it away', () async {
    answerStanding(_standing());
    await start();
    when(
      () => scope.standingFor(any()),
    ).thenAnswer(
      (_) async => throw const HouseholdShareStandingUnknownException(),
    );

    scopeChanges.add(null);
    await pumpEventQueue();

    expect(emitted, isEmpty);
    expect(feed.repositoryFor(UnifiedShoppingList.householdListId), isNotNull);
  });

  test('a permission-denied rows stream makes the scope ask again; another '
      'error does not', () async {
    answerStanding(_standing());
    await start();

    rows.addError(
      FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
    );
    await pumpEventQueue();
    verifyNever(() => scope.invalidate());

    rows.addError(
      FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
    );
    await pumpEventQueue();
    verify(() => scope.invalidate()).called(1);
  });

  group('listener lifecycle', () {
    late List<StreamController<List<UnifiedShoppingItem>>> listens;

    // A Firestore listener ended by a refusal cannot be listened to again, so
    // each watch() hands out a fresh stream, as the real repository does.
    void freshStreamPerWatch() {
      listens = [];
      when(() => repository.watch()).thenAnswer((_) {
        final c = StreamController<List<UnifiedShoppingItem>>();
        listens.add(c);
        return c.stream;
      });
    }

    void denyLatest() => listens.last.addError(
      FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
    );

    test('stop() releases the row listener', () async {
      answerStanding(_standing());
      await start();
      expect(rows.hasListener, isTrue);

      feed.stop();
      await pumpEventQueue();

      expect(rows.hasListener, isFalse);
      expect(feed.repositoryFor(UnifiedShoppingList.householdListId), isNull);
    });

    test(
      'the household going away drops the row listener and emits null',
      () async {
        answerStanding(_standing());
        await start();
        expect(rows.hasListener, isTrue);

        answerStanding(null);
        scopeChanges.add(null);
        await pumpEventQueue();

        expect(rows.hasListener, isFalse);
        expect(emitted.last, isNull);
      },
    );

    test('a resolve still reading the standing when stop() runs installs no '
        'listener afterwards', () async {
      final pending = Completer<HouseholdShareStanding?>();
      when(() => scope.standingFor(any())).thenAnswer((_) => pending.future);
      await start();

      feed.stop();
      pending.complete(_standing());
      await pumpEventQueue();

      verifyNever(() => repository.watch());
      expect(rows.hasListener, isFalse);
    });

    test('an older resolve that answers after a newer one installs no '
        'listener', () async {
      final slow = Completer<HouseholdShareStanding?>();
      var calls = 0;
      when(() => scope.standingFor(any())).thenAnswer((_) {
        calls++;
        return calls == 1 ? slow.future : Future.value(null);
      });
      await start();
      scopeChanges.add(null);
      await pumpEventQueue();

      slow.complete(_standing());
      await pumpEventQueue();

      verifyNever(() => repository.watch());
      expect(rows.hasListener, isFalse);
    });

    test('after permission-denied a re-resolve to the same household listens '
        'again', () async {
      freshStreamPerWatch();
      answerStanding(_standing());
      await start();
      expect(listens, hasLength(1));

      denyLatest();
      await pumpEventQueue();
      verify(() => scope.invalidate()).called(1);
      expect(listens.first.hasListener, isFalse);
      expect(feed.repositoryFor(UnifiedShoppingList.householdListId), isNull);

      scopeChanges.add(null);
      await pumpEventQueue();

      expect(listens, hasLength(2));
      expect(listens.last.hasListener, isTrue);
      listens.last.add([
        UnifiedShoppingItem(id: 'r1', name: 'Mjölk', amount: 1),
      ]);
      await pumpEventQueue();
      expect(emitted.single!.items.single.id, 'r1');
    });

    test(
      'a second denial in a row takes the list away and asks only once',
      () async {
        freshStreamPerWatch();
        answerStanding(_standing());
        await start();

        denyLatest();
        await pumpEventQueue();
        scopeChanges.add(null);
        await pumpEventQueue();
        expect(emitted, isEmpty);

        denyLatest();
        await pumpEventQueue();

        expect(emitted.single, isNull);
        verify(() => scope.invalidate()).called(1);
        expect(listens.last.hasListener, isFalse);
      },
    );

    test('data from the server between two denials clears the mark, so the '
        'second denial asks again instead of giving up', () async {
      freshStreamPerWatch();
      when(() => repository.answeredByServer).thenReturn(true);
      answerStanding(_standing());
      await start();

      denyLatest();
      await pumpEventQueue();
      scopeChanges.add(null);
      await pumpEventQueue();
      listens.last.add([
        UnifiedShoppingItem(id: 'r1', name: 'Mjölk', amount: 1),
      ]);
      await pumpEventQueue();

      denyLatest();
      await pumpEventQueue();

      verify(() => scope.invalidate()).called(2);
      expect(emitted.whereType<UnifiedShoppingList>(), hasLength(1));
      expect(emitted.last, isNotNull);
    });

    test(
      'cached rows before every refusal still end after two (BUT-2615)',
      () async {
        freshStreamPerWatch();
        answerStanding(_standing());
        when(
          () => scope.invalidate(),
        ).thenAnswer((_) => scopeChanges.add(null));
        await start();

        for (var i = 0; i < 5; i++) {
          if (!listens.last.hasListener) break;
          listens.last.add([
            UnifiedShoppingItem(id: 'r1', name: 'Mjölk', amount: 1),
          ]);
          denyLatest();
          await pumpEventQueue();
        }

        expect(listens, hasLength(2));
        verify(() => scope.invalidate()).called(1);
        expect(emitted.last, isNull);
      },
    );

    test('a person who left and joined again is asked about anew at the next '
        'refusal', () async {
      freshStreamPerWatch();
      answerStanding(_standing());
      await start();
      denyLatest();
      await pumpEventQueue();
      answerStanding(null);
      scopeChanges.add(null);
      await pumpEventQueue();

      answerStanding(_standing());
      scopeChanges.add(null);
      await pumpEventQueue();
      expect(listens, hasLength(2));
      denyLatest();
      await pumpEventQueue();

      verify(() => scope.invalidate()).called(2);
    });

    test('a person who left after a permission-denied loses the list still '
        'on screen', () async {
      freshStreamPerWatch();
      answerStanding(_standing());
      await start();
      listens.last.add([
        UnifiedShoppingItem(id: 'r1', name: 'Mjölk', amount: 1),
      ]);
      await pumpEventQueue();
      expect(emitted.last, isNotNull);

      denyLatest();
      await pumpEventQueue();
      answerStanding(null);
      scopeChanges.add(null);
      await pumpEventQueue();

      expect(emitted.last, isNull);
      expect(listens, hasLength(1));
      expect(feed.repositoryFor(UnifiedShoppingList.householdListId), isNull);
    });

    test('with the list switched off from the start, repeated scope changes '
        'say there is none once', () async {
      when(() => scope.listEnabled).thenReturn(false);
      answerStanding(_standing());
      await start();

      scopeChanges.add(null);
      await pumpEventQueue();
      scopeChanges.add(null);
      await pumpEventQueue();

      expect(emitted, [null]);
    });
  });
}
