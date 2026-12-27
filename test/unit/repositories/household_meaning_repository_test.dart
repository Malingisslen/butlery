/// BUT-2483: `FirebaseHouseholdMeaningRepository` writes one key of the
/// household's `ingredientMeanings` per call and nothing else of it.
library;

import 'package:butlery/models/household.dart';
import 'package:butlery/models/ingredient_meanings.dart';
import 'package:butlery/repositories/firebase/firebase_household_meaning_repository.dart';
import 'package:butlery/repositories/interfaces/household_meaning_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/fake_field_value_platform.dart';

const _viewer = 'user-viewer';
const _admin = 'user-admin';
const _stranger = 'user-stranger';
const _hid = 'hh-1';

/// A server that answers every transaction with [code].
class _FailingFirestore extends FakeFirebaseFirestore {
  _FailingFirestore(this.code);
  final String code;

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async => throw FirebaseException(plugin: 'cloud_firestore', code: code);
}

FirebaseHouseholdMeaningRepository _repo(
  FakeFirebaseFirestore fs,
  String uid,
) {
  final auth = FakeAuthRepository()
    ..setAuthState(
      user: FakeUser(uid: uid),
      userId: uid,
      isAuthenticated: true,
    );
  return FirebaseHouseholdMeaningRepository(
    firestore: fs,
    authRepository: auth,
  );
}

Matcher _fails(HouseholdMeaningFailure reason) => throwsA(
  isA<HouseholdMeaningException>().having((e) => e.reason, 'reason', reason),
);

void main() {
  late FakeFirebaseFirestore fs;

  Future<void> seed(Map<String, String> answers) =>
      fs.collection('households').doc(_hid).set({
        ...Household(
          id: _hid,
          name: 'Familjen',
          members: [
            for (final (uid, permission) in [
              (_admin, SharedListPermission.admin),
              (_viewer, SharedListPermission.view),
            ])
              HouseholdMember(
                userId: uid,
                permission: permission,
                addedAt: DateTime.utc(2026),
              ),
          ],
          createdBy: _admin,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ).toFirestore(),
        'ingredientMeanings': answers,
      });

  Future<Map<String, dynamic>> doc() async =>
      (await fs.collection('households').doc(_hid).get()).data()!;

  setUp(() {
    installFakeFieldValuePlatform();
    fs = FakeFirebaseFirestore();
  });

  test('a view member sets one key; the rest stays', () async {
    await seed({'mirepoix': 'onion'});
    final before = await doc();
    await _repo(fs, _viewer).setMeaning(
      householdId: _hid,
      key: 'röd_zhoug',
      ingredientId: 'koriander',
    );
    final after = await doc();
    expect(after['ingredientMeanings'], {
      'mirepoix': 'onion',
      'röd_zhoug': 'koriander',
    });
    expect(after['ingredientMeaningKey'], 'röd_zhoug');
    expect(
      {
        for (final e in after.entries)
          if (e.value.toString() != before[e.key].toString()) e.key,
      },
      {'ingredientMeanings', 'ingredientMeaningKey', 'updatedAt'},
    );
  });

  test('null takes the key away', () async {
    await seed({'mirepoix': 'onion', 'zhoug': 'koriander'});
    await _repo(
      fs,
      _admin,
    ).setMeaning(householdId: _hid, key: 'zhoug', ingredientId: null);
    expect((await doc())['ingredientMeanings'], {'mirepoix': 'onion'});
  });

  test('someone outside the household, and a household that is gone', () async {
    await seed({});
    await expectLater(
      _repo(
        fs,
        _stranger,
      ).setMeaning(householdId: _hid, key: 'zhoug', ingredientId: 'onion'),
      _fails(HouseholdMeaningFailure.refused),
    );
    await expectLater(
      _repo(
        fs,
        _admin,
      ).setMeaning(householdId: 'borta', key: 'zhoug', ingredientId: 'onion'),
      _fails(HouseholdMeaningFailure.refused),
    );
    expect((await doc())['ingredientMeanings'], isEmpty);
  });

  test('a full household takes a changed answer but no new one', () async {
    await seed({
      for (var i = 0; i < IngredientMeanings.maxEntries; i++) 'k$i': 'onion',
    });
    final repo = _repo(fs, _admin);
    await expectLater(
      repo.setMeaning(householdId: _hid, key: 'ny', ingredientId: 'onion'),
      _fails(HouseholdMeaningFailure.full),
    );
    await repo.setMeaning(householdId: _hid, key: 'k0', ingredientId: 'salt');
    expect(((await doc())['ingredientMeanings'] as Map)['k0'], 'salt');
  });

  test('what the server answers decides the reason given', () async {
    for (final (code, reason) in [
      ('permission-denied', HouseholdMeaningFailure.refused),
      ('unavailable', HouseholdMeaningFailure.offline),
      ('aborted', HouseholdMeaningFailure.unknown),
    ]) {
      await expectLater(
        _repo(
          _FailingFirestore(code),
          _admin,
        ).setMeaning(householdId: _hid, key: 'zhoug', ingredientId: 'onion'),
        _fails(reason),
      );
    }
  });

  test('a key or id the rules would refuse is never sent', () async {
    await seed({});
    final repo = _repo(fs, _admin);
    expect(
      () => repo.setMeaning(householdId: _hid, key: 'A b', ingredientId: 'x'),
      throwsArgumentError,
    );
    expect(
      () => repo.setMeaning(householdId: _hid, key: 'a', ingredientId: 'x/y'),
      throwsArgumentError,
    );
  });

  test('only the caller\'s own households are read', () async {
    await seed({'zhoug': 'onion'});
    expect(await _repo(fs, _stranger).watchForUser(_admin).isEmpty, isTrue);
    final own = await _repo(fs, _viewer).watchForUser(_viewer).first;
    expect(own.households.single.ingredientMeanings, {'zhoug': 'onion'});
    expect(await _repo(fs, _stranger).readForUserFromServer(_admin), isEmpty);
  });
}
