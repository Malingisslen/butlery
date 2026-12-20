/// Hushållet del 6: the household's dish wishes in the Art. 15 export.
///
/// Subject: the wishes of a household the requester is a member of are
/// exported through an allowlist (title, recipe id, proposer, account hearts,
/// children's hearts, creation time in UTC), without the document id,
/// `recipeOwnerId` or `contributorUserIds`; another member's proposal and
/// hearts are kept; a failed read is reported under its own keys and marks
/// the section partial; a household the requester left, or was never in,
/// yields no wishes.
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

/// A wish as the rules accept it: [_johan] proposed his own recipe, and
/// [_malin] and a child hearted it.
Map<String, dynamic> _wish({String title = 'Linssoppa'}) => {
  'recipeId': 'r1',
  'recipeOwnerId': _johan,
  'recipeTitle': title,
  'proposedBy': _johan,
  'votedInBy': [_johan, _malin],
  'forProfileIds': ['child-1'],
  'contributorUserIds': [_johan, _malin],
  'createdAt': Timestamp.fromDate(
    DateTime.parse('2026-12-15T09:30:00+01:00'),
  ),
  'updatedAt': Timestamp.fromDate(
    DateTime.parse('2026-12-16T10:00:00+01:00'),
  ),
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

  CollectionReference<Map<String, dynamic>> wishesOf(String hid) => fs
      .collection(FirestoreCollections.households)
      .doc(hid)
      .collection(FirestoreCollections.householdDishWishes);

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
      contains(
        'householdDishWishes: "${FirestoreCollections.householdDishWishes}"',
      ),
    );
  });

  test('a wish is exported through the allowlist: no document id, no '
      'recipeOwnerId, no contributorUserIds, creation time in UTC', () async {
    await wishesOf(_hh).doc('${_johan}_r1').set(_wish());

    final out = await managerOver(householdRepo).exportFamily(_malin);

    final wish = (out['dish_wishes'] as List).single as Map;
    expect(wish, {
      'recipe_title': 'Linssoppa',
      'recipe_id': 'r1',
      'proposed_by': _johan,
      'voted_in_by': [_johan, _malin],
      'for_profile_ids': ['child-1'],
      'created_at': '2026-12-15T08:30:00.000Z',
    });
    expect(out.toString(), isNot(contains('${_johan}_r1')));
    expect(out.containsKey('dish_wishes_truncated'), isFalse);
    expect(out.containsKey('error_code'), isFalse);
  });

  test(
    'a wish whose proposer was erased exports proposed_by as null',
    () async {
      await wishesOf(
        _hh,
      ).doc('${_johan}_r1').set({..._wish(), 'proposedBy': null});

      final out = await managerOver(householdRepo).exportFamily(_malin);

      final wish = (out['dish_wishes'] as List).single as Map;
      expect(wish.containsKey('proposed_by'), isTrue);
      expect(wish['proposed_by'], isNull);
    },
  );

  test('a household without wishes exports an empty section', () async {
    final out = await managerOver(householdRepo).exportFamily(_malin);

    expect(out['dish_wishes'], isEmpty);
  });

  test('a user with no household still gets the key, empty', () async {
    await fs.collection(FirestoreCollections.households).doc(_hh).delete();

    final out = await managerOver(householdRepo).exportFamily(_malin);

    expect(out.containsKey('dish_wishes'), isTrue);
    expect(out['dish_wishes'], isEmpty);
  });

  test('a failed wish read is reported under its own keys, the rest of the '
      'family section is kept, and the section is marked partial', () async {
    await wishesOf(_hh).doc('${_johan}_r1').set(_wish());
    final failing = _WishReadFails(
      firestore: fs,
      authRepository: TestServiceLocator.get<AuthRepository>(),
    );

    final out = await managerOver(failing).exportFamily(_malin);

    expect(out['error_code'], 'family-export-partial');
    expect(out.containsKey('error'), isFalse);
    expect(out.containsKey('dish_wishes'), isFalse);
    expect(out['dish_wishes_error_code'], 'dish-wishes-export-failed');
    expect(out['dish_wishes_error'], isA<String>());
    expect(out['household_meal_boxes'], isEmpty);
    expect(out.containsKey('weeks'), isTrue);
  });

  test(
    'a household the requester left is not exported, nor its wishes',
    () async {
      await seedHousehold('hh-left', [_johan]);
      await wishesOf(
        'hh-left',
      ).doc('${_johan}_r2').set(_wish(title: 'Kvar hos Johan'));
      await wishesOf(_hh).doc('${_johan}_r1').set(_wish());

      final out = await managerOver(householdRepo).exportFamily(_malin);

      expect(out.containsKey('other_households'), isFalse);
      expect(
        (out['dish_wishes'] as List).map((r) => (r as Map)['recipe_title']),
        ['Linssoppa'],
      );
      expect(out.toString(), isNot(contains('Kvar hos Johan')));
    },
  );

  test(
    'a non-member reads no wishes, and the refusal leaves an audit row',
    () async {
      await seedHousehold('hh-other', [_johan]);
      await wishesOf('hh-other').doc('${_johan}_r1').set(_wish());

      expect(
        await householdRepo.exportDishWishes('hh-other', maxDocuments: 10),
        isEmpty,
      );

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

class _WishReadFails extends FirebaseHouseholdRepository {
  _WishReadFails({required super.firestore, required super.authRepository})
    : super(homeHouseholdFor: (_) => null);

  @override
  Future<List<({String id, Map<String, dynamic> data})>> exportDishWishes(
    String householdId, {
    required int maxDocuments,
  }) => throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
}
