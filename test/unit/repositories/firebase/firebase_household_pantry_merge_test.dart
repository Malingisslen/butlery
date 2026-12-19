/// shareStanding and mergeOwnPantryIntoHousehold (BUT-2561 del 4).
///
/// Pure-Dart: FakeFirebaseFirestore plus a mocked callable. The fake answers
/// every read `isFromCache == false`, so the offline "unknown" branch of
/// shareStanding is not reachable here.
library;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

const _malin = 'user-malin';
const _johan = 'user-johan';

class _MockFunctions extends Mock implements FirebaseFunctions {}

class _MockCallable extends Mock implements HttpsCallable {}

class _MockResult extends Mock
    implements HttpsCallableResult<Map<String, dynamic>> {}

class _MockAudit extends Mock implements FirebaseAuditRepository {}

Household _household({
  required List<String> members,
  bool linked = true,
  String id = 'hh-1',
}) => Household(
  id: id,
  name: Household.defaultName,
  members: [
    for (final m in members)
      HouseholdMember(
        userId: m,
        permission: m == _malin
            ? SharedListPermission.admin
            : SharedListPermission.edit,
        addedAt: DateTime.utc(2026, 1, 1),
      ),
  ],
  createdBy: _malin,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
  sourceGroupId: linked ? 'g1' : null,
  sourceGroupOwnerId: linked ? _malin : null,
);

void main() {
  late FakeFirebaseFirestore fs;
  late _MockFunctions functions;
  late _MockCallable callable;
  late _MockAudit audit;
  late FirebaseHouseholdRepository repo;
  late List<Object> answers;
  late int calls;

  setUpAll(() {
    registerFallbackValue(HttpsCallableOptions());
  });

  setUp(() {
    fs = FakeFirebaseFirestore();
    functions = _MockFunctions();
    callable = _MockCallable();
    audit = _MockAudit();
    calls = 0;
    answers = [];
    when(
      () => functions.httpsCallable(
        'mergeOwnPantryIntoHousehold',
        options: any(named: 'options'),
      ),
    ).thenReturn(callable);
    when(
      () => functions.httpsCallable(
        'mergeOwnMealBoxesIntoHousehold',
        options: any(named: 'options'),
      ),
    ).thenReturn(callable);
    when(() => callable.call<Map<String, dynamic>>(any())).thenAnswer((
      _,
    ) async {
      final next = answers[calls++];
      if (next is Exception) throw next;
      final result = _MockResult();
      when(() => result.data).thenReturn(next as Map<String, dynamic>);
      return result;
    });
    when(
      () => audit.logPermissionCheck(
        userId: any(named: 'userId'),
        operation: any(named: 'operation'),
        resourceType: any(named: 'resourceType'),
        resourceId: any(named: 'resourceId'),
        granted: any(named: 'granted'),
        metadata: any(named: 'metadata'),
      ),
    ).thenAnswer((_) async {});

    final auth = FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: _malin),
        userId: _malin,
        isAuthenticated: true,
      );
    repo = FirebaseHouseholdRepository(
      homeHouseholdFor: (_) => null,
      firestore: fs,
      authRepository: auth,
      auditRepository: audit,
      functions: functions,
    );
  });

  Future<void> seed(Household h, {Map<String, Object>? mergedBy}) async {
    await fs.collection('households').doc(h.id).set({
      ...h.toFirestore(),
      'pantryMergedBy': ?mergedBy,
    });
  }

  group('shareStanding', () {
    test('a linked household of two is shared, not yet merged', () async {
      await seed(_household(members: [_malin, _johan]));
      final s = await repo.shareStanding(_malin);
      expect(s?.householdId, 'hh-1');
      expect(s?.shared, isTrue);
      expect(s?.pantryMerged, isFalse);
    });

    test('a linked household of one is not shared', () async {
      await seed(_household(members: [_malin]));
      expect((await repo.shareStanding(_malin))?.shared, isFalse);
    });

    test('an unlinked household of two is not shared', () async {
      await seed(_household(members: [_malin, _johan], linked: false));
      expect((await repo.shareStanding(_malin))?.shared, isFalse);
    });

    test('merged is per member: only the key of the asker counts', () async {
      await seed(
        _household(members: [_malin, _johan]),
        mergedBy: {_johan: true},
      );
      expect((await repo.shareStanding(_malin))?.pantryMerged, isFalse);
      await fs.collection('households').doc('hh-1').update({
        'pantryMergedBy.$_malin': true,
      });
      expect((await repo.shareStanding(_malin))?.pantryMerged, isTrue);
    });

    test('the boxes are merged per member, by their own key', () async {
      await seed(
        _household(members: [_malin, _johan]),
        mergedBy: {_malin: true},
      );
      var s = await repo.shareStanding(_malin);
      expect(s?.pantryMerged, isTrue);
      expect(s?.mealBoxesMerged, isFalse);
      await fs.collection('households').doc('hh-1').update({
        'mealBoxesMergedBy.$_johan': true,
      });
      s = await repo.shareStanding(_malin);
      expect(s?.mealBoxesMerged, isFalse);
      await fs.collection('households').doc('hh-1').update({
        'mealBoxesMergedBy.$_malin': true,
      });
      s = await repo.shareStanding(_malin);
      expect(s?.mealBoxesMerged, isTrue);
    });

    test('in no household the answer is null', () async {
      expect(await repo.shareStanding(_malin), isNull);
    });

    test(
      'asking for another account answers null and logs a refusal',
      () async {
        await seed(_household(members: [_malin, _johan]));
        expect(await repo.shareStanding(_johan), isNull);
        await pumpEventQueue();
        verify(
          () => audit.logPermissionCheck(
            userId: _malin,
            operation: 'shareStanding',
            resourceType: any(named: 'resourceType'),
            resourceId: any(named: 'resourceId'),
            granted: false,
            metadata: any(named: 'metadata'),
          ),
        ).called(1);
      },
    );
  });

  group('mergeOwnPantryIntoHousehold', () {
    test('loops while rows remain, adding up moved and merged', () async {
      answers = [
        {'moved': 400, 'merged': 5, 'skipped': 1, 'remaining': 50},
        {'moved': 30, 'merged': 2, 'skipped': 1, 'remaining': 0},
      ];
      final r = await repo.mergeOwnPantryIntoHousehold();
      expect(calls, 2);
      expect(r.moved, 430);
      expect(r.merged, 7);
      expect(r.skipped, 1);
      expect(r.complete, isTrue);
    });

    test('stops after ten calls and reports it incomplete', () async {
      answers = List.generate(
        12,
        (_) => {'moved': 1, 'merged': 0, 'skipped': 0, 'remaining': 5},
      );
      final r = await repo.mergeOwnPantryIntoHousehold();
      expect(calls, 10);
      expect(r.moved, 10);
      expect(r.complete, isFalse);
    });

    test('a full household pantry carries what earlier calls moved', () async {
      answers = [
        {'moved': 400, 'merged': 3, 'skipped': 0, 'remaining': 10},
        FirebaseFunctionsException(
          message: 'household-pantry-too-large',
          code: 'failed-precondition',
        ),
      ];
      await expectLater(
        repo.mergeOwnPantryIntoHousehold(),
        throwsA(
          isA<HouseholdPantryTooLargeException>().having(
            (e) => e.movedBefore,
            'movedBefore',
            403,
          ),
        ),
      );
    });

    test(
      'a failed-precondition with another message is not "too large"',
      () async {
        answers = [
          FirebaseFunctionsException(
            message: 'something-else',
            code: 'failed-precondition',
          ),
        ];
        await expectLater(
          repo.mergeOwnPantryIntoHousehold(),
          throwsA(isA<FirebaseFunctionsException>()),
        );
      },
    );

    test(
      'a server that is switched off moves nothing and logs no grant',
      () async {
        answers = [
          {'status': 'disabled'},
        ];
        final r = await repo.mergeOwnPantryIntoHousehold();
        expect(r.disabled, isTrue);
        await pumpEventQueue();
        verifyNever(
          () => audit.logPermissionCheck(
            userId: any(named: 'userId'),
            operation: any(named: 'operation'),
            resourceType: any(named: 'resourceType'),
            resourceId: any(named: 'resourceId'),
            granted: true,
            metadata: any(named: 'metadata'),
          ),
        );
      },
    );

    test(
      'a finished merge leaves a granted audit row with the counts',
      () async {
        answers = [
          {'moved': 2, 'merged': 1, 'skipped': 0, 'remaining': 0},
        ];
        await repo.mergeOwnPantryIntoHousehold();
        await pumpEventQueue();
        final md =
            verify(
                  () => audit.logPermissionCheck(
                    userId: _malin,
                    operation: 'mergeOwnPantryIntoHousehold',
                    resourceType: any(named: 'resourceType'),
                    resourceId: any(named: 'resourceId'),
                    granted: true,
                    metadata: captureAny(named: 'metadata'),
                  ),
                ).captured.single
                as Map<String, dynamic>;
        expect(md['details'], contains('moved 2'));
        expect(md['details'], contains('merged 1'));
      },
    );

    test(
      'a permission-denied from the server is logged and rethrown',
      () async {
        answers = [
          FirebaseFunctionsException(message: 'no', code: 'permission-denied'),
        ];
        await expectLater(
          repo.mergeOwnPantryIntoHousehold(),
          throwsA(isA<FirebaseFunctionsException>()),
        );
        await pumpEventQueue();
        verify(
          () => audit.logPermissionCheck(
            userId: _malin,
            operation: 'mergeOwnPantryIntoHousehold',
            resourceType: any(named: 'resourceType'),
            resourceId: any(named: 'resourceId'),
            granted: false,
            metadata: any(named: 'metadata'),
          ),
        ).called(1);
      },
    );
  });

  group('mergeOwnMealBoxesIntoHousehold', () {
    test('one call reports what the server moved and what remains', () async {
      answers = [
        {
          'status': 'merged',
          'moved': 200,
          'merged': 3,
          'skipped': 1,
          'remaining': 40,
        },
      ];
      final r = await repo.mergeOwnMealBoxesIntoHousehold();
      expect(calls, 1);
      expect(r.moved, 200);
      expect(r.merged, 3);
      expect(r.skipped, 1);
      expect(r.remaining, 40);
      expect(r.complete, isFalse);
    });

    test('a full household is its own type and is not retried', () async {
      answers = [
        FirebaseFunctionsException(
          message: 'household-meal-boxes-too-large',
          code: 'failed-precondition',
        ),
        {'status': 'merged', 'moved': 1, 'merged': 0, 'remaining': 0},
      ];
      await expectLater(
        repo.mergeOwnMealBoxesIntoHousehold(),
        throwsA(isA<HouseholdMealBoxesTooLargeException>()),
      );
      expect(calls, 1);
    });

    test('another failed-precondition is not "too large"', () async {
      answers = [
        FirebaseFunctionsException(
          message: 'something-else',
          code: 'failed-precondition',
        ),
      ];
      await expectLater(
        repo.mergeOwnMealBoxesIntoHousehold(),
        throwsA(isA<FirebaseFunctionsException>()),
      );
    });

    test('a switched-off server is disabled and logs no grant', () async {
      answers = [
        {'status': 'disabled'},
      ];
      final r = await repo.mergeOwnMealBoxesIntoHousehold();
      expect(r.disabled, isTrue);
      await pumpEventQueue();
      verifyNever(
        () => audit.logPermissionCheck(
          userId: any(named: 'userId'),
          operation: any(named: 'operation'),
          resourceType: any(named: 'resourceType'),
          resourceId: any(named: 'resourceId'),
          granted: true,
          metadata: any(named: 'metadata'),
        ),
      );
    });

    test('a finished call logs counts only, with no box names', () async {
      answers = [
        {
          'status': 'merged',
          'moved': 2,
          'merged': 1,
          'skipped': 0,
          'remaining': 0,
        },
      ];
      await repo.mergeOwnMealBoxesIntoHousehold();
      await pumpEventQueue();
      final md =
          verify(
                () => audit.logPermissionCheck(
                  userId: _malin,
                  operation: 'mergeOwnMealBoxesIntoHousehold',
                  resourceType: any(named: 'resourceType'),
                  resourceId: any(named: 'resourceId'),
                  granted: true,
                  metadata: captureAny(named: 'metadata'),
                ),
              ).captured.single
              as Map<String, dynamic>;
      expect(md['details'], 'moved 2, merged 1, skipped 0, remaining 0');
    });

    test('a permission-denied is logged and rethrown', () async {
      answers = [
        FirebaseFunctionsException(message: 'no', code: 'permission-denied'),
      ];
      await expectLater(
        repo.mergeOwnMealBoxesIntoHousehold(),
        throwsA(isA<FirebaseFunctionsException>()),
      );
      await pumpEventQueue();
      verify(
        () => audit.logPermissionCheck(
          userId: _malin,
          operation: 'mergeOwnMealBoxesIntoHousehold',
          resourceType: any(named: 'resourceType'),
          resourceId: any(named: 'resourceId'),
          granted: false,
          metadata: any(named: 'metadata'),
        ),
      ).called(1);
    });
  });
}
