/// BUT-2490: the Art. 15 `chat_groups` projection carries the group's fixed
/// days as `fixed_days`, the allergen demand (`need`) included, to every
/// member. The projection names every field it exports, so a field stored on
/// the group is not exported unless listed here.
library;

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/firebase_data_export_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

void main() {
  group('FirebaseDataExportRepository.exportChatGroups (BUT-2490)', () {
    late FirebaseDataExportRepository repository;
    late FakeFirebaseFirestore firestore;

    const userId = 'user-abc';

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
    });

    setUp(() {
      firestore = FakeFirebaseFirestore();
      final auth = FakeAuthRepository();
      auth.setAuthState(
        user: FakeUser(uid: userId),
        userId: userId,
        isAuthenticated: true,
      );
      repository = FirebaseDataExportRepository(
        firestore: firestore,
        authRepository: auth,
      );
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    Future<void> seedGroup(String id, Map<String, dynamic> extra) => firestore
        .collection(FirestoreCollections.chatGroups)
        .doc(id)
        .set(<String, dynamic>{
          'name': 'Familjen',
          'memberIds': <String>[userId, 'other'],
          'adminIds': <String>['other'],
          'memberAddedBy': <String, dynamic>{userId: 'other', 'other': 'other'},
          'conversationId': 'c-$id',
          'createdBy': 'other',
          'createdAt': Timestamp.fromDate(DateTime.utc(2026, 11, 1)),
          ...extra,
        });

    test('exports the stored cells with need, junk cells dropped', () async {
      await seedGroup('g1', {
        'fixedDays': <String, Object?>{
          '5-middag': {
            'text': 'Tacos, anpassad kost',
            'paused': false,
            'need': ['gluten'],
          },
          '1-lunch': {'text': 'Soppa', 'paused': true},
          '9-middag': {'text': 'Fisk', 'paused': false},
          '2-middag': 'junk',
        },
      });

      // A plain member, not an admin, so the demand reaches every member.
      final rows = await repository.exportChatGroups(userId);

      expect(rows, hasLength(1));
      expect(rows.single['fixed_days'], {
        '1-lunch': {'text': 'Soppa', 'paused': true},
        '5-middag': {
          'text': 'Tacos, anpassad kost',
          'paused': false,
          'need': ['gluten'],
        },
      });
      expect(rows.single['recurring_day_rules'], isEmpty);
      // The rest of the projection is unchanged.
      expect(rows.single['group_id'], 'g1');
      expect(rows.single['admin_ids'], ['other']);
      expect(rows.single['you_were_added_by'], 'other');
    });

    test('the older list is exported beside fixed days while stored', () async {
      await seedGroup('g1', {
        'recurringDayRules': <Object?>[
          {
            'id': '5-middag',
            'weekday': 5,
            'meal': 'middag',
            'kind': 'tag',
            'value': 'taco',
            'quick': false,
            'paused': false,
          },
        ],
      });

      final rows = await repository.exportChatGroups(userId);

      expect(rows.single['fixed_days'], isEmpty);
      expect(rows.single['recurring_day_rules'], {
        '5-middag': {'text': 'Tacos', 'paused': false},
      });
    });

    test('a group with no fixed days exports an empty map', () async {
      await seedGroup('g1', const {});

      final rows = await repository.exportChatGroups(userId);

      expect(rows.single['fixed_days'], isEmpty);
    });
  });
}
