/// Hushållet del 1: the household's shared weeks in the Art. 15 export.
///
/// Subject: every week of every household the requester is a member of is
/// exported, across pages and never capped; other members' names on dishes,
/// who eats and who is away stay, and so do the change stamps, their times
/// in UTC beside a note naming the phone's clock; `contributorUserIds` is
/// withheld, and a household the requester is not a member of yields no
/// weeks.
library;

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

Map<String, dynamic> _week(String hid) => {
  'userId': hid,
  'householdId': hid,
  'weekStartDate': Timestamp.fromDate(DateTime.utc(2026, 12, 7)),
  'createdAt': Timestamp.fromDate(DateTime.utc(2026, 12, 1)),
  'updatedAt': Timestamp.fromDate(DateTime.utc(2026, 12, 2)),
  'schemaVersion': 1,
  'revId': 'rev-1',
  'entries': [
    {
      'id': 'e1',
      'day': 'monday',
      'slot': 'middag',
      'recipeId': 'r1',
      'recipeTitle': 'Soppa',
      'proposedBy': _johan,
      'recipeOwnerId': _johan,
      'votedInBy': [_johan, _malin],
    },
  ],
  'presenceBySlot': {
    'monday': {
      'middag': [_malin, _johan],
    },
  },
  'awayBySlot': {
    'tuesday': {
      'middag': [_johan],
    },
  },
  'contributorUserIds': [_malin, _johan],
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

  CollectionReference<Map<String, dynamic>> weeksOf(String hid) => fs
      .collection(FirestoreCollections.households)
      .doc(hid)
      .collection(FirestoreCollections.householdWeeks);

  test('every week is exported across pages, never capped', () async {
    for (var i = 0; i < 230; i++) {
      await weeksOf(_hh)
          .doc('2026-W${i.toString().padLeft(3, '0')}')
          .set(
            _week(_hh),
          );
    }

    final out = await manager.exportFamily(_malin);

    final weeks = out['weeks'] as List;
    expect(weeks, hasLength(230));
    expect(
      weeks.map((w) => (w as Map)['week_key']).toSet(),
      hasLength(230),
      reason: 'no page may be read twice',
    );
  });

  test('other members stay on the week; contributorUserIds is withheld; '
      'stamps are UTC', () async {
    await weeksOf(_hh).doc('2026-W50').set(_week(_hh));

    final out = await manager.exportFamily(_malin);

    final week = (out['weeks'] as List).single as Map;
    expect(week['week_key'], '2026-W50');
    expect(week.containsKey('contributorUserIds'), isFalse);
    final entry = (week['entries'] as List).single as Map;
    expect(entry['proposedBy'], _johan);
    expect(entry['votedInBy'], [_johan, _malin]);
    expect(entry.containsKey('recipeOwnerId'), isFalse);
    expect(week['presenceBySlot'], {
      'monday': {
        'middag': [_malin, _johan],
      },
    });
    expect(week['awayBySlot'], {
      'tuesday': {
        'middag': [_johan],
      },
    });
    expect(week['weekStartDate'], '2026-12-07T00:00:00.000Z');
  });

  test('the week\'s review and cooked marks are exported as stored, in UTC, '
      'with contributorUserIds still withheld (del 8, K12)', () async {
    await weeksOf(_hh).doc('2026-W50').set({
      ..._week(_hh),
      'review': {
        'at': Timestamp.fromDate(DateTime.utc(2026, 12, 14, 19)),
        'auto': false,
        'undone': true,
      },
      'cooked': {'e1': Timestamp.fromDate(DateTime.utc(2026, 12, 8, 17))},
    });

    final out = await manager.exportFamily(_malin);

    final week = (out['weeks'] as List).single as Map;
    expect(week['review'], {
      'at': '2026-12-14T19:00:00.000Z',
      'auto': false,
      'undone': true,
    });
    expect(week['cooked'], {'e1': '2026-12-08T17:00:00.000Z'});
    expect(week.containsKey('contributorUserIds'), isFalse);
  });

  test('who last changed a dish and the week is exported as stored, times '
      'in UTC and labelled as the phone\'s clock (BUT-2561)', () async {
    final stamped = _week(_hh);
    final dish = Map<String, dynamic>.of(
      (stamped['entries'] as List).single as Map<String, dynamic>,
    );
    stamped['entries'] = [
      {
        ...dish,
        'changedBy': _johan,
        'changedAt': Timestamp.fromDate(
          DateTime.parse('2026-12-08T09:15:00+01:00'),
        ),
      },
    ];
    stamped['lastChangedBy'] = _johan;
    stamped['lastChangedAt'] = Timestamp.fromDate(
      DateTime.parse('2026-12-08T10:00:00+01:00'),
    );
    await weeksOf(_hh).doc('2026-W50').set(stamped);

    final out = await manager.exportFamily(_malin);

    final week = (out['weeks'] as List).single as Map;
    final entry = (week['entries'] as List).single as Map;
    expect(entry['changedBy'], _johan);
    expect(entry['changedAt'], '2026-12-08T08:15:00.000Z');
    expect(week['lastChangedBy'], _johan);
    expect(week['lastChangedAt'], '2026-12-08T09:00:00.000Z');
    expect(out['weeks_note'], FamilyExportManager.weeksNote);
    expect(FamilyExportManager.weeksNote, contains('clock of the phone'));
  });

  test('the week\'s parties, guest needs and courses are exported as stored '
      '(BUT-2546)', () async {
    final week0 = _week(_hh);
    week0['entries'] = [
      ...week0['entries'] as List,
      {
        'id': 'e2',
        'day': 'monday',
        'slot': 'ovrigt',
        'recipeId': 'r2',
        'recipeTitle': 'Glass',
        'course': 'dessert',
      },
    ];
    await weeksOf(_hh).doc('2026-W50').set({
      ...week0,
      'parties': 'fri;sat;',
      'partyNeeds': 'sat:nötter,laktos;',
    });

    final out = await manager.exportFamily(_malin);

    final week = (out['weeks'] as List).single as Map;
    expect(week['parties'], 'fri;sat;');
    expect(week['partyNeeds'], 'sat:nötter,laktos;');
    expect((week['entries'] as List).last['course'], 'dessert');
  });

  test(
    'a household the requester is not a member of yields no weeks',
    () async {
      final repo = FirebaseHouseholdRepository(
        homeHouseholdFor: (_) => null,
        firestore: fs,
        authRepository: TestServiceLocator.get<AuthRepository>(),
      );
      await fs
          .collection(FirestoreCollections.households)
          .doc('hh-other')
          .set(_household('hh-other', [_johan]).toFirestore());
      await weeksOf('hh-other').doc('2026-W50').set(_week('hh-other'));

      expect(await repo.exportWeeks('hh-other'), isEmpty);
    },
  );

  test('the membership decision leaves an audit row each way', () async {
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

    await repo.exportWeeks('hh-other');
    await repo.exportWeeks(_hh);

    final rows = (await fs.collection('audit_logs').get()).docs
        .map((d) => d.data())
        .toList();
    expect(rows, hasLength(2));
    for (final row in rows) {
      expect(row['userId'], _malin);
      expect(row['operation'], 'read');
      expect(row['resourceType'], 'Household');
    }
    expect(
      {for (final r in rows) r['resourceId']: r['granted']},
      {
        'hh-other': false,
        _hh: true,
      },
    );
  });

  test('no household: the weeks list is present and empty', () async {
    await fs.collection(FirestoreCollections.households).doc(_hh).delete();

    final out = await manager.exportFamily(_malin);

    expect(out['weeks'], isEmpty);
    expect(out['weeks_note'], FamilyExportManager.weeksNote);
  });
}
