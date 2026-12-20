/// Hushållet del 4 (matlådorna): the household's fridge and freezer boxes in
/// the Art. 15 export.
///
/// Subject: the boxes of a household the requester is a member of are
/// exported as stored, another member's `updatedBy` included, stamps in UTC;
/// up to 300 with no flag, above it the first 300 and a truncation flag; a
/// failed read is reported under its own keys and marks the section partial;
/// a household the requester left, or was never in, yields no boxes.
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
import 'package:butlery/services/account/export/export_pagination_helper.dart';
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

Map<String, dynamic> _box({String title = 'Linssoppa'}) => {
  'recipeId': 'r1',
  'recipeTitle': title,
  'location': 'freezer',
  'storedOn': Timestamp.fromDate(DateTime.parse('2026-12-01T00:00:00+01:00')),
  'count': 3,
  'takes': {'2026-12-21': 1},
  'updatedBy': _johan,
  'updatedAt': Timestamp.fromDate(DateTime.parse('2026-12-15T09:30:00+01:00')),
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

  CollectionReference<Map<String, dynamic>> boxesOf(String hid) => fs
      .collection(FirestoreCollections.households)
      .doc(hid)
      .collection(FirestoreCollections.householdMealBoxes);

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
        'householdMealBoxes: "${FirestoreCollections.householdMealBoxes}"',
      ),
    );
  });

  test("boxes are exported as stored, another member's updatedBy kept, "
      'stamps in UTC, and the note names them', () async {
    await boxesOf(_hh).doc('box-1').set(_box());

    final out = await managerOver(householdRepo).exportFamily(_malin);

    final box = (out['household_meal_boxes'] as List).single as Map;
    expect(box['row_id'], 'box-1');
    expect(box['recipeTitle'], 'Linssoppa');
    expect(box['recipeId'], 'r1');
    expect(box['count'], 3);
    expect(box['takes'], {'2026-12-21': 1});
    expect(box['updatedBy'], _johan);
    expect(box['updatedAt'], '2026-12-15T08:30:00.000Z');
    expect(box['storedOn'], '2026-11-30T23:00:00.000Z');
    expect(out.containsKey('household_meal_boxes_truncated'), isFalse);
    expect(out['household_list_note'], contains('household_meal_boxes'));
    expect(out.containsKey('error_code'), isFalse);
  });

  test('a household without boxes exports an empty section', () async {
    final out = await managerOver(householdRepo).exportFamily(_malin);

    expect(out['household_meal_boxes'], isEmpty);
  });

  test('a user with no household still gets the key, empty', () async {
    await fs.collection(FirestoreCollections.households).doc(_hh).delete();

    final out = await managerOver(householdRepo).exportFamily(_malin);

    expect(out.containsKey('household_meal_boxes'), isTrue);
    expect(out['household_meal_boxes'], isEmpty);
  });

  test('exactly 300 boxes are complete, with no flag', () async {
    final cap = ExportPaginationHelper.getLimitForType('household_meal_boxes');
    expect(cap, 300, reason: 'the key must resolve to its own entry');
    for (var i = 0; i < cap; i++) {
      await boxesOf(_hh).doc('b${i.toString().padLeft(4, '0')}').set(_box());
    }

    final out = await managerOver(householdRepo).exportFamily(_malin);

    final rows = out['household_meal_boxes'] as List;
    expect(rows, hasLength(cap));
    expect(rows.map((r) => (r as Map)['row_id']).toSet(), hasLength(cap));
    expect(out.containsKey('household_meal_boxes_truncated'), isFalse);
  });

  test('one box past 300: the first 300 and a truncation flag', () async {
    final cap = ExportPaginationHelper.getLimitForType('household_meal_boxes');
    for (var i = 0; i <= cap; i++) {
      await boxesOf(_hh).doc('b${i.toString().padLeft(4, '0')}').set(_box());
    }

    final out = await managerOver(householdRepo).exportFamily(_malin);

    final rows = out['household_meal_boxes'] as List;
    expect(rows, hasLength(cap));
    expect((rows.last as Map)['row_id'], 'b0299');
    expect(out['household_meal_boxes_truncated'], isTrue);
  });

  test('a failed box read is reported under its own keys, the rest of the '
      'family section is kept, and the section is marked partial', () async {
    await boxesOf(_hh).doc('box-1').set(_box());
    final failing = _BoxReadFails(
      firestore: fs,
      authRepository: TestServiceLocator.get<AuthRepository>(),
    );

    final out = await managerOver(failing).exportFamily(_malin);

    expect(out['error_code'], 'family-export-partial');
    expect(out.containsKey('error'), isFalse);
    expect(out.containsKey('household_meal_boxes'), isFalse);
    expect(
      out['household_meal_boxes_error_code'],
      'household-meal-boxes-export-failed',
    );
    expect(out['household_meal_boxes_error'], isA<String>());
    expect(out['household_pantry'], isEmpty);
    expect(out.containsKey('weeks'), isTrue);
  });

  test(
    'a household the requester left is not exported, nor its boxes',
    () async {
      await seedHousehold('hh-left', [_johan]);
      await boxesOf('hh-left').doc('box-l').set(_box(title: 'Kvar hos Johan'));
      await boxesOf(_hh).doc('box-1').set(_box());

      final out = await managerOver(householdRepo).exportFamily(_malin);

      expect(out.containsKey('other_households'), isFalse);
      expect(
        (out['household_meal_boxes'] as List).map((r) => (r as Map)['row_id']),
        ['box-1'],
      );
      expect(out.toString(), isNot(contains('Kvar hos Johan')));
    },
  );

  test(
    'a non-member reads no boxes, and the refusal leaves an audit row',
    () async {
      await seedHousehold('hh-other', [_johan]);
      await boxesOf('hh-other').doc('box-x').set(_box());

      expect(
        await householdRepo.exportMealBoxes('hh-other', maxDocuments: 10),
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

class _BoxReadFails extends FirebaseHouseholdRepository {
  _BoxReadFails({required super.firestore, required super.authRepository})
    : super(homeHouseholdFor: (_) => null);

  @override
  Future<List<({String id, Map<String, dynamic> data})>> exportMealBoxes(
    String householdId, {
    required int maxDocuments,
  }) => throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
}
