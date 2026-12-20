/// BUT-2561, boxes' vägval ⑤: a week's lunch takes are written to the boxes
/// the person's picker shows, in the week's own batch, for both week
/// repositories. The picker's answer is injected as `mealBoxHousehold`.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';
import 'package:butlery/repositories/firebase/firebase_weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

const _alice = 'user-alice';
const _bob = 'user-bob';
const _hid = 'hh1';
const _otherHid = 'hh2';
final _week = DateTime(2026, 2, 3);

FakeAuthRepository _auth() => FakeAuthRepository()
  ..setAuthState(
    user: FakeUser(uid: _alice),
    userId: _alice,
    isAuthenticated: true,
  );

/// [picker] is what the person's picker answers: a household id, null for
/// their own boxes, or a throw when [pickerThrows].
FirebaseHouseholdWeekPlanRepository _householdRepo(
  FakeFirebaseFirestore f,
  String? picker, {
  bool pickerThrows = false,
}) => FirebaseHouseholdWeekPlanRepository(
  homeHouseholdFor: (_) => null,
  firestore: f,
  authRepository: _auth(),
  mealBoxHousehold: (_) async {
    if (pickerThrows) throw const HouseholdShareStandingUnknownException();
    return picker;
  },
);

FirebaseWeeklyMenuPlanRepository _personalRepo(
  FakeFirebaseFirestore f,
  String? picker, {
  bool pickerThrows = false,
}) => FirebaseWeeklyMenuPlanRepository(
  firestore: f,
  authRepository: _auth(),
  mealBoxHousehold: (_) async {
    if (pickerThrows) throw const HouseholdShareStandingUnknownException();
    return picker;
  },
);

Future<void> _seedHousehold(FakeFirebaseFirestore f) async {
  final at = DateTime.utc(2026, 1, 1);
  final h = Household(
    id: _hid,
    name: 'Hemma',
    members: [
      for (final m in [_alice, _bob])
        HouseholdMember(
          userId: m,
          permission: SharedListPermission.edit,
          addedAt: at,
        ),
    ],
    createdBy: _alice,
    createdAt: at,
    updatedAt: at,
    sourceGroupId: 'group1',
    sourceGroupOwnerId: _alice,
  );
  await f
      .collection(FirestoreCollections.households)
      .doc(_hid)
      .set(h.toFirestore());
}

DocumentReference<Map<String, dynamic>> _householdBox(
  FakeFirebaseFirestore f, [
  String hid = _hid,
]) => f
    .collection('households')
    .doc(hid)
    .collection('household_meal_boxes')
    .doc('box1');

DocumentReference<Map<String, dynamic>> _ownBox(FakeFirebaseFirestore f) =>
    f.collection('users').doc(_alice).collection('meal_boxes').doc('box1');

Future<void> _seedBox(DocumentReference<Map<String, dynamic>> ref) => ref.set({
  'recipeTitle': 'Gryta',
  'location': 'fridge',
  'storedOn': Timestamp.fromDate(DateTime(2026, 2, 1)),
  'count': 6,
});

final _take = MealBoxTake(
  boxId: 'box1',
  key: '2026-02-03',
  portions: 2,
  recipeId: 'r1',
  recipeTitle: 'Gryta',
  location: MealBoxLocation.fridge,
  storedOn: DateTime.utc(2026, 2, 1),
);

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    await _seedHousehold(firestore);
  });

  WeeklyMenuPlan householdPlan() => WeeklyMenuPlan.emptyHousehold(
    householdId: _hid,
    date: _week,
  ).nextRevision();

  Future<bool> householdWeekSaved() async =>
      (await firestore
              .collection('households')
              .doc(_hid)
              .collection(FirestoreCollections.householdWeeks)
              .doc('2026-W06')
              .get())
          .exists;

  group('a household week', () {
    test('goes to the household boxes when the picker says that household, '
        'stamped with the writer', () async {
      await _seedBox(_householdBox(firestore));
      await _seedBox(_ownBox(firestore));

      await _householdRepo(
        firestore,
        _hid,
      ).saveWithMealBoxTakes(householdPlan(), [_take]);

      final data = (await _householdBox(firestore).get()).data()!;
      expect((data['takes'] as Map)['2026-02-03'], 2);
      expect(data['updatedBy'], _alice);
      expect(data['count'], 6);
      expect((await _ownBox(firestore).get()).data()!['takes'], isNull);
      expect(await householdWeekSaved(), isTrue);
    });

    test(
      'a box that is not in the household is never created by a take',
      () async {
        await _householdRepo(
          firestore,
          _hid,
        ).saveWithMealBoxTakes(householdPlan(), [_take]);

        expect((await _householdBox(firestore).get()).exists, isFalse);
        expect(await householdWeekSaved(), isTrue);
      },
    );

    test(
      'with the picker on own boxes it takes from the own box as before',
      () async {
        await _seedBox(_ownBox(firestore));
        await _seedBox(_householdBox(firestore));

        await _householdRepo(
          firestore,
          null,
        ).saveWithMealBoxTakes(householdPlan(), [_take]);

        expect(
          ((await _ownBox(firestore).get()).data()!['takes']
              as Map)['2026-02-03'],
          2,
        );
        expect((await _householdBox(firestore).get()).data()!['takes'], isNull);
      },
    );

    test(
      'another household than the picker\'s: week saved, nothing taken',
      () async {
        await _seedBox(_ownBox(firestore));
        await _seedBox(_householdBox(firestore));
        await _seedBox(_householdBox(firestore, _otherHid));

        await _householdRepo(
          firestore,
          _otherHid,
        ).saveWithMealBoxTakes(householdPlan(), [_take]);

        expect((await _ownBox(firestore).get()).data()!['takes'], isNull);
        expect((await _householdBox(firestore).get()).data()!['takes'], isNull);
        expect(
          (await _householdBox(firestore, _otherHid).get()).data()!['takes'],
          isNull,
        );
        expect(await householdWeekSaved(), isTrue);
      },
    );

    test('a picker that cannot answer: week saved, nothing taken', () async {
      await _seedBox(_ownBox(firestore));
      await _seedBox(_householdBox(firestore));

      await _householdRepo(
        firestore,
        _hid,
        pickerThrows: true,
      ).saveWithMealBoxTakes(householdPlan(), [_take]);

      expect((await _ownBox(firestore).get()).data()!['takes'], isNull);
      expect((await _householdBox(firestore).get()).data()!['takes'], isNull);
      expect(await householdWeekSaved(), isTrue);
    });
  });

  group('the person\'s own week', () {
    WeeklyMenuPlan ownPlan() =>
        WeeklyMenuPlan.empty(userId: _alice, date: _week);

    Future<bool> ownWeekSaved() async =>
        (await firestore
                .collection(FirestoreCollections.weeklyMenuPlans)
                .doc(ownPlan().id)
                .get())
            .exists;

    test(
      'goes to the household boxes when the picker says a household',
      () async {
        await _seedBox(_householdBox(firestore));

        await _personalRepo(
          firestore,
          _hid,
        ).saveWithMealBoxTakes(ownPlan(), [_take]);

        final data = (await _householdBox(firestore).get()).data()!;
        expect((data['takes'] as Map)['2026-02-03'], 2);
        expect(data['updatedBy'], _alice);
        expect((await _ownBox(firestore).get()).exists, isFalse);
        expect(await ownWeekSaved(), isTrue);
      },
    );

    test('a household box that is gone is not recreated as a ghost', () async {
      await _personalRepo(
        firestore,
        _hid,
      ).saveWithMealBoxTakes(ownPlan(), [_take]);

      expect((await _householdBox(firestore).get()).exists, isFalse);
      expect((await _ownBox(firestore).get()).exists, isFalse);
      expect(await ownWeekSaved(), isTrue);
    });

    test('with the picker on own boxes the take is written as before, '
        'recreating a deleted box', () async {
      await _personalRepo(
        firestore,
        null,
      ).saveWithMealBoxTakes(ownPlan(), [_take]);

      final data = (await _ownBox(firestore).get()).data()!;
      expect((data['takes'] as Map)['2026-02-03'], 2);
      expect(data.containsKey('updatedBy'), isFalse);
    });

    test('a picker that cannot answer: week saved, nothing taken', () async {
      await _seedBox(_ownBox(firestore));
      await _seedBox(_householdBox(firestore));

      await _personalRepo(
        firestore,
        _hid,
        pickerThrows: true,
      ).saveWithMealBoxTakes(ownPlan(), [_take]);

      expect((await _ownBox(firestore).get()).data()!['takes'], isNull);
      expect((await _householdBox(firestore).get()).data()!['takes'], isNull);
      expect(await ownWeekSaved(), isTrue);
    });

    test('a week with no takes asks nobody and saves as before', () async {
      var asked = 0;
      final repo = FirebaseWeeklyMenuPlanRepository(
        firestore: firestore,
        authRepository: _auth(),
        mealBoxHousehold: (_) async {
          asked++;
          return null;
        },
      );

      await repo.save(ownPlan());

      expect(asked, 0);
      expect(await ownWeekSaved(), isTrue);
    });
  });
}
