/// BUT-2488 del 5: "När någon inte äter samma" on the household.
library;

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/firebase/firebase_household_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/fake_field_value_platform.dart';

void main() {
  late FakeFirebaseFirestore fs;

  FirebaseHouseholdRepository repo(String uid) => FirebaseHouseholdRepository(
    homeHouseholdFor: (_) => null,
    firestore: fs,
    authRepository: FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: uid),
        userId: uid,
        isAuthenticated: true,
      ),
  );
  Future<Map<String, dynamic>> doc() async =>
      (await fs.collection('households').doc('h').get()).data()!;

  setUp(() async {
    installFakeFieldValuePlatform();
    fs = FakeFirebaseFirestore();
    await fs
        .collection('households')
        .doc('h')
        .set(
          Household(
            id: 'h',
            name: 'Familjen',
            members: [
              for (final (uid, permission) in [
                ('admin', SharedListPermission.admin),
                ('viewer', SharedListPermission.view),
              ])
                HouseholdMember(
                  userId: uid,
                  permission: permission,
                  addedAt: DateTime.utc(2026),
                ),
            ],
            createdBy: 'admin',
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ).toFirestore(),
        );
  });

  test('any member sets it, and nothing else of the household', () async {
    final before = await doc();
    await repo('viewer').setMealFit('h', MealFit.personSwap);
    final after = await doc();
    expect(after['mealFit'], 'personSwap');
    expect(
      {
        for (final e in after.entries)
          if ('${e.value}' != '${before[e.key]}') e.key,
      },
      {'mealFit', 'updatedAt'},
    );
    expect(
      (await repo('admin').getActiveForUser('admin'))!.mealFit,
      MealFit.personSwap,
    );
  });

  test('back to the cautious one leaves no key', () async {
    await repo('admin').setMealFit('h', MealFit.personSwap);
    await repo('admin').setMealFit('h', MealFit.allFit);
    expect((await doc()).containsKey('mealFit'), isFalse);
  });

  test('someone outside the household cannot', () async {
    await expectLater(
      repo('stranger').setMealFit('h', MealFit.personSwap),
      throwsStateError,
    );
    expect((await doc()).containsKey('mealFit'), isFalse);
  });

  test('a stored word nobody knows reads as the cautious one', () {
    for (final raw in [null, '', 'annat', 1, true]) {
      expect(MealFit.read(raw), MealFit.allFit);
    }
  });
}
