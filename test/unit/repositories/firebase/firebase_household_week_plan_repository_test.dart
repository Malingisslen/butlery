import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

const _alice = 'user-alice';
const _bob = 'user-bob';
const _carol = 'user-carol';
const _hid = 'hh1';
final _feb = DateTime(2026, 2, 3); // ISO week 2026-W06

/// The fake applies a batch write by write; the server applies all or none.
class _AtomicRefusingFirestore extends FakeFirebaseFirestore {
  @override
  WriteBatch batch() => _RefusedBatch();
}

class _RefusedBatch extends Fake implements WriteBatch {
  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {}

  @override
  void update<T>(DocumentReference<T> document, T data) {}

  @override
  Future<void> commit() async =>
      throw FirebaseException(plugin: 'cloud_firestore', code: 'not-found');
}

FirebaseHouseholdWeekPlanRepository _repo(
  FakeFirebaseFirestore firestore, {
  String authedUserId = _alice,
}) {
  final auth = FakeAuthRepository();
  auth.setAuthState(
    user: FakeUser(uid: authedUserId),
    userId: authedUserId,
    isAuthenticated: true,
  );
  return FirebaseHouseholdWeekPlanRepository(
    homeHouseholdFor: (_) => null,
    firestore: firestore,
    authRepository: auth,
  );
}

Household _household({
  String id = _hid,
  List<String> members = const [_alice, _bob],
  String createdBy = _alice,
  bool linked = true,
}) {
  final at = DateTime.utc(2026, 1, 1);
  return Household(
    id: id,
    name: 'Hemma',
    members: [
      for (final m in members)
        HouseholdMember(
          userId: m,
          permission: SharedListPermission.edit,
          addedAt: at,
        ),
    ],
    createdBy: createdBy,
    createdAt: at,
    updatedAt: at,
    sourceGroupId: linked ? 'group1' : null,
    sourceGroupOwnerId: linked ? createdBy : null,
  );
}

Future<void> _seedHousehold(
  FakeFirebaseFirestore firestore, [
  Household? household,
]) async {
  final h = household ?? _household();
  await firestore
      .collection(FirestoreCollections.households)
      .doc(h.id)
      .set(h.toFirestore());
}

CollectionReference<Map<String, dynamic>> _weeks(
  FakeFirebaseFirestore firestore,
) => firestore
    .collection(FirestoreCollections.households)
    .doc(_hid)
    .collection(FirestoreCollections.householdWeeks);

WeeklyMenuPlanEntry _entry(
  String recipeId, {
  String? proposedBy,
  String? recipeOwnerId,
  List<String> votedInBy = const [],
}) => WeeklyMenuPlanEntry.create(
  day: DayOfWeek.mon,
  slot: MealSlot.middag,
  recipeId: recipeId,
  recipeTitle: 'Rätt $recipeId',
  proposedBy: proposedBy,
  recipeOwnerId: recipeOwnerId,
  votedInBy: votedInBy,
);

Future<WeeklyMenuPlan> _seedWeek(
  FakeFirebaseFirestore firestore,
  DateTime date, {
  List<WeeklyMenuPlanEntry> entries = const [],
  List<String> contributors = const [_bob],
}) async {
  final plan = WeeklyMenuPlan.emptyHousehold(
    householdId: _hid,
    date: date,
  ).copyWith(entries: entries, contributorUserIds: contributors).nextRevision();
  final key = HouseholdWeekId.weekKeyOf(_hid, plan.id)!;
  await _weeks(firestore).doc(key).set(plan.toFirestore());
  return plan;
}

void main() {
  setUpAll(() => registerFallbackValue(const GetOptions()));

  group('HouseholdWeekId', () {
    test('of and weekKeyOf round-trip, zero-padded', () {
      final id = HouseholdWeekId.of(_hid, _feb);
      expect(id, 'hh1_2026-W06');
      expect(HouseholdWeekId.weekKeyOf(_hid, id), '2026-W06');
    });

    test('weekKeyOf rejects another household and malformed keys', () {
      expect(HouseholdWeekId.weekKeyOf(_hid, 'hh2_2026-W06'), isNull);
      expect(HouseholdWeekId.weekKeyOf(_hid, 'hh1_2026-W5'), isNull);
      expect(HouseholdWeekId.weekKeyOf(_hid, 'hh1_1999-W10'), isNull);
      expect(HouseholdWeekId.weekKeyOf(_hid, 'hh1_2026-W54'), isNull);
    });
  });

  group('save', () {
    test(
      'a member writes the week with household stamps and contributors',
      () async {
        final firestore = FakeFirebaseFirestore();
        await _seedHousehold(firestore);
        final repo = _repo(firestore);
        final plan =
            WeeklyMenuPlan.emptyHousehold(
                  householdId: _hid,
                  date: _feb,
                )
                .copyWith(
                  entries: [
                    _entry('r1', proposedBy: _carol, votedInBy: [_bob]),
                  ],
                  contributorUserIds: ['user-old'],
                )
                .nextRevision();

        await repo.save(plan);

        final doc = await _weeks(firestore).doc('2026-W06').get();
        expect(doc.exists, isTrue);
        final data = doc.data()!;
        expect(data['userId'], _hid);
        expect(data['householdId'], _hid);
        expect(data['revId'], plan.revId);
        expect(
          List<String>.from(data['contributorUserIds'] as List),
          unorderedEquals(['user-old', _alice, _carol, _bob]),
        );
      },
    );

    test('a choice on a dish is stored on the week with no person', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedHousehold(firestore);
      final repo = _repo(firestore);
      final dish = _entry('r1').copyWith(
        variants: const [
          EntryVariant(
            ingredientIndex: 2,
            lineHash: '0123456789abcdef',
            chosen: 'havremjölk',
            reasonKey: 'mjölk',
            auto: true,
            personId: 'p-elsa',
          ),
        ],
      );
      final plan = WeeklyMenuPlan.emptyHousehold(
        householdId: _hid,
        date: _feb,
      ).copyWith(entries: [dish]).nextRevision();

      await repo.save(plan);

      final data = (await _weeks(firestore).doc('2026-W06').get()).data()!;
      final rows = data['variants'] as List;
      expect(rows, hasLength(1));
      final row = rows.single as Map;
      expect(row['entryId'], dish.id);
      expect(row['chosen'], 'havremjölk');
      expect(row['reasonKey'], 'mjölk');
      expect(row['personId'], isNull);

      final read = await repo.fetchForWeek(userId: _hid, weekStart: _feb);
      expect(read!.entries.single.variants.single.chosen, 'havremjölk');
      expect(read.entries.single.variants.single.personId, isNull);
    });

    test('fetchForWeek reads the saved week back', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedHousehold(firestore);
      final repo = _repo(firestore);
      final plan = WeeklyMenuPlan.emptyHousehold(
        householdId: _hid,
        date: _feb,
      ).copyWith(entries: [_entry('r1')]).nextRevision();
      await repo.save(plan);

      final read = await repo.fetchForWeek(userId: _hid, weekStart: _feb);

      expect(read!.id, 'hh1_2026-W06');
      expect(read.householdId, _hid);
      expect(read.userId, _hid);
      expect(read.revId, plan.revId);
      expect(read.entries.single.recipeId, 'r1');
    });

    test('fetchForWeek of an unsaved week is null', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedHousehold(firestore);
      expect(
        await _repo(firestore).fetchForWeek(userId: _hid, weekStart: _feb),
        isNull,
      );
    });

    test(
      'fetchFreshWeek reads the same week and refuses the same people',
      () async {
        final firestore = FakeFirebaseFirestore();
        await _seedHousehold(firestore);
        await _seedWeek(firestore, _feb, entries: [_entry('r1')]);

        final read = await _repo(
          firestore,
        ).fetchFreshWeek(userId: _hid, weekStart: _feb);
        expect(read.week!.entries.single.recipeId, 'r1');
        expect(read.fromServer, isTrue);
        await expectLater(
          _repo(
            firestore,
            authedUserId: _carol,
          ).fetchFreshWeek(userId: _hid, weekStart: _feb),
          throwsA(isA<PermissionDeniedException>()),
        );
      },
    );

    test('a non-member is refused and nothing is written', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedHousehold(firestore);
      final repo = _repo(firestore, authedUserId: _carol);
      final plan = WeeklyMenuPlan.emptyHousehold(
        householdId: _hid,
        date: _feb,
      ).nextRevision();

      await expectLater(
        repo.save(plan),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect((await _weeks(firestore).get()).docs, isEmpty);
      await expectLater(
        repo.fetchForWeek(userId: _hid, weekStart: _feb),
        throwsA(isA<PermissionDeniedException>()),
      );
    });

    test('a plan whose userId is not its household is refused', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedHousehold(firestore);
      final good = WeeklyMenuPlan.emptyHousehold(
        householdId: _hid,
        date: _feb,
      );
      final bad = WeeklyMenuPlan(
        id: good.id,
        userId: _alice,
        weekStartDate: good.weekStartDate,
        entries: const [],
        createdAt: good.createdAt,
        updatedAt: good.updatedAt,
        householdId: _hid,
      );

      await expectLater(
        _repo(firestore).save(bad),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect((await _weeks(firestore).get()).docs, isEmpty);
    });

    test('a personal plan (no householdId) is refused', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedHousehold(firestore);
      await expectLater(
        _repo(firestore).save(WeeklyMenuPlan.empty(userId: _hid, date: _feb)),
        throwsA(isA<PermissionDeniedException>()),
      );
    });
  });

  group('contributorsAfterSave', () {
    test('adds the actor and everyone who left a trace on the dishes', () {
      final plan =
          WeeklyMenuPlan.emptyHousehold(
            householdId: _hid,
            date: _feb,
          ).copyWith(
            entries: [
              _entry('r1', proposedBy: _bob, votedInBy: [_carol, '']),
            ],
            contributorUserIds: ['old'],
          );
      expect(
        FirebaseHouseholdWeekPlanRepository.contributorsAfterSave(
          plan,
          _alice,
        ),
        unorderedEquals(['old', _alice, _bob, _carol]),
      );
    });

    test('adds a dish\'s recipe owner so erasure finds the week', () {
      final plan =
          WeeklyMenuPlan.emptyHousehold(
            householdId: _hid,
            date: _feb,
          ).copyWith(
            entries: [
              _entry('r1', recipeOwnerId: _carol),
              _entry('r2', recipeOwnerId: ''),
            ],
          );
      expect(
        FirebaseHouseholdWeekPlanRepository.contributorsAfterSave(
          plan,
          _alice,
        ),
        unorderedEquals([_alice, _carol]),
      );
    });

    test('above 200 falls back to stored plus actor', () {
      final voters = [for (var i = 0; i < 250; i++) 'voter-$i'];
      final plan =
          WeeklyMenuPlan.emptyHousehold(
            householdId: _hid,
            date: _feb,
          ).copyWith(
            entries: [_entry('r1', votedInBy: voters)],
            contributorUserIds: ['old'],
          );
      final result = FirebaseHouseholdWeekPlanRepository.contributorsAfterSave(
        plan,
        _alice,
      );
      expect(result, unorderedEquals(['old', _alice]));
    });
  });

  group('saveWithMealBoxTakes', () {
    MealBoxTake take(String boxId) => MealBoxTake(
      boxId: boxId,
      key: '2026-02-03',
      portions: 2,
      recipeId: 'r1',
      recipeTitle: 'Gryta',
      location: MealBoxLocation.fridge,
      storedOn: DateTime.utc(2026, 2, 1),
    );

    test(
      'writes a take for the actor\'s own box, skips another member\'s',
      () async {
        final firestore = FakeFirebaseFirestore();
        await _seedHousehold(firestore);
        await firestore
            .collection('users')
            .doc(_alice)
            .collection('meal_boxes')
            .doc('box-own')
            .set({'recipeTitle': 'Gryta', 'location': 'fridge'});
        final plan = WeeklyMenuPlan.emptyHousehold(
          householdId: _hid,
          date: _feb,
        ).nextRevision();

        await _repo(firestore).saveWithMealBoxTakes(plan, [
          take('box-own'),
          take('box-bobs'),
        ]);

        final own = await firestore
            .collection('users')
            .doc(_alice)
            .collection('meal_boxes')
            .doc('box-own')
            .get();
        expect((own.data()!['takes'] as Map)['2026-02-03'], 2);
        final other = await firestore
            .collection('users')
            .doc(_alice)
            .collection('meal_boxes')
            .doc('box-bobs')
            .get();
        expect(other.exists, isFalse);
        expect((await _weeks(firestore).doc('2026-W06').get()).exists, isTrue);
      },
    );
  });

  group('saveWithNextWeekMarks', () {
    test(
      'a mark on a recipe that is gone does not hold the week back',
      () async {
        final firestore = _AtomicRefusingFirestore();
        await _seedHousehold(firestore);
        final plan = WeeklyMenuPlan.emptyHousehold(
          householdId: _hid,
          date: _feb,
        ).copyWith(entries: [_entry('r1')]).nextRevision();

        await _repo(
          firestore,
        ).saveWithNextWeekMarks(plan, const [], {'gone': _feb});

        final data = (await _weeks(firestore).doc('2026-W06').get()).data()!;
        expect(data['revId'], plan.revId);
      },
    );

    test('the mark is written with the week', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedHousehold(firestore);
      final recipe = firestore
          .collection(FirestoreCollections.users)
          .doc(_alice)
          .collection(FirestoreCollections.recipes)
          .doc('r2');
      await recipe.set({'core': <String, Object>{}});
      final plan = WeeklyMenuPlan.emptyHousehold(
        householdId: _hid,
        date: _feb,
      ).copyWith(entries: [_entry('r1')]).nextRevision();

      await _repo(
        firestore,
      ).saveWithNextWeekMarks(plan, const [], {'r2': _feb});

      final core = (await recipe.get()).data()!['core'] as Map;
      expect((core['nextWeekAt'] as Timestamp).toDate(), _feb);
    });
  });

  group('householdWeekOwnerFor', () {
    test('linked household with two members is the owner', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedHousehold(firestore);
      expect(await _repo(firestore).householdWeekOwnerFor(_alice), _hid);
    });

    test('a sole member has no household week', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedHousehold(firestore, _household(members: [_alice]));
      expect(await _repo(firestore).householdWeekOwnerFor(_alice), isNull);
    });

    test('an unlinked household has no household week', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedHousehold(firestore, _household(linked: false));
      expect(await _repo(firestore).householdWeekOwnerFor(_alice), isNull);
    });

    test('no household at all is null', () async {
      expect(
        await _repo(FakeFirebaseFirestore()).householdWeekOwnerFor(_alice),
        isNull,
      );
    });

    // Thrown rather than answered null: the scope keeps a null answer for
    // the session, and would then plan this account in its own week.
    test('another uid than the signed-in one throws', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedHousehold(firestore);
      await expectLater(
        _repo(firestore).householdWeekOwnerFor(_bob),
        throwsA(isA<PermissionDeniedException>()),
      );
    });
  });

  group('removeRecipeFromAllPlans', () {
    test('scrubs this and coming weeks, leaves past weeks', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedHousehold(firestore);
      final past = await _seedWeek(
        firestore,
        DateTime(2026, 1, 27), // W05
        entries: [_entry('gone'), _entry('keep')],
      );
      final current = await _seedWeek(
        firestore,
        DateTime(2026, 2, 10), // W07
        entries: [_entry('gone'), _entry('keep')],
      );
      await _seedWeek(
        firestore,
        DateTime(2026, 2, 24), // W09
        entries: [_entry('gone')],
      );
      await _seedWeek(
        firestore,
        DateTime(2026, 3, 3), // W10, without the recipe
        entries: [_entry('keep')],
      );
      final repo = _repo(firestore);

      final changed = await withClock(
        Clock.fixed(DateTime(2026, 2, 11)),
        () => repo.removeRecipeFromAllPlans(userId: _hid, recipeId: 'gone'),
      );

      expect(changed, 2);
      final pastRead = WeeklyMenuPlan.fromMap(
        past.id,
        (await _weeks(firestore).doc('2026-W05').get()).data()!,
      );
      expect(pastRead.entries.map((e) => e.recipeId), ['gone', 'keep']);
      expect(pastRead.revId, past.revId);

      final currentRead = WeeklyMenuPlan.fromMap(
        current.id,
        (await _weeks(firestore).doc('2026-W07').get()).data()!,
      );
      expect(currentRead.entries.map((e) => e.recipeId), ['keep']);
      expect(currentRead.revId, isNot(current.revId));
      expect(currentRead.baseRevId, current.revId);
      expect(currentRead.contributorUserIds, containsAll([_bob, _alice]));

      final later = (await _weeks(firestore).doc('2026-W09').get()).data()!;
      expect(later['entries'], isEmpty);
    });

    test('a non-member scrubs nothing', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedHousehold(firestore);
      await _seedWeek(
        firestore,
        DateTime(2026, 2, 10),
        entries: [_entry('gone')],
      );
      final repo = _repo(firestore, authedUserId: _carol);

      final changed = await withClock(
        Clock.fixed(DateTime(2026, 2, 11)),
        () => repo.removeRecipeFromAllPlans(userId: _hid, recipeId: 'gone'),
      );

      expect(changed, 0);
      final data = (await _weeks(firestore).doc('2026-W07').get()).data()!;
      expect(data['entries'], hasLength(1));
    });
  });

  test('validateDeletePermission is always false', () async {
    expect(
      await _repo(FakeFirebaseFirestore()).validateDeletePermission(
        _alice,
        'hh1_2026-W06',
      ),
      isFalse,
    );
  });

  // A member who has left still has the household in their cache, so the
  // client check passes and the server refuses the week read.
  test(
    'a week read the server refuses becomes PermissionDeniedException',
    () async {
      final week = _MockDoc();
      when(() => week.get(any())).thenThrow(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );
      await expectLater(
        _repoOverWeek(
          week,
        ).fetchForWeek(userId: _hid, weekStart: DateTime(2026, 2, 2)),
        throwsA(isA<PermissionDeniedException>()),
      );
    },
  );

  test('a watched week answers fetchForWeek, but a fresh read asks the '
      'server and says when only the cache answered', () async {
    final stored = FakeFirebaseFirestore();
    await _seedHousehold(stored);
    await _seedWeek(stored, _feb, entries: [_entry('r1')]);
    final weeks = _weeks(stored);
    final real = await weeks.doc('2026-W06').get();
    final live = _MockSnap();
    when(() => live.exists).thenReturn(true);
    when(live.data).thenReturn(real.data());
    when(() => live.id).thenReturn(real.id);
    when(() => live.reference).thenReturn(real.reference);
    when(() => live.metadata).thenReturn(_Metadata(isFromCache: false));
    final copy = _MockSnap();
    when(() => copy.exists).thenReturn(false);
    when(() => copy.metadata).thenReturn(_Metadata(isFromCache: true));
    final ref = _MockDoc();
    when(ref.snapshots).thenAnswer((_) => Stream.value(live));
    when(() => ref.get(any())).thenAnswer((_) async => copy);
    final repo = _repoOverWeek(ref);

    await repo.live.watchWeek(userId: _hid, weekStart: _feb);
    final watched = await repo.fetchForWeek(userId: _hid, weekStart: _feb);
    expect(watched!.entries.single.recipeId, 'r1');
    verifyNever(() => ref.get(any()));

    // The listener is not told that the connection is gone.
    final fresh = await repo.fetchFreshWeek(userId: _hid, weekStart: _feb);
    expect(fresh.fromServer, isFalse);
    await repo.fetchFreshWeek(
      userId: _hid,
      weekStart: _feb,
      copyOnly: true,
    );
    expect(
      [
        for (final o in verify(() => ref.get(captureAny())).captured)
          (o as GetOptions).source,
      ],
      [Source.serverAndCache, Source.cache],
    );
    repo.live.stopWatching();
  });
}

/// A member's repository whose every week is [week].
FirebaseHouseholdWeekPlanRepository _repoOverWeek(_MockDoc week) {
  final firestore = _MockFirestore();
  final households = _MockCollection();
  final household = _MockDoc();
  final weeks = _MockCollection();
  final householdSnap = _MockSnap();
  when(
    () => firestore.collection(FirestoreCollections.households),
  ).thenReturn(households);
  when(() => households.doc(_hid)).thenReturn(household);
  when(() => household.get(any())).thenAnswer((_) async => householdSnap);
  when(() => householdSnap.exists).thenReturn(true);
  when(householdSnap.data).thenReturn({
    'memberUserIds': [_alice, _bob],
  });
  when(
    () => household.collection(FirestoreCollections.householdWeeks),
  ).thenReturn(weeks);
  when(() => weeks.doc(any())).thenReturn(week);
  final auth = FakeAuthRepository()
    ..setAuthState(
      user: FakeUser(uid: _alice),
      userId: _alice,
      isAuthenticated: true,
    );
  return FirebaseHouseholdWeekPlanRepository(
    homeHouseholdFor: (_) => null,
    firestore: firestore,
    authRepository: auth,
  );
}

class _Metadata extends Fake implements SnapshotMetadata {
  _Metadata({required this.isFromCache});

  @override
  final bool isFromCache;

  @override
  bool get hasPendingWrites => false;
}

class _MockFirestore extends Mock implements FirebaseFirestore {}

// ignore: subtype_of_sealed_class
class _MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockDoc extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockSnap extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}
