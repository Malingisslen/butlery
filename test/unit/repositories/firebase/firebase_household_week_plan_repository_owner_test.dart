/// BUT-2561 del 1b/1c gaps in the household week repository: the owner answer
/// with its `started` flag, the three outcomes of a refused save, and the
/// offline-empty household query. Split from the main suite to stay under the
/// file size limit.
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

const _alice = 'user-alice';
const _bob = 'user-bob';
const _hid = 'hh1';
final _feb = DateTime(2026, 2, 3);

FakeAuthRepository _auth() => FakeAuthRepository()
  ..setAuthState(
    user: FakeUser(uid: _alice),
    userId: _alice,
    isAuthenticated: true,
  );

Household _household({DateTime? startedAt}) {
  final at = DateTime.utc(2026, 1, 1);
  return Household(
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
    householdWeekStartedAt: startedAt,
  );
}

Future<FakeFirebaseFirestore> _seeded({DateTime? startedAt}) async {
  final firestore = FakeFirebaseFirestore();
  final data = _household().toFirestore();
  // `toFirestore` never writes the stamp: only the server does.
  if (startedAt != null) {
    data['householdWeekStartedAt'] = Timestamp.fromDate(startedAt);
  }
  await firestore
      .collection(FirestoreCollections.households)
      .doc(_hid)
      .set(data);
  return firestore;
}

class _MockFirestore extends Mock implements FirebaseFirestore {}

// ignore: subtype_of_sealed_class
class _MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockQuery extends Mock implements Query<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockQuerySnap extends Mock
    implements QuerySnapshot<Map<String, dynamic>> {}

class _MockMetadata extends Mock implements SnapshotMetadata {}

// ignore: subtype_of_sealed_class
class _MockDoc extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockSnap extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

void main() {
  setUpAll(() {
    registerFallbackValue(const GetOptions());
    registerFallbackValue(<String, dynamic>{});
  });

  group('householdWeekOwner', () {
    test(
      'a household the server has not started reads started false',
      () async {
        final firestore = await _seeded();
        final repo = FirebaseHouseholdWeekPlanRepository(
          homeHouseholdFor: (_) => null,
          firestore: firestore,
          authRepository: _auth(),
        );

        final owner = await repo.householdWeekOwner(_alice);

        expect(owner, (householdId: _hid, started: false));
      },
    );

    test('the server\'s stamp reads started true', () async {
      final firestore = await _seeded(startedAt: DateTime.utc(2026, 12, 1));
      final repo = FirebaseHouseholdWeekPlanRepository(
        homeHouseholdFor: (_) => null,
        firestore: firestore,
        authRepository: _auth(),
      );

      final owner = await repo.householdWeekOwner(_alice);

      expect(owner, (householdId: _hid, started: true));
    });
  });

  // `fake_cloud_firestore` answers every read with `isFromCache == false`, so
  // the branch is staged with a mocked query and metadata.
  group('householdWeekOwnerFor offline', () {
    FirebaseHouseholdWeekPlanRepository repoWithQueryAnswer({
      required bool fromCache,
    }) {
      final firestore = _MockFirestore();
      final households = _MockCollection();
      final filtered = _MockQuery();
      final limited = _MockQuery();
      final snap = _MockQuerySnap();
      final metadata = _MockMetadata();
      when(
        () => firestore.collection(FirestoreCollections.households),
      ).thenReturn(households);
      when(
        () => households.where('memberUserIds', arrayContains: _alice),
      ).thenReturn(filtered);
      when(() => filtered.limit(50)).thenReturn(limited);
      when(limited.get).thenAnswer((_) async => snap);
      when(() => snap.docs).thenReturn(const []);
      when(() => snap.metadata).thenReturn(metadata);
      when(() => metadata.isFromCache).thenReturn(fromCache);
      return FirebaseHouseholdWeekPlanRepository(
        homeHouseholdFor: (_) => null,
        firestore: firestore,
        authRepository: _auth(),
      );
    }

    test('an empty answer from the device cache alone is unknown, not '
        '"no household"', () async {
      await expectLater(
        repoWithQueryAnswer(fromCache: true).householdWeekOwnerFor(_alice),
        throwsA(isA<HouseholdWeekScopeUnknownException>()),
      );
    });

    test('control: the same empty answer from the server is null', () async {
      expect(
        await repoWithQueryAnswer(
          fromCache: false,
        ).householdWeekOwnerFor(_alice),
        isNull,
      );
    });
  });

  // BUT-2840: the server has said the week is empty, then the connection goes.
  group('an unplanned week offline', () {
    FirebaseHouseholdWeekPlanRepository offlineRepo({
      required DocumentSnapshot<Map<String, dynamic>>? cached,
      String code = 'unavailable',
    }) {
      final firestore = _MockFirestore();
      final households = _MockCollection();
      final household = _MockDoc();
      final householdSnap = _MockSnap();
      final weeks = _MockCollection();
      final week = _MockDoc();
      when(
        () => firestore.collection(FirestoreCollections.households),
      ).thenReturn(households);
      when(() => households.doc(_hid)).thenReturn(household);
      when(() => household.get(any())).thenAnswer((_) async => householdSnap);
      when(() => householdSnap.exists).thenReturn(true);
      when(() => householdSnap.data()).thenReturn({
        'memberUserIds': [_alice, _bob],
      });
      when(
        () => household.collection(FirestoreCollections.householdWeeks),
      ).thenReturn(weeks);
      when(() => weeks.doc('2026-W06')).thenReturn(week);
      when(() => week.get(any())).thenAnswer((call) async {
        final options = call.positionalArguments.single as GetOptions;
        if (options.source == Source.cache && cached != null) return cached;
        throw FirebaseException(plugin: 'cloud_firestore', code: code);
      });
      return FirebaseHouseholdWeekPlanRepository(
        homeHouseholdFor: (_) => null,
        firestore: firestore,
        authRepository: _auth(),
      );
    }

    DocumentSnapshot<Map<String, dynamic>> knownMissing() {
      final snap = _MockSnap();
      final metadata = _MockMetadata();
      when(() => snap.exists).thenReturn(false);
      when(() => snap.metadata).thenReturn(metadata);
      when(() => metadata.isFromCache).thenReturn(true);
      return snap;
    }

    final monday = DateTime(2026, 2, 2);

    test('reads as empty when the device knows the server had none', () async {
      expect(
        await offlineRepo(
          cached: knownMissing(),
        ).fetchForWeek(userId: _hid, weekStart: monday),
        isNull,
      );
    });

    test('a week never fetched still fails, and is not shown as empty', () {
      expect(
        offlineRepo(
          cached: null,
        ).fetchForWeek(userId: _hid, weekStart: monday),
        throwsA(isA<FirebaseException>()),
      );
    });

    test('a failure that is not a lost connection still fails', () {
      expect(
        offlineRepo(
          cached: knownMissing(),
          code: 'internal',
        ).fetchForWeek(userId: _hid, weekStart: monday),
        throwsA(isA<FirebaseException>()),
      );
    });

    test('the fresh read that guest needs are judged by still fails', () {
      expect(
        offlineRepo(
          cached: knownMissing(),
        ).fetchFreshWeek(userId: _hid, weekStart: monday),
        throwsA(isA<FirebaseException>()),
      );
    });
  });

  group('a save the server refuses', () {
    late DateTime fixedNow;
    late WeeklyMenuPlan base;

    // The repository's household read (member check) and week doc, with the
    // week's `set` refused and `get(server)` answering [stored] (null = no
    // document).
    Future<FirebaseHouseholdWeekPlanRepository> refusingRepo({
      WeeklyMenuPlan? stored,
      Object? storedReadError,
    }) async {
      final fake = FakeFirebaseFirestore();
      final fakeWeekRef = fake
          .collection(FirestoreCollections.households)
          .doc(_hid)
          .collection(FirestoreCollections.householdWeeks)
          .doc('2026-W06');
      if (stored != null) await fakeWeekRef.set(stored.toFirestore());
      final storedSnap = await fakeWeekRef.get();

      final firestore = _MockFirestore();
      final households = _MockCollection();
      final household = _MockDoc();
      final householdSnap = _MockSnap();
      final weeks = _MockCollection();
      final week = _MockDoc();
      when(
        () => firestore.collection(FirestoreCollections.households),
      ).thenReturn(households);
      when(() => households.doc(_hid)).thenReturn(household);
      when(() => household.get(any())).thenAnswer((_) async => householdSnap);
      when(() => householdSnap.exists).thenReturn(true);
      when(() => householdSnap.data()).thenReturn({
        'memberUserIds': [_alice, _bob],
      });
      when(
        () => household.collection(FirestoreCollections.householdWeeks),
      ).thenReturn(weeks);
      when(() => weeks.doc(any())).thenReturn(week);
      when(() => week.set(any())).thenThrow(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );
      if (storedReadError != null) {
        when(() => week.get(any())).thenThrow(storedReadError);
      } else {
        when(() => week.get(any())).thenAnswer((_) async => storedSnap);
      }
      return FirebaseHouseholdWeekPlanRepository(
        homeHouseholdFor: (_) => null,
        firestore: firestore,
        authRepository: _auth(),
      );
    }

    setUp(() {
      fixedNow = DateTime(2026, 2, 3, 9);
      base = withClock(
        Clock.fixed(fixedNow),
        () => WeeklyMenuPlan.emptyHousehold(
          householdId: _hid,
          date: _feb,
        ).nextRevision(),
      );
    });

    test('a newer revision on the server is a conflict carrying that '
        'revision', () async {
      final mine = base.nextRevision();
      final theirs = base.nextRevision();
      expect(theirs.revId, isNot(mine.revId), reason: 'premise');
      final repo = await refusingRepo(stored: theirs);

      await expectLater(
        repo.save(mine),
        throwsA(
          isA<WeekPlanConflictException>().having(
            (e) => e.remote.revId,
            'remote revId',
            theirs.revId,
          ),
        ),
      );
    });

    test('a refusal on a week built on the server\'s own revision is a '
        'plain permission denial', () async {
      final mine = base.nextRevision();
      final repo = await refusingRepo(stored: base);

      await expectLater(
        repo.save(mine),
        throwsA(isA<PermissionDeniedException>()),
      );
    });

    test('a refusal with no stored week to compare is a permission '
        'denial', () async {
      final repo = await refusingRepo();

      await expectLater(
        repo.save(base.nextRevision()),
        throwsA(isA<PermissionDeniedException>()),
      );
    });

    test('a refusal whose week is already stored under this revision '
        'completes quietly', () async {
      final mine = base.nextRevision();
      final repo = await refusingRepo(stored: mine);

      await repo.save(mine);
    });

    test('the week a conflict read is kept as the base a merge saves on '
        '(BUT-2561 del 2b)', () async {
      final mine = base.nextRevision();
      final theirs = base.nextRevision();
      final repo = await refusingRepo(stored: theirs);

      await expectLater(
        repo.save(mine),
        throwsA(isA<WeekPlanConflictException>()),
      );
      expect(
        repo.baseCopies.lookup(_alice, theirs.id, theirs.revId!),
        isNotNull,
      );
      expect(repo.baseCopies.lookup(_alice, mine.id, mine.revId!), isNull);
    });

    test('a repeat of a save already stored keeps that revision', () async {
      final mine = base.nextRevision();
      final repo = await refusingRepo(stored: mine);

      await repo.save(mine);
      expect(repo.baseCopies.lookup(_alice, mine.id, mine.revId!), isNotNull);
    });

    test('a plain denial keeps nothing', () async {
      final mine = base.nextRevision();
      final repo = await refusingRepo(stored: base);

      await expectLater(
        repo.save(mine),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect(repo.baseCopies.lookup(_alice, base.id, base.revId!), isNull);
      expect(repo.baseCopies.lookup(_alice, mine.id, mine.revId!), isNull);
    });

    test('an unreadable stored week degrades to a permission denial, '
        'never a conflict', () async {
      final repo = await refusingRepo(storedReadError: StateError('offline'));

      await expectLater(
        repo.save(base.nextRevision()),
        throwsA(isA<PermissionDeniedException>()),
      );
    });
  });
}
