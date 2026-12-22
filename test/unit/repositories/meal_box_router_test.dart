/// BUT-2561: the router in front of the fridge and freezer boxes, and the
/// scope's answer it follows (`mealBoxHouseholdIdFor`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/repositories/firebase/firebase_meal_box_repository.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/meal_box_router.dart';
import 'package:butlery/services/menu/meal_box_service.dart';
import 'package:butlery/viewmodels/pantry/meal_boxes_viewmodel.dart';

import '../../infrastructure/mocks/production_mocks.dart';

void main() {
  late FakeFirebaseFirestore db;
  late bool weekOn;
  late bool listOn;
  late HouseholdShareStanding? standing;
  late int lookups;
  late Object? lookupError;
  late HouseholdPantryScope scope;
  late String? me;
  late MealBoxRouter router;
  late FakeAuthRepository auth;

  MealBox box(String title) => MealBox(
    id: '',
    recipeId: 'r1',
    recipeTitle: title,
    location: MealBoxLocation.fridge,
    storedOn: DateTime(2026, 12, 1),
    count: 2,
  );

  HouseholdShareStanding stand({
    bool shared = true,
    bool pantryMerged = false,
    bool mealBoxesMerged = false,
  }) => (
    householdId: 'h1',
    shared: shared,
    pantryMerged: pantryMerged,
    mealBoxesMerged: mealBoxesMerged,
  );

  FirebaseMealBoxRepository personalOf() =>
      FirebaseMealBoxRepository(firestore: db, authRepository: auth);

  MealBoxRouter routerWith({
    FirebaseMealBoxRepository Function(String householdId)? household,
  }) => MealBoxRouter(
    personal: personalOf(),
    scope: () => scope,
    currentUserId: () => me,
    household:
        household ??
        (hid) => FirebaseMealBoxRepository.household(
          hid,
          firestore: db,
          authRepository: auth,
        ),
  );

  setUp(() {
    db = FakeFirebaseFirestore();
    me = 'u1';
    auth = FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: 'u1'),
        userId: 'u1',
        isAuthenticated: true,
      );
    weekOn = true;
    listOn = true;
    standing = stand();
    lookups = 0;
    lookupError = null;
    scope = HouseholdPantryScope(
      weekEnabled: () => weekOn,
      listEnabled: () => listOn,
      standing: (_) async {
        lookups++;
        if (lookupError != null) throw lookupError!;
        return standing;
      },
    );
    router = routerWith();
  });

  Future<int> ownBoxes() async =>
      (await db.collection('users/u1/meal_boxes').get()).docs.length;
  Future<List<Map<String, dynamic>>> householdBoxes() async => [
    for (final d
        in (await db.collection('households/h1/household_meal_boxes').get())
            .docs)
      d.data(),
  ];

  group('which boxes', () {
    test(
      'a shared household with both flags on uses its boxes, stamped',
      () async {
        await router.add(box('Gryta'));

        expect(await ownBoxes(), 0);
        final rows = await householdBoxes();
        expect(rows.single['recipeTitle'], 'Gryta');
        expect(rows.single['updatedBy'], 'u1');
      },
    );

    test('with no household the own boxes are used', () async {
      standing = null;
      await router.add(box('Gryta'));
      expect(await ownBoxes(), 1);
      expect(await householdBoxes(), isEmpty);
    });

    test('a shared household before the boxes moved still uses the own boxes '
        'when the flags are off', () async {
      listOn = false;
      standing = stand(pantryMerged: true);
      await router.add(box('Gryta'));
      expect(await ownBoxes(), 1);
    });

    test('a merged pantry alone does not move the boxes: the own boxes show '
        'until the box merge ran', () async {
      listOn = false;
      standing = stand(pantryMerged: true, mealBoxesMerged: false);
      expect(await scope.mealBoxHouseholdIdFor('u1'), isNull);
    });

    test('flags off after the box merge still show the household\'s boxes, '
        'never an empty list', () async {
      await db.collection('households/h1/household_meal_boxes').doc('b1').set({
        'recipeTitle': 'Gryta',
        'location': 'fridge',
        'storedOn': Timestamp.fromDate(DateTime(2026, 12, 1)),
        'count': 3,
        'updatedAt': Timestamp.now(),
        'updatedBy': 'u2',
      });
      listOn = false;
      weekOn = true;
      standing = stand(shared: false, mealBoxesMerged: true);

      final boxes = await router.list();

      expect(boxes.single.recipeTitle, 'Gryta');
      // The week flag off too: nothing is read, the own boxes are used.
      weekOn = false;
      scope.invalidate();
      expect(await router.list(), isEmpty);
    });

    test(
      'the household of a household of one still shows after a merge',
      () async {
        standing = stand(shared: false, mealBoxesMerged: true);
        await router.add(box('Gryta'));
        expect(await householdBoxes(), hasLength(1));
      },
    );

    test(
      'signed out the own boxes are used without asking the scope',
      () async {
        me = null;
        final auth2 = FakeAuthRepository();
        final signedOut = MealBoxRouter(
          personal: FirebaseMealBoxRepository(
            firestore: db,
            authRepository: auth2,
          ),
          scope: () => scope,
          currentUserId: () => me,
          household: (hid) => throw StateError('not expected'),
        );
        await expectLater(signedOut.list(), throwsA(anything));
        expect(lookups, 0);
      },
    );

    test('the answer is kept: many calls cost one standing read', () async {
      await router.list();
      await router.list();
      await router.add(box('Gryta'));
      expect(lookups, 1);
    });

    test(
      'with the list flag on an unknown standing throws, not own boxes',
      () async {
        lookupError = const HouseholdShareStandingUnknownException();
        await expectLater(
          router.list(),
          throwsA(isA<HouseholdShareStandingUnknownException>()),
        );
      },
    );

    test(
      'with the list flag off an unknown standing uses the own boxes',
      () async {
        listOn = false;
        lookupError = const HouseholdShareStandingUnknownException();
        await router.add(box('Gryta'));
        expect(await ownBoxes(), 1);
      },
    );
  });

  test('a refused household write drops the kept standing', () async {
    final denying = routerWith(
      household: (hid) => _Denying(hid, db, auth),
    );
    var changes = 0;
    scope.changes.listen((_) => changes++);

    await expectLater(
      denying.add(box('Gryta')),
      throwsA(isA<FirebaseException>()),
    );
    await pumpEventQueue();

    expect(changes, 1);
    await expectLater(denying.list(), throwsA(isA<FirebaseException>()));
    expect(lookups, 2);
  });

  test('the fridge list, read again at every scope change, ends when the '
      'household always refuses (BUT-2615)', () async {
    final boxes = _Denying('h1', db, auth);
    final service = _Service(routerWith(household: (_) => boxes));
    final vm = MealBoxesViewModel(
      service: () => service,
      scopeChanges: scope.changes,
    );

    scope.invalidate();
    await pumpEventQueue(times: 500);

    expect(boxes.lists, 2);
    expect(lookups, 2);
    vm.dispose();
  });

  test(
    'a call the household answers makes the next refusal tell again',
    () async {
      final boxes = _Denying('h1', db, auth)..denies = false;
      final r = routerWith(household: (_) => boxes);
      var changes = 0;
      scope.changes.listen((_) => changes++);
      Future<void> refused() =>
          expectLater(r.list(), throwsA(isA<FirebaseException>()));

      boxes.denies = true;
      await refused();
      await refused();
      await pumpEventQueue();
      expect(changes, 1);

      boxes.denies = false;
      await r.list();
      boxes.denies = true;
      await refused();
      await pumpEventQueue();
      expect(changes, 2);
    },
  );

  test('the fridge list ends when the household answers the list but refuses '
      'to tidy one of its boxes (BUT-2615)', () async {
    final boxes = _RefusesTidy(
      [
        for (final id in ['fine', 'refused']) _stored(id),
      ],
      db,
      auth,
    );
    final service = _Service(routerWith(household: (_) => boxes));
    final vm = MealBoxesViewModel(
      service: () => service,
      scopeChanges: scope.changes,
    );
    var changes = 0;
    scope.changes.listen((_) => changes++);

    scope.invalidate();
    await pumpEventQueue(times: 1000);

    expect(boxes.lists, 1);
    expect(boxes.refusals, 1);
    expect(changes, 1);
    expect(lookups, 1);
    expect(vm.boxes, hasLength(2));
    vm.dispose();
  });

  test('a refusal in an earlier sign-in does not silence the next', () async {
    final boxes = _Denying('h1', db, auth);
    final denying = routerWith(household: (_) => boxes);
    await expectLater(denying.list(), throwsA(isA<FirebaseException>()));

    scope = HouseholdPantryScope(
      weekEnabled: () => true,
      listEnabled: () => true,
      standing: (_) async => stand(),
    );
    var changes = 0;
    scope.changes.listen((_) => changes++);
    await expectLater(denying.list(), throwsA(isA<FirebaseException>()));
    await pumpEventQueue();

    expect(changes, 1);
  });

  test('a refusal of the own boxes does not touch the standing', () async {
    standing = null;
    var changes = 0;
    scope.changes.listen((_) => changes++);
    final denyingOwn = MealBoxRouter(
      personal: _DenyingOwn(db, auth),
      scope: () => scope,
      currentUserId: () => me,
      household: (hid) => throw StateError('not expected'),
    );

    await expectLater(
      denyingOwn.add(box('Gryta')),
      throwsA(isA<FirebaseException>()),
    );
    await pumpEventQueue();
    expect(changes, 0);
  });

  test(
    'a step and a delete go to the chosen boxes',
    () async {
      final id = await router.add(box('Gryta'));
      await router.adjustCount(id, 2);
      expect((await householdBoxes()).single['count'], 4);
      await router.delete(id);
      expect(await householdBoxes(), isEmpty);
    },
  );

  test('three members open the same fridge and see one list; the standing is '
      'read once each and nothing at construction', () async {
    final readsBy = <String, int>{};
    HouseholdPantryScope scopeOf(String uid) => HouseholdPantryScope(
      weekEnabled: () => true,
      listEnabled: () => true,
      standing: (_) async {
        readsBy[uid] = (readsBy[uid] ?? 0) + 1;
        return stand();
      },
    );
    MealBoxRouter routerOf(String uid) {
      final memberAuth = FakeAuthRepository()
        ..setAuthState(
          user: FakeUser(uid: uid),
          userId: uid,
          isAuthenticated: true,
        );
      final memberScope = scopeOf(uid);
      return MealBoxRouter(
        personal: FirebaseMealBoxRepository(
          firestore: db,
          authRepository: memberAuth,
        ),
        scope: () => memberScope,
        currentUserId: () => uid,
        household: (hid) => FirebaseMealBoxRepository.household(
          hid,
          firestore: db,
          authRepository: memberAuth,
        ),
      );
    }

    final routers = {
      for (final u in ['a', 'b', 'c']) u: routerOf(u),
    };
    expect(readsBy, isEmpty);

    await routers['a']!.add(box('Gryta'));
    for (final r in routers.values) {
      expect((await r.list()).map((b) => b.recipeTitle), ['Gryta']);
    }
    expect(readsBy, {'a': 1, 'b': 1, 'c': 1});
    expect((await householdBoxes()).single['updatedBy'], 'a');
  });
}

MealBox _stored(String id) => MealBox(
  id: id,
  recipeTitle: 'Gryta',
  location: MealBoxLocation.fridge,
  storedOn: DateTime(2026, 12, 1),
  count: 2,
);

/// `list` as `MealBoxService` makes it, tidying included, without the
/// signed-in check that needs the locator.
class _Service extends Fake implements MealBoxService {
  _Service(this._router);

  final MealBoxRouter _router;

  @override
  Future<List<MealBox>> list() async {
    final shown = <MealBox>[];
    for (final box in await _router.list()) {
      try {
        final tidied = await _router.tidy(
          box,
          today: DateTime(2026, 12, 22),
          emptyGrace: const Duration(days: 1),
        );
        if (tidied != null) shown.add(tidied);
      } catch (_) {
        shown.add(box);
      }
    }
    return shown;
  }
}

class _Denying extends FirebaseMealBoxRepository {
  _Denying(super.hid, FakeFirebaseFirestore db, auth)
    : super.household(firestore: db, authRepository: auth);

  @override
  Future<String> add(MealBox box) async =>
      throw FirebaseException(plugin: 'firestore', code: 'permission-denied');

  bool denies = true;
  int lists = 0;

  /// Past 50 it answers, so a caller asking forever fails instead of hanging.
  @override
  Future<List<MealBox>> list({int limit = 200}) async => ++lists > 50 || !denies
      ? const []
      : throw FirebaseException(plugin: 'firestore', code: 'permission-denied');
}

/// Answers the list and tidies every box but the one called "refused".
class _RefusesTidy extends FirebaseMealBoxRepository {
  _RefusesTidy(this._boxes, FakeFirebaseFirestore db, auth)
    : super.household('h1', firestore: db, authRepository: auth);

  final List<MealBox> _boxes;
  int lists = 0;
  int refusals = 0;

  /// Past 50 it is empty, so a caller asking forever fails instead of hanging.
  @override
  Future<List<MealBox>> list({int limit = 200}) async =>
      ++lists > 50 ? const [] : _boxes;

  @override
  Future<MealBox?> tidy(
    MealBox box, {
    required DateTime today,
    required Duration emptyGrace,
  }) async {
    if (box.id != 'refused') return box;
    refusals++;
    throw FirebaseException(plugin: 'firestore', code: 'permission-denied');
  }
}

class _DenyingOwn extends FirebaseMealBoxRepository {
  _DenyingOwn(FakeFirebaseFirestore db, auth)
    : super(firestore: db, authRepository: auth);

  @override
  Future<String> add(MealBox box) async =>
      throw FirebaseException(plugin: 'firestore', code: 'permission-denied');
}
