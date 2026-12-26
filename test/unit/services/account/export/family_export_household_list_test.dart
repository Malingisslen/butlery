/// Hushållet del 4: the household's list and pantry in the Art. 15 export.
///
/// Subject: the list rows and pantry rows of a household the requester is a
/// member of are exported as stored, other members' names and uids
/// included, stamps in UTC; above the cap the section carries the rows up to
/// it and a truncation flag, at the cap none; a household the requester is
/// not a member of yields no rows, and the read leaves an audit row.
library;

import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/shopping_weeks.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_data_export_repository.dart';
import 'package:butlery/repositories/firebase/firebase_diner_profile_repository.dart';
import 'package:butlery/repositories/firebase/firebase_family_rating_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_repository.dart';
import 'package:butlery/repositories/firebase/modules/household_list_row_payload.dart';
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

Map<String, dynamic> _listRow(String id) => {
  'id': id,
  'name': 'Mjölk',
  'amount': 1,
  'unit': 'l',
  'bought': true,
  'addedByUserId': _johan,
  'addedByDisplayName': 'Johan',
  'addedAt': Timestamp.fromDate(DateTime.parse('2026-12-15T08:00:00+01:00')),
  'purchasedByUserId': _malin,
  'purchasedByDisplayName': 'Malin',
  'assignedToUserId': null,
};

Map<String, dynamic> _pantryRow() => {
  'ingredientName': 'Ägg',
  'quantity': 6,
  'unit': 'st',
  'location': 'fridge',
  'updatedBy': _johan,
  'updatedAt': Timestamp.fromDate(DateTime.parse('2026-12-15T09:30:00+01:00')),
};

void main() {
  late FakeFirebaseFirestore fs;
  late FamilyExportManager manager;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() async {
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(
          user: FakeUser(uid: _malin),
          userId: _malin,
          isAuthenticated: true,
        );
    fs = FakeFirebaseFirestore();
    final auth = TestServiceLocator.get<AuthRepository>();
    final householdRepo = FirebaseHouseholdRepository(
      homeHouseholdFor: (_) => null,
      firestore: fs,
      authRepository: auth,
    );
    manager = FamilyExportManager(
      households: () => householdRepo,
      dinerProfiles: () => FirebaseDinerProfileRepository(
        firestore: fs,
        authRepository: auth,
        householdRepository: householdRepo,
      ),
      familyRatings: () => FirebaseFamilyRatingRepository(
        firestore: fs,
        authRepository: auth,
        householdRepository: householdRepo,
      ),
      dataExportRepository: FirebaseDataExportRepository(
        firestore: fs,
        authRepository: auth,
      ),
    );
    await fs
        .collection(FirestoreCollections.households)
        .doc(_hh)
        .set(_household(_hh, [_malin, _johan]).toFirestore());
  });

  CollectionReference<Map<String, dynamic>> listOf(String hid) => fs
      .collection(FirestoreCollections.households)
      .doc(hid)
      .collection(FirestoreCollections.householdLists)
      .doc(FirestoreCollections.householdMainList)
      .collection(FirestoreCollections.householdListItems);

  CollectionReference<Map<String, dynamic>> pantryOf(String hid) => fs
      .collection(FirestoreCollections.households)
      .doc(hid)
      .collection(FirestoreCollections.householdPantry);

  Future<void> seedPantry(int n) async {
    for (var i = 0; i < n; i++) {
      await pantryOf(_hh).doc('p${i.toString().padLeft(5, '0')}').set({
        ..._pantryRow(),
        'ingredientName': 'vara $i',
      });
    }
  }

  test('the collection names match the server\'s spelling in '
      'functions/src/shared/collections.ts', () {
    final ts = File(
      'functions/src/shared/collections.ts',
    ).readAsStringSync();
    expect(
      ts,
      contains('householdLists: "${FirestoreCollections.householdLists}"'),
    );
    expect(
      ts,
      contains(
        'householdListItems: "${FirestoreCollections.householdListItems}"',
      ),
    );
    expect(
      ts,
      contains('householdPantry: "${FirestoreCollections.householdPantry}"'),
    );
    expect(
      ts,
      contains(
        'HOUSEHOLD_MAIN_LIST = "${FirestoreCollections.householdMainList}"',
      ),
    );
  });

  test('list and pantry rows are exported as stored, other members\' names '
      'and uids kept, stamps in UTC', () async {
    await listOf(_hh).doc('row-1').set(_listRow('row-1'));
    await pantryOf(_hh).doc('pantry-1').set(_pantryRow());

    final out = await manager.exportFamily(_malin);

    final row = (out['household_list_items'] as List).single as Map;
    expect(row['row_id'], 'row-1');
    expect(row['name'], 'Mjölk');
    expect(row['addedByUserId'], _johan);
    expect(row['addedByDisplayName'], 'Johan');
    expect(row['purchasedByDisplayName'], 'Malin');
    expect(row['addedAt'], '2026-12-15T07:00:00.000Z');
    final pantry = (out['household_pantry'] as List).single as Map;
    expect(pantry['row_id'], 'pantry-1');
    expect(pantry['ingredientName'], 'Ägg');
    expect(pantry['updatedBy'], _johan);
    expect(pantry['updatedAt'], '2026-12-15T08:30:00.000Z');
    expect(out['household_list_note'], FamilyExportManager.householdListNote);
    expect(out.containsKey('household_list_items_truncated'), isFalse);
    expect(out.containsKey('household_pantry_truncated'), isFalse);
  });

  test('a row sent for two weeks is exported with its weeks '
      '(BUT-2548)', () async {
    await listOf(_hh)
        .doc('row-1')
        .set(
          HouseholdListRowPayload.row(
            UnifiedShoppingItem(
              id: 'row-1',
              name: 'gul lök',
              amount: 6,
              unit: 'st',
              origins:
                  ShoppingItemOrigins.of(const [
                    ShoppingItemOrigin(
                      recipeId: 'gryta',
                      recipeName: 'Gryta',
                      week: '2026-W53',
                    ),
                    ShoppingItemOrigin(
                      recipeId: 'soppa',
                      recipeName: 'Soppa',
                      week: '2027-W01',
                    ),
                  ]).withWeeks(
                    week: '2026-W53',
                    lastWeek: '2027-W01',
                    sent: ShoppingWeeks.of('2026-W53', '2027-W01'),
                  ),
            ),
            writer: _johan,
            exists: false,
          ),
        );

    final out = await manager.exportFamily(_malin);

    final row = (out['household_list_items'] as List).single as Map;
    final origins = row['origins'] as Map;
    expect(origins['week'], '2026-W53');
    expect(origins['lastWeek'], '2027-W01');
    expect(origins['sent'], {'from': '2026-W53', 'to': '2027-W01'});
    expect(
      // The first dish is in the row's own week, which is not repeated.
      [for (final e in origins['entries'] as List) (e as Map)['week']],
      [null, '2027-W01'],
    );
  });

  test('a household with no list or pantry exports empty sections', () async {
    final out = await manager.exportFamily(_malin);

    expect(out['household_list_items'], isEmpty);
    expect(out['household_pantry'], isEmpty);
  });

  test(
    'exactly the cap is complete: every row, across pages, no flag',
    () async {
      final cap = ExportPaginationHelper.getLimitForType('household_pantry');
      expect(cap, 1000, reason: 'the key must resolve to its own entry');
      await seedPantry(cap);

      final out = await manager.exportFamily(_malin);

      final rows = out['household_pantry'] as List;
      expect(rows, hasLength(cap));
      expect(
        rows.map((r) => (r as Map)['row_id']).toSet(),
        hasLength(cap),
        reason: 'no page may be read twice',
      );
      expect(out.containsKey('household_pantry_truncated'), isFalse);
    },
  );

  test(
    'one row past the cap: the rows up to it and a truncation flag',
    () async {
      final cap = ExportPaginationHelper.getLimitForType('household_pantry');
      await seedPantry(cap + 1);

      final out = await manager.exportFamily(_malin);

      expect(out['household_pantry'], hasLength(cap));
      expect(out['household_pantry_truncated'], isTrue);
    },
  );

  test('a list one row past its own cap: the rows up to it and a '
      'truncation flag', () async {
    final cap = ExportPaginationHelper.getLimitForType('household_list_items');
    expect(cap, 2000, reason: 'the key must resolve to its own entry');
    for (var i = 0; i <= cap; i++) {
      final id = 'r${i.toString().padLeft(5, '0')}';
      await listOf(_hh).doc(id).set(_listRow(id));
    }

    final out = await manager.exportFamily(_malin);

    final rows = out['household_list_items'] as List;
    expect(rows, hasLength(cap));
    expect(rows.map((r) => (r as Map)['row_id']).toSet(), hasLength(cap));
    expect(out['household_list_items_truncated'], isTrue);
  });

  FamilyExportManager managerFailing({
    Set<String> pantryOf = const {},
    Set<String> listOf = const {},
  }) {
    final auth = TestServiceLocator.get<AuthRepository>();
    final failing = _ReadFails(
      firestore: fs,
      authRepository: auth,
      failPantryFor: pantryOf,
      failListFor: listOf,
    );
    return FamilyExportManager(
      households: () => failing,
      dinerProfiles: () => FirebaseDinerProfileRepository(
        firestore: fs,
        authRepository: auth,
        householdRepository: failing,
      ),
      familyRatings: () => FirebaseFamilyRatingRepository(
        firestore: fs,
        authRepository: auth,
        householdRepository: failing,
      ),
      dataExportRepository: FirebaseDataExportRepository(
        firestore: fs,
        authRepository: auth,
      ),
    );
  }

  test(
    'a failed pantry read is reported under its own keys, the rest of '
    'the family section is kept, and the section is marked partial',
    () async {
      await listOf(_hh).doc('row-1').set(_listRow('row-1'));
      await pantryOf(_hh).doc('pantry-1').set(_pantryRow());

      final out = await managerFailing(pantryOf: {_hh}).exportFamily(_malin);

      expect(out['error_code'], 'family-export-partial');
      expect(out.containsKey('error'), isFalse);
      expect(out.containsKey('household_pantry'), isFalse);
      expect(
        out['household_pantry_error_code'],
        'household-pantry-export-failed',
      );
      expect(out['household_pantry_error'], isA<String>());
      expect((out['household_list_items'] as List).single, isA<Map>());
      expect(out.containsKey('weeks'), isTrue);
    },
  );

  test('a failed pantry read in another household also marks the section '
      'partial', () async {
    await fs
        .collection(FirestoreCollections.households)
        .doc('hh-z-other')
        .set(_household('hh-z-other', [_malin]).toFirestore());

    final out = await managerFailing(
      pantryOf: {'hh-z-other'},
    ).exportFamily(_malin);

    expect(out['error_code'], 'family-export-partial');
    expect(out.containsKey('household_pantry_error_code'), isFalse);
    final other = (out['other_households'] as List).single as Map;
    expect(
      other['household_pantry_error_code'],
      'household-pantry-export-failed',
    );
  });

  test('a failed list read is reported under its own keys, the pantry is '
      'still exported, and the section is marked partial', () async {
    await listOf(_hh).doc('row-1').set(_listRow('row-1'));
    await pantryOf(_hh).doc('pantry-1').set(_pantryRow());

    final out = await managerFailing(listOf: {_hh}).exportFamily(_malin);

    expect(out['error_code'], 'family-export-partial');
    expect(out.containsKey('error'), isFalse);
    expect(out.containsKey('household_list_items'), isFalse);
    expect(
      out['household_list_items_error_code'],
      'household-list-items-export-failed',
    );
    expect(out['household_list_items_error'], isA<String>());
    expect((out['household_pantry'] as List).single, isA<Map>());
  });

  test('with every read working the section carries no error_code', () async {
    final out = await managerFailing().exportFamily(_malin);

    expect(out.containsKey('error_code'), isFalse);
  });

  test('a household the requester is not a member of yields no rows, and '
      'each decision leaves an audit row', () async {
    final repo = FirebaseHouseholdRepository(
      homeHouseholdFor: (_) => null,
      firestore: fs,
      authRepository: TestServiceLocator.get<AuthRepository>(),
      auditRepository: FirebaseAuditRepository(fs),
    );
    await fs
        .collection(FirestoreCollections.households)
        .doc('hh-other')
        .set(_household('hh-other', [_johan]).toFirestore());
    await listOf('hh-other').doc('row-x').set(_listRow('row-x'));
    await pantryOf('hh-other').doc('pantry-x').set(_pantryRow());

    expect(await repo.exportListItems('hh-other', maxDocuments: 10), isEmpty);
    expect(await repo.exportPantry('hh-other', maxDocuments: 10), isEmpty);
    await repo.exportPantry(_hh, maxDocuments: 10);

    final rows = (await fs.collection('audit_logs').get()).docs
        .map((d) => d.data())
        .toList();
    expect(rows, hasLength(3));
    expect(
      [for (final r in rows) (r['resourceId'], r['granted'])],
      unorderedEquals([('hh-other', false), ('hh-other', false), (_hh, true)]),
    );

    final out = await manager.exportFamily(_malin);
    expect(out['household_list_items'], isEmpty);
    expect(out['household_pantry'], isEmpty);
    expect(out.containsKey('other_households'), isFalse);
  });
}

class _ReadFails extends FirebaseHouseholdRepository {
  _ReadFails({
    required super.firestore,
    required super.authRepository,
    required this.failPantryFor,
    required this.failListFor,
  }) : super(homeHouseholdFor: (_) => null);

  final Set<String> failPantryFor;
  final Set<String> failListFor;

  @override
  Future<List<({String id, Map<String, dynamic> data})>> exportListItems(
    String householdId, {
    required int maxDocuments,
  }) => failListFor.contains(householdId)
      ? throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable')
      : super.exportListItems(householdId, maxDocuments: maxDocuments);

  @override
  Future<List<({String id, Map<String, dynamic> data})>> exportPantry(
    String householdId, {
    required int maxDocuments,
  }) => failPantryFor.contains(householdId)
      ? throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable')
      : super.exportPantry(householdId, maxDocuments: maxDocuments);
}
