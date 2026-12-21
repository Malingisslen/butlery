/// Hushållet del 5b: a member's own trip in the Art. 15 export.
///
/// Subject: for each household the requester is a member of, the family
/// section carries the requester's own trip (`from`, `to`) and nothing else
/// from the trip document; another member's trip is not exported; no trip
/// gives an empty list; a failed read is reported under its own keys and
/// marks the section partial; a non-member reads nothing.
library;

import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_data_export_repository.dart';
import 'package:butlery/repositories/firebase/firebase_diner_profile_repository.dart';
import 'package:butlery/repositories/firebase/firebase_family_rating_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/account/export/family_export_manager.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../test_support/base_unit_test.dart';

const _malin = 'user-malin';
const _johan = 'user-johan';
const _hh = 'hh-duo';

Household _household(String id, List<String> members) => Household(
  id: id,
  name: Household.defaultName,
  members: [
    for (final m in members)
      HouseholdMember(
        userId: m,
        permission: SharedListPermission.view,
        addedAt: DateTime.utc(2026, 1, 1),
      ),
  ],
  createdBy: members.first,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

/// A trip as the rules accept it.
Map<String, dynamic> _trip(String uid, {String from = '2026-12-21'}) => {
  'uid': uid,
  'from': from,
  'to': '2026-12-24',
  'updatedAt': Timestamp.fromDate(DateTime.utc(2026, 12, 20, 9)),
};

void main() {
  late FakeFirebaseFirestore fs;
  late FirebaseHouseholdRepository householdRepo;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  FamilyExportManager managerOver(FirebaseHouseholdRepository households) {
    final auth = TestServiceLocator.get<AuthRepository>();
    return FamilyExportManager(
      households: () => households,
      dinerProfiles: () => FirebaseDinerProfileRepository(
        firestore: fs,
        authRepository: auth,
        householdRepository: households,
      ),
      familyRatings: () => FirebaseFamilyRatingRepository(
        firestore: fs,
        authRepository: auth,
        householdRepository: households,
      ),
      dataExportRepository: FirebaseDataExportRepository(
        firestore: fs,
        authRepository: auth,
      ),
    );
  }

  CollectionReference<Map<String, dynamic>> tripsOf(String hid) => fs
      .collection(FirestoreCollections.households)
      .doc(hid)
      .collection(FirestoreCollections.householdAway);

  Future<void> seedHousehold(String hid, List<String> members) => fs
      .collection(FirestoreCollections.households)
      .doc(hid)
      .set(_household(hid, members).toFirestore());

  setUp(() async {
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(
          user: FakeUser(uid: _malin),
          userId: _malin,
          isAuthenticated: true,
        );
    fs = FakeFirebaseFirestore();
    householdRepo = FirebaseHouseholdRepository(
      homeHouseholdFor: (_) => null,
      firestore: fs,
      authRepository: TestServiceLocator.get<AuthRepository>(),
      auditRepository: FirebaseAuditRepository(fs),
    );
    await seedHousehold(_hh, [_malin, _johan]);
  });

  test("the collection name matches the server's spelling in "
      'functions/src/shared/collections.ts', () {
    expect(
      File('functions/src/shared/collections.ts').readAsStringSync(),
      contains('householdAway: "${FirestoreCollections.householdAway}"'),
    );
  });

  test("the requester's own trip is exported as from and to only, and "
      "another member's trip is not", () async {
    await tripsOf(_hh).doc(_malin).set(_trip(_malin));
    await tripsOf(_hh).doc(_johan).set(_trip(_johan, from: '2026-12-22'));

    final out = await managerOver(householdRepo).exportFamily(_malin);

    expect(out['household_away'], [
      {'from': '2026-12-21', 'to': '2026-12-24'},
    ]);
    expect(out.toString(), isNot(contains('2026-12-22')));
    expect(out.toString(), isNot(contains(_johan)));
    expect(out.containsKey('error_code'), isFalse);
  });

  test('no own trip exports an empty list, even when another member has '
      'one', () async {
    await tripsOf(_hh).doc(_johan).set(_trip(_johan));

    final out = await managerOver(householdRepo).exportFamily(_malin);

    expect(out['household_away'], isEmpty);
  });

  test('a user with no household still gets the key, empty', () async {
    await fs.collection(FirestoreCollections.households).doc(_hh).delete();

    final out = await managerOver(householdRepo).exportFamily(_malin);

    expect(out.containsKey('household_away'), isTrue);
    expect(out['household_away'], isEmpty);
  });

  test('a second household carries its own trip beside the first', () async {
    await seedHousehold('hh-group', [_malin]);
    await tripsOf(_hh).doc(_malin).set(_trip(_malin));
    await tripsOf(
      'hh-group',
    ).doc(_malin).set(_trip(_malin, from: '2026-12-23'));

    final out = await managerOver(householdRepo).exportFamily(_malin);

    final all = [
      ...out['household_away'] as List,
      for (final h in out['other_households'] as List)
        ...(h as Map)['household_away'] as List,
    ];
    expect(all.map((t) => (t as Map)['from']).toSet(), {
      '2026-12-21',
      '2026-12-23',
    });
  });

  test('a failed trip read is reported under its own keys, the rest of the '
      'family section is kept, and the section is marked partial', () async {
    await tripsOf(_hh).doc(_malin).set(_trip(_malin));
    final failing = _AwayReadFails(
      firestore: fs,
      authRepository: TestServiceLocator.get<AuthRepository>(),
    );

    final out = await managerOver(failing).exportFamily(_malin);

    expect(out['error_code'], 'family-export-partial');
    expect(out.containsKey('error'), isFalse);
    expect(out.containsKey('household_away'), isFalse);
    expect(out['household_away_error_code'], 'household-away-export-failed');
    expect(out['household_away_error'], isA<String>());
    expect(out['dish_wishes'], isEmpty);
    expect(out.containsKey('weeks'), isTrue);
  });

  test(
    'a non-member reads no trip, and the refusal leaves an audit row',
    () async {
      await seedHousehold('hh-other', [_johan]);
      await tripsOf('hh-other').doc(_malin).set(_trip(_malin));

      expect(await householdRepo.exportOwnAway('hh-other'), isNull);

      final rows = (await fs.collection('audit_logs').get()).docs
          .map((d) => d.data())
          .toList();
      expect(
        [for (final r in rows) (r['resourceId'], r['granted'])],
        [('hh-other', false)],
      );
    },
  );
}

class _AwayReadFails extends FirebaseHouseholdRepository {
  _AwayReadFails({required super.firestore, required super.authRepository})
    : super(homeHouseholdFor: (_) => null);

  @override
  Future<Map<String, dynamic>?> exportOwnAway(String householdId) =>
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
}
