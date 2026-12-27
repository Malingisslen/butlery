/// Unit tests for FirebaseWeeklyMenuPlanRepository.
///
/// Pure-Dart; FakeFirebaseFirestore. Covers the recipe-delete cascade
/// ([removeRecipeFromAllPlans]) and the GDPR export ([exportAllByUser]), which
/// list a person's weeks by the stored `userId`.
library;

// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_weekly_menu_plan_repository.dart';
import 'package:butlery/viewmodels/menu/own_week_saves.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

const _alice = 'user-alice';
const _bob = 'user-bob';
const _sharedRecipe = 'recipe-shared';

FirebaseWeeklyMenuPlanRepository _repo(
  FakeFirebaseFirestore firestore, {
  String authedUserId = _alice,
  bool withAudit = false,
}) {
  final mockAuth = FakeAuthRepository();
  mockAuth.setAuthState(
    user: FakeUser(uid: authedUserId),
    userId: authedUserId,
    isAuthenticated: true,
  );
  return FirebaseWeeklyMenuPlanRepository(
    firestore: firestore,
    authRepository: mockAuth,
    auditRepository: withAudit ? FirebaseAuditRepository(firestore) : null,
  );
}

/// A repository whose auth repository reports nobody signed in.
FirebaseWeeklyMenuPlanRepository _signedOutRepo(
  FakeFirebaseFirestore firestore,
) {
  final mockAuth = FakeAuthRepository();
  mockAuth.setAuthState(user: null, userId: null, isAuthenticated: false);
  return FirebaseWeeklyMenuPlanRepository(
    firestore: firestore,
    authRepository: mockAuth,
    auditRepository: FirebaseAuditRepository(firestore),
  );
}

/// A plan for [userId] in the ISO week of [date], optionally holding the
/// shared recipe in middag on monday.
WeeklyMenuPlan _plan({
  required String userId,
  required DateTime date,
  bool withSharedRecipe = false,
}) {
  final base = WeeklyMenuPlan.empty(userId: userId, date: date);
  if (!withSharedRecipe) return base;
  return base.copyWith(
    entries: [
      WeeklyMenuPlanEntry.create(
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: _sharedRecipe,
        recipeTitle: 'Delad rätt',
      ),
    ],
  );
}

Future<void> _seed(FakeFirebaseFirestore firestore, WeeklyMenuPlan plan) async {
  await firestore
      .collection(FirestoreCollections.weeklyMenuPlans)
      .doc(plan.id)
      .set(plan.toFirestore());
}

class _Metadata extends Fake implements SnapshotMetadata {
  _Metadata(this.isFromCache);

  @override
  final bool isFromCache;
}

void main() {
  setUpAll(() {
    registerFallbackValue(const GetOptions());
    // `FieldValue` keeps the factory it finds at first use. The fake installs
    // its own here, before a test on `_MockFirestore` can reach it first in a
    // shard.
    FakeFirebaseFirestore();
  });

  // Two consecutive weeks so each user owns >1 doc — the query must
  // sweep ALL of a user's weeks, not just one.
  final week1 = DateTime.utc(2026, 1, 12); // ISO week
  final week2 = DateTime.utc(2026, 1, 19);

  group('removeRecipeFromAllPlans (owner\'s weeks)', () {
    test('scrubs the recipe from every one of the owner\'s plans', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      await _seed(
        firestore,
        _plan(userId: _alice, date: week1, withSharedRecipe: true),
      );
      await _seed(
        firestore,
        _plan(userId: _alice, date: week2, withSharedRecipe: true),
      );

      final affected = await repo.removeRecipeFromAllPlans(
        userId: _alice,
        recipeId: _sharedRecipe,
      );

      expect(affected, 2);

      for (final week in [week1, week2]) {
        final doc = await firestore
            .collection(FirestoreCollections.weeklyMenuPlans)
            .doc(IsoWeekUtils.weekIdFor(_alice, IsoWeekUtils.weekStartOf(week)))
            .get();
        final plan = WeeklyMenuPlan.fromMap(doc.id, doc.data()!);
        expect(plan.entries.where((e) => e.recipeId == _sharedRecipe), isEmpty);
      }
    });

    test('moves the time of the week by a step only, so an unsent edit does '
        'not take it for the server\'s own clean-up (BUT-2738)', () async {
      final firestore = FakeFirebaseFirestore();
      // Long ago, so that today's time cannot pass for the step.
      final read = _plan(
        userId: _alice,
        date: week1,
        withSharedRecipe: true,
      ).copyWith(updatedAt: DateTime(2026, 1, 1)).nextRevision();
      await _seed(firestore, read);

      await _repo(
        firestore,
      ).removeRecipeFromAllPlans(userId: _alice, recipeId: _sharedRecipe);

      final doc = await firestore
          .collection(FirestoreCollections.weeklyMenuPlans)
          .doc(read.id)
          .get();
      final scrubbed = WeeklyMenuPlan.fromMap(doc.id, doc.data()!);
      final sent = read
          .copyWith(
            entries: [
              ...read.entries,
              WeeklyMenuPlanEntry.create(
                day: DayOfWeek.tue,
                slot: MealSlot.middag,
                recipeId: 'other',
                recipeTitle: 'Annan',
              ),
            ],
          )
          .nextRevision();
      final bases = OwnWeekBases()..sending(sent, read);
      expect(
        bases.onTopOf(scrubbed, sent, suitsLunchbox: (_) => true),
        isNull,
      );
      expect(
        scrubbed.updatedAt.difference(read.updatedAt),
        const Duration(milliseconds: 1),
      );
    });

    test('does not touch another user\'s plans', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      await _seed(
        firestore,
        _plan(userId: _alice, date: week1, withSharedRecipe: true),
      );
      await _seed(
        firestore,
        _plan(userId: _bob, date: week1, withSharedRecipe: true),
      );

      await repo.removeRecipeFromAllPlans(
        userId: _alice,
        recipeId: _sharedRecipe,
      );

      final bobDoc = await firestore
          .collection(FirestoreCollections.weeklyMenuPlans)
          .doc(IsoWeekUtils.weekIdFor(_bob, IsoWeekUtils.weekStartOf(week1)))
          .get();
      final bobPlan = WeeklyMenuPlan.fromMap(bobDoc.id, bobDoc.data()!);
      expect(bobPlan.entries.any((e) => e.recipeId == _sharedRecipe), isTrue);
    });
  });

  group('a week is the owner\'s by its stored userId, not by its id', () {
    // The ids are the part of the fixture that disagrees with the field:
    // a listing by id prefix would pick up and miss exactly these two.
    const strayId = 'legacy-doc-1';
    const lookalikeId = '${_alice}_2026-W99';

    Future<FakeFirebaseFirestore> seeded() async {
      final firestore = FakeFirebaseFirestore();
      final col = firestore.collection(FirestoreCollections.weeklyMenuPlans);
      final alicesStray = _plan(
        userId: _alice,
        date: week1,
        withSharedRecipe: true,
      );
      await col.doc(strayId).set(alicesStray.toFirestore());
      final bobsLookalike = _plan(
        userId: _bob,
        date: week1,
        withSharedRecipe: true,
      );
      await col.doc(lookalikeId).set(bobsLookalike.toFirestore());
      return firestore;
    }

    test('exportAllByUser lists the stored owner\'s week and not a '
        'look-alike id', () async {
      final exported = await _repo(await seeded()).exportAllByUser(_alice);

      expect(exported.map((r) => r['id']), [strayId]);
    });

    test('removeRecipeFromAllPlans scrubs the stored owner\'s week and '
        'leaves the look-alike id alone', () async {
      final firestore = await seeded();

      final changed = await _repo(
        firestore,
      ).removeRecipeFromAllPlans(userId: _alice, recipeId: _sharedRecipe);

      expect(changed, 1);
      final col = firestore.collection(FirestoreCollections.weeklyMenuPlans);
      final stray = (await col.doc(strayId).get()).data()!;
      expect(stray['entries'], isEmpty);
      final lookalike = (await col.doc(lookalikeId).get()).data()!;
      expect(lookalike['entries'], isNotEmpty);
    });
  });

  group('fetchForWeek (cache-first)', () {
    test(
      'a cached ABSENCE stands in when the server is unreachable — the opt-in '
      'is passed at this call site',
      () async {
        // BUT-1961. `fake_cloud_firestore` ignores `GetOptions(source:)`, so
        // every other test in this group is blind to which read happened:
        // deleting `acceptCachedAbsence: true` from `fetchForWeek` leaves them
        // all green. Measured. This one drives a mocked reference so the
        // sources actually requested are observable.
        final ref = _MockDocRef();
        final absent = _MockSnapshot();
        when(() => absent.exists).thenReturn(false);
        var call = 0;
        when(() => ref.get(any())).thenAnswer((_) async {
          call++;
          if (call == 1) return absent;
          throw FirebaseException(plugin: 'x', code: 'unavailable');
        });

        final col = _MockCollectionRef();
        when(() => col.doc(any())).thenReturn(ref);
        final firestore = _MockFirestore();
        when(
          () => firestore.collection(FirestoreCollections.weeklyMenuPlans),
        ).thenReturn(col);

        final mockAuth = FakeAuthRepository();
        mockAuth.setAuthState(
          user: FakeUser(uid: _alice),
          userId: _alice,
          isAuthenticated: true,
        );
        final repo = FirebaseWeeklyMenuPlanRepository(
          firestore: firestore,
          authRepository: mockAuth,
        );

        final fetched = await repo.fetchForWeek(
          userId: _alice,
          weekStart: IsoWeekUtils.weekStartOf(week1),
        );

        expect(fetched, isNull, reason: 'an absent week reads as no plan');
        expect(
          verify(
            () => ref.get(captureAny()),
          ).captured.cast<GetOptions>().map((o) => o.source).toList(),
          equals([Source.cache, Source.serverAndCache]),
          reason: 'the server is asked first; the cache only stands in after',
        );
      },
    );

    test(
      'without the opt-in the same offline read THROWS',
      () async {
        // The contrast that makes the test above mean something: this is what
        // the other two callers of `getDocCacheFirst` still do.
        final ref = _MockDocRef();
        final absent = _MockSnapshot();
        when(() => absent.exists).thenReturn(false);
        var call = 0;
        when(() => ref.get(any())).thenAnswer((_) async {
          call++;
          if (call == 1) return absent;
          throw FirebaseException(plugin: 'x', code: 'unavailable');
        });

        await expectLater(
          () => _BareCacheFirstProbe(ref).run(),
          throwsA(isA<FirebaseException>()),
        );
      },
    );

    test('returns a seeded plan for the requested week', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      await _seed(firestore, _plan(userId: _alice, date: week1));

      final fetched = await repo.fetchForWeek(
        userId: _alice,
        weekStart: IsoWeekUtils.weekStartOf(week1),
      );

      expect(fetched, isNotNull);
      expect(
        fetched!.id,
        IsoWeekUtils.weekIdFor(_alice, IsoWeekUtils.weekStartOf(week1)),
      );
    });

    test('returns null for a never-cached week without throwing', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      // Nothing seeded: the cache-first read misses, falls back, and the
      // !exists check must yield null rather than an uncaught throw — the
      // graceful-offline contract for BUT-1360 item 7.
      final fetched = await repo.fetchForWeek(
        userId: _alice,
        weekStart: IsoWeekUtils.weekStartOf(week2),
      );

      expect(fetched, isNull);
    });
  });

  group('fetchFreshWeek (BUT-2761)', () {
    FirebaseWeeklyMenuPlanRepository over(
      DocumentReference<Map<String, dynamic>> ref,
    ) {
      final col = _MockCollectionRef();
      when(() => col.doc(any())).thenReturn(ref);
      final firestore = _MockFirestore();
      when(
        () => firestore.collection(FirestoreCollections.weeklyMenuPlans),
      ).thenReturn(col);
      final auth = FakeAuthRepository()
        ..setAuthState(
          user: FakeUser(uid: _alice),
          userId: _alice,
          isAuthenticated: true,
        );
      return FirebaseWeeklyMenuPlanRepository(
        firestore: firestore,
        authRepository: auth,
      );
    }

    List<Source> sourcesAsked(_MockDocRef ref) => [
      for (final o in verify(() => ref.get(captureAny())).captured)
        (o as GetOptions).source,
    ];

    for (final fromCache in [true, false]) {
      test('one read, the server first; an absence from the '
          '${fromCache ? 'cache' : 'server'} says where it is from', () async {
        final absent = _MockSnapshot();
        when(() => absent.exists).thenReturn(false);
        when(() => absent.metadata).thenReturn(_Metadata(fromCache));
        final ref = _MockDocRef();
        when(() => ref.get(any())).thenAnswer((_) async => absent);

        final read = await over(ref).fetchFreshWeek(
          userId: _alice,
          weekStart: IsoWeekUtils.weekStartOf(week1),
        );

        expect(read.week, isNull);
        expect(read.fromServer, !fromCache);
        expect(sourcesAsked(ref), [Source.serverAndCache]);
      });
    }

    test('gives back the stored week', () async {
      final firestore = FakeFirebaseFirestore();
      await _seed(
        firestore,
        _plan(userId: _alice, date: week1, withSharedRecipe: true),
      );

      final read = await _repo(firestore).fetchFreshWeek(
        userId: _alice,
        weekStart: IsoWeekUtils.weekStartOf(week1),
      );

      expect(read.week!.entries.single.recipeId, _sharedRecipe);
      expect(read.fromServer, isTrue);
    });

    test('the copy is asked of the cache alone and is never the server\'s '
        'answer', () async {
      final absent = _MockSnapshot();
      when(() => absent.exists).thenReturn(false);
      when(() => absent.metadata).thenReturn(_Metadata(false));
      final ref = _MockDocRef();
      when(() => ref.get(any())).thenAnswer((_) async => absent);

      final read = await over(ref).fetchFreshWeek(
        userId: _alice,
        weekStart: IsoWeekUtils.weekStartOf(week1),
        copyOnly: true,
      );

      expect(read.fromServer, isFalse);
      expect(sourcesAsked(ref), [Source.cache]);
    });

    test('another person\'s week is refused, with one audit row naming who '
        'asked', () async {
      final firestore = FakeFirebaseFirestore();
      await expectLater(
        _repo(firestore, withAudit: true).fetchFreshWeek(
          userId: _bob,
          weekStart: IsoWeekUtils.weekStartOf(week1),
        ),
        throwsA(isA<PermissionDeniedException>()),
      );
      await pumpEventQueue();

      final rows = await firestore
          .collection(FirestoreCollections.auditLogs)
          .get();
      final row = rows.docs.single.data();
      expect(row['granted'], isFalse);
      expect(row['operation'], 'fetchFreshWeek');
      expect(row['userId'], _alice);
    });
  });

  group('exportAllByUser (GDPR, owner\'s weeks)', () {
    test('exports every plan owned by the user', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      await _seed(firestore, _plan(userId: _alice, date: week1));
      await _seed(firestore, _plan(userId: _alice, date: week2));

      final exported = await repo.exportAllByUser(_alice);

      expect(exported, hasLength(2));
      final ids = exported.map((row) => row['id'] as String).toSet();
      expect(
        ids,
        {
          IsoWeekUtils.weekIdFor(_alice, IsoWeekUtils.weekStartOf(week1)),
          IsoWeekUtils.weekIdFor(_alice, IsoWeekUtils.weekStartOf(week2)),
        },
      );
    });

    test('excludes other users\' plans from the export', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      await _seed(firestore, _plan(userId: _alice, date: week1));
      await _seed(firestore, _plan(userId: _bob, date: week1));

      final exported = await repo.exportAllByUser(_alice);

      expect(exported, hasLength(1));
      expect(
        exported.single['id'],
        IsoWeekUtils.weekIdFor(_alice, IsoWeekUtils.weekStartOf(week1)),
      );
    });

    test(
      'exports a week\'s lunchboxes with who takes them (BUT-2486)',
      () async {
        final firestore = FakeFirebaseFirestore();
        final repo = _repo(firestore);
        await _seed(
          firestore,
          _plan(userId: _alice, date: week1).copyWith(
            lunchboxes: {
              BoxSlots.lunch(DayOfWeek.wed): const Lunchbox(
                source: LunchboxSource.prepDay,
                recipeId: 'r-prep',
                recipeTitle: 'Matlåda',
                takerIds: ['member-a', 'member-b'],
              ),
            },
          ),
        );

        final exported = await repo.exportAllByUser(_alice);

        final data = exported.single['data'] as Map<String, dynamic>;
        final boxes = data['lunchboxes'] as Map<String, dynamic>;
        final wed = boxes['wed'] as Map<String, dynamic>;
        expect(wed['recipeId'], 'r-prep');
        expect(wed['takerIds'], ['member-a', 'member-b']);
      },
    );
  });

  group('save audits refusals only (BUT-1981)', () {
    // GDPR Art. 30 is a register of processing categories and purposes, not an
    // access log (checked 2026-08-29), so a row per GRANTED save bought no
    // legal cover — only cost. The refusal row stays: being able to show what
    // was refused is the part with accountability value. Malin's call.
    //
    // Asserted against the real `FirebaseAuditRepository` over the same fake
    // Firestore, so this reads the rows that would actually be written rather
    // than a mock's call log.
    test('a GRANTED save writes no audit row', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore, withAudit: true);
      final plan = _plan(userId: _alice, date: DateTime(2026, 4, 15));

      await repo.save(plan);

      final rows = await firestore
          .collection(FirestoreCollections.auditLogs)
          .get();
      expect(rows.docs, isEmpty);
      // The save itself must still have happened — otherwise an empty audit
      // collection would also be satisfied by a write that never ran.
      final saved = await firestore
          .collection(FirestoreCollections.weeklyMenuPlans)
          .doc(plan.id)
          .get();
      expect(saved.exists, isTrue);
    });

    test(
      'a save with nobody signed in throws before writing anything',
      () async {
        // `requireCurrentUserId()` is resolved BEFORE the permission gate, not
        // inside the refusal branch. Inside it, a signed-out save would throw on
        // the way to the audit call and lose the refusal row — and, for a
        // well-formed plan, would skip the assertion entirely and write.
        final firestore = FakeFirebaseFirestore();
        final repo = _signedOutRepo(firestore);
        final plan = _plan(userId: _alice, date: DateTime(2026, 4, 15));

        await expectLater(
          repo.save(plan),
          throwsA(isA<AuthenticationException>()),
        );

        final saved = await firestore
            .collection(FirestoreCollections.weeklyMenuPlans)
            .doc(plan.id)
            .get();
        expect(saved.exists, isFalse);
        // And no audit row: the throw precedes the audit call, so a signed-out
        // save leaves nothing behind at all.
        final rows = await firestore
            .collection(FirestoreCollections.auditLogs)
            .get();
        expect(rows.docs, isEmpty);
      },
    );

    test(
      'a REFUSED save writes exactly one audit row, and does not write the plan',
      () async {
        final firestore = FakeFirebaseFirestore();
        final repo = _repo(firestore, authedUserId: _bob, withAudit: true);
        // The refusal has to be staged with a MIS-KEYED plan: this
        // repository's `validateUpdatePermission` compares the plan to itself
        // (`entity.userId == userId`, where `userId` IS `plan.userId`), so it
        // cannot fail for a well-formed plan whoever is signed in. Cross-user
        // writes are refused by `firestore.rules`, not here;
        // the client gate catches mis-keying, which is what this stages.
        final wellFormed = _plan(userId: _alice, date: DateTime(2026, 4, 15));
        final plan = WeeklyMenuPlan(
          id: 'someone-else_2026-W16',
          userId: wellFormed.userId,
          weekStartDate: wellFormed.weekStartDate,
          entries: wellFormed.entries,
          createdAt: wellFormed.createdAt,
          updatedAt: wellFormed.updatedAt,
        );

        await expectLater(
          repo.save(plan),
          throwsA(isA<PermissionDeniedException>()),
        );

        final rows = await firestore
            .collection(FirestoreCollections.auditLogs)
            .get();
        expect(rows.docs, hasLength(1));
        expect(rows.docs.single.data()['granted'], isFalse);
        // The AUTHENTICATED actor (bob), not the plan's claimed owner (alice):
        // the rules refuse an `audit_logs` create whose uid does not match the
        // caller, so a row naming the claim would be lost.
        expect(rows.docs.single.data()['userId'], _bob);

        final saved = await firestore
            .collection(FirestoreCollections.weeklyMenuPlans)
            .doc(plan.id)
            .get();
        expect(saved.exists, isFalse);
      },
    );
  });

  group('save turns a refusal into a week conflict (BUT-2215)', () {
    // `fake_cloud_firestore` does not run `firestore.rules`, so the refusal is
    // staged with a mocked reference: `set` answers permission-denied, and
    // `get` answers the week as the server holds it.
    final stored = WeeklyMenuPlan(
      id: '${_alice}_2026-W16',
      userId: _alice,
      weekStartDate: DateTime.utc(2026, 4, 13),
      entries: const [],
      createdAt: DateTime.utc(2026, 4, 1, 10),
      updatedAt: DateTime.utc(2026, 4, 1, 10),
      revId: 'rev-server',
      baseRevId: 'rev-before',
    );

    FirebaseWeeklyMenuPlanRepository refusingRepo(
      _MockDocRef ref,
      WeeklyMenuPlan server,
    ) {
      when(() => ref.set(any())).thenThrow(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );
      final snapshot = _MockSnapshot();
      when(() => snapshot.exists).thenReturn(true);
      when(() => snapshot.id).thenReturn(server.id);
      when(() => snapshot.data()).thenReturn(server.toFirestore());
      when(() => ref.get(any())).thenAnswer((_) async => snapshot);
      final col = _MockCollectionRef();
      when(() => col.doc(any())).thenReturn(ref);
      return _mockedRepo(col);
    }

    /// The copy a save sends when it was built on a week whose revId was
    /// [baseRevId].
    WeeklyMenuPlan sentOn(String? baseRevId, {DateTime? createdAt}) =>
        WeeklyMenuPlan(
          id: stored.id,
          userId: _alice,
          weekStartDate: stored.weekStartDate,
          entries: const [],
          createdAt: createdAt ?? stored.createdAt,
          updatedAt: DateTime.utc(2026, 4, 2),
          revId: baseRevId,
        ).nextRevision();

    test('permission-denied with another revId on the server is a conflict '
        'carrying the server week', () async {
      final ref = _MockDocRef();
      final repo = refusingRepo(ref, stored);

      await expectLater(
        repo.save(sentOn('rev-before')),
        throwsA(
          isA<WeekPlanConflictException>().having(
            (e) => e.remote.revId,
            'remote.revId',
            'rev-server',
          ),
        ),
      );
      final sources = verify(
        () => ref.get(captureAny()),
      ).captured.cast<GetOptions>().map((o) => o.source);
      expect(sources, [Source.server], reason: 'one SERVER read, no cache');
    });

    test('a save built on a week without revId over one that has it is a '
        'conflict', () async {
      final ref = _MockDocRef();
      final repo = refusingRepo(ref, stored);

      await expectLater(
        repo.save(sentOn(null)),
        throwsA(isA<WeekPlanConflictException>()),
      );
    });

    test('the same base and createdAt rethrows the refusal as today', () async {
      final ref = _MockDocRef();
      final repo = refusingRepo(ref, stored);

      await expectLater(
        repo.save(sentOn('rev-server')),
        throwsA(
          isA<FirebaseException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
    });

    test(
      'a refused replay of a save that already landed returns quietly',
      () async {
        final ref = _MockDocRef();
        final repo = refusingRepo(ref, stored);
        // The server already holds this save's revId: the write landed and a
        // resend was refused, so neither a conflict nor the refusal surfaces.
        final landed = WeeklyMenuPlan(
          id: stored.id,
          userId: _alice,
          weekStartDate: stored.weekStartDate,
          entries: const [],
          createdAt: stored.createdAt,
          updatedAt: DateTime.utc(2026, 4, 2),
          revId: 'rev-server',
          baseRevId: 'rev-before',
        );

        await repo.save(landed);
      },
    );

    test(
      'another createdAt on the same base is a conflict (BUT-1961)',
      () async {
        final ref = _MockDocRef();
        final repo = refusingRepo(ref, stored);

        await expectLater(
          repo.save(
            sentOn('rev-server', createdAt: DateTime.utc(2026, 4, 2, 9)),
          ),
          throwsA(isA<WeekPlanConflictException>()),
        );
      },
    );

    test('a granted save writes revId and baseRevId as they are', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      final plan = sentOn('rev-server');

      await repo.save(plan);

      final saved = await firestore
          .collection(FirestoreCollections.weeklyMenuPlans)
          .doc(plan.id)
          .get();
      expect(saved.data()!['revId'], plan.revId);
      expect(saved.data()!['baseRevId'], 'rev-server');
    });
  });

  test('removeRecipeFromAllPlans writes a new revision built on the read one '
      'for every plan it changes (BUT-2215)', () async {
    final firestore = FakeFirebaseFirestore();
    final withRecipe = _plan(
      userId: _alice,
      date: DateTime.utc(2026, 1, 12),
      withSharedRecipe: true,
    ).nextRevision().nextRevision();
    final legacy = _plan(
      userId: _alice,
      date: DateTime.utc(2026, 1, 19),
      withSharedRecipe: true,
    );
    final untouched = _plan(
      userId: _alice,
      date: DateTime.utc(2026, 1, 26),
    ).nextRevision();
    await _seed(firestore, withRecipe);
    await _seed(firestore, legacy);
    await _seed(firestore, untouched);

    final changed = await _repo(
      firestore,
    ).removeRecipeFromAllPlans(userId: _alice, recipeId: _sharedRecipe);

    Future<Map<String, dynamic>> dataOf(String id) async =>
        (await firestore
                .collection(FirestoreCollections.weeklyMenuPlans)
                .doc(id)
                .get())
            .data()!;
    expect(changed, 2);
    final scrubbed = await dataOf(withRecipe.id);
    expect(scrubbed['entries'], isEmpty);
    expect(scrubbed['revId'], isA<String>());
    expect(scrubbed['revId'], isNot(withRecipe.revId));
    expect(scrubbed['baseRevId'], withRecipe.revId);
    final legacyScrubbed = await dataOf(legacy.id);
    expect(legacyScrubbed['revId'], isA<String>());
    expect(
      legacyScrubbed['baseRevId'],
      isNull,
      reason: 'a week without revId is built on no revision',
    );
    final kept = await dataOf(untouched.id);
    expect(kept['revId'], untouched.revId, reason: 'not changed, not touched');
  });

  group('removeRecipeFromAllPlans and lunchboxes (BUT-2486)', () {
    const prepOfShared = Lunchbox(
      source: LunchboxSource.prepDay,
      recipeId: _sharedRecipe,
      recipeTitle: 'Delad rätt',
    );
    const suggestionOfOther = Lunchbox(
      source: LunchboxSource.suggestion,
      recipeId: 'recipe-other',
      recipeTitle: 'Annan rätt',
    );

    Future<Map<String, dynamic>> dataOf(
      FakeFirebaseFirestore firestore,
      String id,
    ) async =>
        (await firestore
                .collection(FirestoreCollections.weeklyMenuPlans)
                .doc(id)
                .get())
            .data()!;

    test('a week whose only hold on the recipe is a stored lunchbox is '
        'changed, and loses the box', () async {
      final firestore = FakeFirebaseFirestore();
      final plan = _plan(userId: _alice, date: week1).copyWith(
        lunchboxes: {BoxSlots.lunch(DayOfWeek.wed): prepOfShared},
      );
      await _seed(firestore, plan);

      final changed = await _repo(
        firestore,
      ).removeRecipeFromAllPlans(userId: _alice, recipeId: _sharedRecipe);

      expect(changed, 1);
      final data = await dataOf(firestore, plan.id);
      expect(
        data.containsKey('lunchboxes'),
        isFalse,
        reason: 'the last box going removes the stored field',
      );
    });

    test(
      'a box storing another recipe stays and the week counts as changed',
      () async {
        // The fake deep-merges a nested map on update(), so the removal of
        // the sibling box is not observable here; the sole-box test above
        // pins removal through FieldValue.delete().
        final firestore = FakeFirebaseFirestore();
        final plan = _plan(userId: _alice, date: week1).copyWith(
          lunchboxes: {
            BoxSlots.lunch(DayOfWeek.wed): prepOfShared,
            BoxSlots.lunch(DayOfWeek.thu): suggestionOfOther,
          },
        );
        await _seed(firestore, plan);

        final changed = await _repo(
          firestore,
        ).removeRecipeFromAllPlans(userId: _alice, recipeId: _sharedRecipe);

        expect(changed, 1);
        final stored = WeeklyMenuPlan.fromMap(
          plan.id,
          await dataOf(firestore, plan.id),
        );
        expect(
          stored.lunchboxes[BoxSlots.lunch(DayOfWeek.thu)]!.recipeId,
          'recipe-other',
        );
      },
    );

    test('same-week leftovers stay when the middag entry is scrubbed '
        'from the same week', () async {
      final firestore = FakeFirebaseFirestore();
      final plan =
          _plan(
            userId: _alice,
            date: week1,
            withSharedRecipe: true,
          ).copyWith(
            lunchboxes: {
              BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
                source: LunchboxSource.leftovers,
                fromDay: DayOfWeek.mon,
              ),
            },
          );
      await _seed(firestore, plan);

      await _repo(
        firestore,
      ).removeRecipeFromAllPlans(userId: _alice, recipeId: _sharedRecipe);

      final stored = WeeklyMenuPlan.fromMap(
        plan.id,
        await dataOf(firestore, plan.id),
      );
      expect(stored.entries, isEmpty);
      expect(stored.lunchboxes.keys, [BoxSlots.lunch(DayOfWeek.tue)]);
    });

    test('a week with neither an entry nor a box of the recipe is not '
        'touched', () async {
      final firestore = FakeFirebaseFirestore();
      final plan = _plan(userId: _alice, date: week1)
          .copyWith(
            lunchboxes: {BoxSlots.lunch(DayOfWeek.thu): suggestionOfOther},
          )
          .nextRevision();
      await _seed(firestore, plan);

      final changed = await _repo(
        firestore,
      ).removeRecipeFromAllPlans(userId: _alice, recipeId: _sharedRecipe);

      expect(changed, 0);
      final data = await dataOf(firestore, plan.id);
      expect(data['revId'], plan.revId);
      expect(data['lunchboxes'], isNotEmpty);
    });
  });

  group('removeRecipeFromAllPlans and chosen alternatives (BUT-2483)', () {
    // As EntryChoiceWriter writes them: a 16-character line hash, the
    // allergen the pick was made for, set by the app.
    EntryVariant margarine(int index) => EntryVariant(
      ingredientIndex: index,
      lineHash: 'a1b2c3d4e5f60718',
      chosen: 'margarin',
      reasonKey: 'laktos',
      auto: true,
    );

    WeeklyMenuPlanEntry dish(DayOfWeek day, String recipeId, int line) =>
        WeeklyMenuPlanEntry.create(
          day: day,
          slot: MealSlot.middag,
          recipeId: recipeId,
          recipeTitle: recipeId,
        ).copyWith(variants: [margarine(line)]);

    Future<Map<String, dynamic>> dataOf(
      FakeFirebaseFirestore firestore,
      String id,
    ) async =>
        (await firestore
                .collection(FirestoreCollections.weeklyMenuPlans)
                .doc(id)
                .get())
            .data()!;

    test('the removed dish\'s rows go and the other dish\'s stay', () async {
      final firestore = FakeFirebaseFirestore();
      final removed = dish(DayOfWeek.mon, _sharedRecipe, 2);
      final kept = dish(DayOfWeek.tue, 'recipe-other', 4);
      final plan = WeeklyMenuPlan.empty(
        userId: _alice,
        date: week1,
      ).copyWith(entries: [removed, kept]);
      await _seed(firestore, plan);
      expect(
        (await dataOf(firestore, plan.id))['variants'],
        hasLength(2),
        reason: 'premise: both dishes stored their row',
      );

      final changed = await _repo(
        firestore,
      ).removeRecipeFromAllPlans(userId: _alice, recipeId: _sharedRecipe);

      expect(changed, 1);
      final data = await dataOf(firestore, plan.id);
      final rows = data['variants'] as List<dynamic>;
      expect(rows.map((r) => (r as Map)['entryId']), [kept.id]);
      final stored = WeeklyMenuPlan.fromMap(plan.id, data);
      expect(stored.entries.single.variants.single.ingredientIndex, 4);
    });

    test('the last dish with rows going removes the stored field', () async {
      final firestore = FakeFirebaseFirestore();
      final plan = WeeklyMenuPlan.empty(userId: _alice, date: week1).copyWith(
        entries: [
          dish(DayOfWeek.mon, _sharedRecipe, 2),
          WeeklyMenuPlanEntry.create(
            day: DayOfWeek.tue,
            slot: MealSlot.middag,
            recipeId: 'recipe-other',
            recipeTitle: 'Annan rätt',
          ),
        ],
      );
      await _seed(firestore, plan);

      await _repo(
        firestore,
      ).removeRecipeFromAllPlans(userId: _alice, recipeId: _sharedRecipe);

      final data = await dataOf(firestore, plan.id);
      expect(data.containsKey('variants'), isFalse);
      expect((data['entries'] as List<dynamic>), hasLength(1));
    });
  });

  group('removeRecipeFromAllPlans after a stale read (BUT-2215)', () {
    // A server that applies `firestore.rules`' lineage conjunct to `update`:
    // the update must name the stored revId as its base.
    late Map<String, dynamic> server;
    late int updates;
    late List<Source?> reads;
    late void Function() moveOnEachUpdate;

    final week = _plan(
      userId: _alice,
      date: DateTime.utc(2026, 2, 2),
      withSharedRecipe: true,
    );

    FirebaseWeeklyMenuPlanRepository lineageRepo(Map<String, dynamic> read) {
      updates = 0;
      reads = [];
      moveOnEachUpdate = () {};
      final ref = _MockDocRef();
      when(() => ref.update(any())).thenAnswer((inv) async {
        updates++;
        final data = Map<String, dynamic>.from(
          inv.positionalArguments.single as Map<Object, Object?>,
        );
        // Another write may land between the read and this update.
        moveOnEachUpdate();
        final refused = data['baseRevId'] != server['revId'];
        if (refused) {
          throw FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          );
        }
        server = {...server, ...data};
      });
      when(() => ref.get(any())).thenAnswer((inv) async {
        reads.add((inv.positionalArguments.first as GetOptions?)?.source);
        final snapshot = _MockSnapshot();
        when(() => snapshot.exists).thenReturn(true);
        when(() => snapshot.id).thenReturn(week.id);
        when(() => snapshot.data()).thenReturn(server);
        return snapshot;
      });
      final doc = _MockQueryDocSnapshot();
      when(() => doc.id).thenReturn(week.id);
      when(() => doc.data()).thenReturn(read);
      when(() => doc.reference).thenReturn(ref);
      final result = _MockQuerySnapshot();
      when(() => result.docs).thenReturn([doc]);
      final query = _MockQuery();
      when(() => query.get()).thenAnswer((_) async => result);
      final col = _MockCollectionRef();
      when(
        () => col.where(any(), isEqualTo: any(named: 'isEqualTo')),
      ).thenReturn(query);
      return _mockedRepo(col);
    }

    test('a refused scrub re-reads from the server and builds on what it '
        'finds', () async {
      final read = week.nextRevision();
      final newer = read.nextRevision();
      server = newer.toFirestore();
      final repo = lineageRepo(read.toFirestore());

      final changed = await repo.removeRecipeFromAllPlans(
        userId: _alice,
        recipeId: _sharedRecipe,
      );

      expect(changed, 1);
      expect(updates, 2, reason: 'one refusal, one retry');
      expect(reads, [Source.server], reason: 'the cache holds the stale copy');
      expect(server['entries'], isEmpty);
      expect(server['baseRevId'], newer.revId);
    });

    test('a week that keeps changing fails the scrub after three attempts, '
        'and the refusal reaches the caller', () async {
      final read = week.nextRevision();
      server = read.nextRevision().toFirestore();
      final repo = lineageRepo(read.toFirestore());
      var n = 0;
      moveOnEachUpdate = () => server = {...server, 'revId': 'moved-${n++}'};

      await expectLater(
        repo.removeRecipeFromAllPlans(userId: _alice, recipeId: _sharedRecipe),
        throwsA(
          isA<FirebaseException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
      expect(updates, 3);
    });

    test('a retry that finds the recipe gone stops without writing', () async {
      final read = week.nextRevision();
      server = read.copyWith(entries: const []).nextRevision().toFirestore();
      final repo = lineageRepo(read.toFirestore());

      final changed = await repo.removeRecipeFromAllPlans(
        userId: _alice,
        recipeId: _sharedRecipe,
      );

      expect(changed, 0);
      expect(updates, 1);
    });
  });

  group('saveWithMealBoxTakes (BUT-2486 part 5)', () {
    final week = DateTime.utc(2026, 1, 12);
    const boxId = 'box1';

    MealBoxTake take(int? portions, {String key = '2026-01-14'}) => MealBoxTake(
      boxId: boxId,
      key: key,
      portions: portions,
      recipeId: 'r1',
      recipeTitle: 'Gryta',
      location: MealBoxLocation.freezer,
      storedOn: DateTime(2026, 1, 2),
    );

    DocumentReference<Map<String, dynamic>> boxDoc(
      FakeFirebaseFirestore firestore,
    ) => firestore
        .collection('users')
        .doc(_alice)
        .collection('meal_boxes')
        .doc(boxId);

    test('writes the week and the box with the take under its date', () async {
      final firestore = FakeFirebaseFirestore();
      final plan = _plan(userId: _alice, date: week);

      await _repo(firestore).saveWithMealBoxTakes(plan, [take(2)]);

      final weekDoc = await firestore
          .collection(FirestoreCollections.weeklyMenuPlans)
          .doc(plan.id)
          .get();
      expect(weekDoc.exists, isTrue);
      final box = await boxDoc(firestore).get();
      expect(box.exists, isTrue);
      expect(box.data()!['takes'], {'2026-01-14': 2});
      expect(box.data()!['recipeTitle'], 'Gryta');
      expect(box.data()!['location'], 'freezer');
      // A take never invents a count for a box it recreates.
      expect(box.data()!.containsKey('count'), isFalse);
    });

    test('a take does not overwrite the count or the other takes of an '
        'existing box', () async {
      final firestore = FakeFirebaseFirestore();
      await boxDoc(firestore).set({
        'recipeTitle': 'Gryta',
        'location': 'freezer',
        'storedOn': Timestamp.fromDate(DateTime(2026, 1, 2)),
        'count': 6,
        'takes': {'2026-01-13': 1},
      });

      await _repo(firestore).saveWithMealBoxTakes(
        _plan(userId: _alice, date: week),
        [take(2)],
      );

      final data = (await boxDoc(firestore).get()).data()!;
      expect(data['count'], 6);
      expect(data['takes'], {'2026-01-13': 1, '2026-01-14': 2});
    });

    test('a give-back removes only that key from an existing box', () async {
      final firestore = FakeFirebaseFirestore();
      await boxDoc(firestore).set({
        'recipeTitle': 'Gryta',
        'location': 'freezer',
        'storedOn': Timestamp.fromDate(DateTime(2026, 1, 2)),
        'count': 6,
        'takes': {'2026-01-13': 1, '2026-01-14': 2},
      });

      await _repo(firestore).saveWithMealBoxTakes(
        _plan(userId: _alice, date: week),
        [take(null)],
      );

      final data = (await boxDoc(firestore).get()).data()!;
      expect(data['takes'], {'2026-01-13': 1});
      expect(data['count'], 6);
    });

    test(
      'save writes no meal_boxes document, even for a lunch from a box',
      () async {
        final firestore = FakeFirebaseFirestore();
        final stockBox = MealBox(
          id: boxId,
          recipeTitle: 'Gryta',
          location: MealBoxLocation.freezer,
          storedOn: DateTime(2026, 1, 2),
          count: 3,
        );
        final plan = _plan(userId: _alice, date: week).copyWith(
          lunchboxes: {
            BoxSlots.lunch(DayOfWeek.wed): Lunchbox.fromStock(
              stockBox,
              portions: 2,
            ),
          },
        );
        expect(
          plan.lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]!.isFromStock,
          isTrue,
        );

        await _repo(firestore).save(plan);

        expect(
          (await firestore
                  .collection(FirestoreCollections.weeklyMenuPlans)
                  .doc(plan.id)
                  .get())
              .exists,
          isTrue,
        );
        final boxes = await firestore
            .collection('users')
            .doc(_alice)
            .collection('meal_boxes')
            .get();
        expect(boxes.docs, isEmpty);
      },
    );
  });
  group('fetchOwnUpcomingWeeks (hushållet del 5a-ii)', () {
    final w51 = DateTime(2026, 12, 14);
    final w52 = DateTime(2026, 12, 21);
    final w53 = DateTime(2026, 12, 28);
    final nextYearW01 = DateTime(2027, 1, 4);

    Future<FakeFirebaseFirestore> seeded() async {
      final firestore = FakeFirebaseFirestore();
      for (final date in [w51, w52, w53, nextYearW01]) {
        await _seed(
          firestore,
          _plan(userId: _alice, date: date, withSharedRecipe: true),
        );
      }
      await _seed(
        firestore,
        _plan(userId: _bob, date: w52, withSharedRecipe: true),
      );
      return firestore;
    }

    List<String> ids(List<WeeklyMenuPlan> plans) =>
        plans.map((p) => p.id).toList();

    test('returns only the person\'s own weeks from this week on, across '
        'the new year, oldest first', () async {
      final repo = _repo(await seeded());

      final weeks = await repo.fetchOwnUpcomingWeeks(
        userId: _alice,
        fromWeekStart: w52,
      );

      expect(ids(weeks), [
        '${_alice}_2026-W52',
        '${_alice}_2026-W53',
        '${_alice}_2027-W01',
      ]);
    });

    test(
      'limit is the number of weeks looked at, from the first one',
      () async {
        final repo = _repo(await seeded());

        final fromW51 = await repo.fetchOwnUpcomingWeeks(
          userId: _alice,
          fromWeekStart: w51,
          limit: 2,
        );
        final fromW52 = await repo.fetchOwnUpcomingWeeks(
          userId: _alice,
          fromWeekStart: w52,
          limit: 2,
        );

        expect(ids(fromW51), ['${_alice}_2026-W51', '${_alice}_2026-W52']);
        expect(ids(fromW52), ['${_alice}_2026-W52', '${_alice}_2026-W53']);
      },
    );

    test('a week that was never saved is skipped, the later ones still '
        'come', () async {
      final firestore = FakeFirebaseFirestore();
      for (final date in [w52, nextYearW01]) {
        await _seed(
          firestore,
          _plan(userId: _alice, date: date, withSharedRecipe: true),
        );
      }
      final repo = _repo(firestore);

      final weeks = await repo.fetchOwnUpcomingWeeks(
        userId: _alice,
        fromWeekStart: w52,
      );

      expect(ids(weeks), ['${_alice}_2026-W52', '${_alice}_2027-W01']);
    });

    test('leaves out a week with no dish', () async {
      final firestore = await seeded();
      await _seed(
        firestore,
        _plan(userId: _alice, date: DateTime(2027, 1, 11)),
      );
      final repo = _repo(firestore);

      final weeks = await repo.fetchOwnUpcomingWeeks(
        userId: _alice,
        fromWeekStart: w52,
      );

      expect(ids(weeks), isNot(contains('${_alice}_2027-W02')));
      expect(weeks, hasLength(3));
    });

    test('refuses to read another user\'s weeks', () async {
      final repo = _repo(await seeded());

      await expectLater(
        repo.fetchOwnUpcomingWeeks(userId: _bob, fromWeekStart: w52),
        throwsA(isA<PermissionDeniedException>()),
      );
    });
  });

  test('a plan can only be created for oneself', () async {
    final repo = _repo(FakeFirebaseFirestore());
    final date = DateTime(2026, 12, 14);

    expect(
      await repo.validateCreatePermission(
        _alice,
        _plan(userId: _alice, date: date),
      ),
      isTrue,
    );
    expect(
      await repo.validateCreatePermission(
        _alice,
        _plan(userId: _bob, date: date),
      ),
      isFalse,
    );
  });
}

FirebaseWeeklyMenuPlanRepository _mockedRepo(_MockCollectionRef col) {
  final firestore = _MockFirestore();
  when(
    () => firestore.collection(FirestoreCollections.weeklyMenuPlans),
  ).thenReturn(col);
  final mockAuth = FakeAuthRepository();
  mockAuth.setAuthState(
    user: FakeUser(uid: _alice),
    userId: _alice,
    isAuthenticated: true,
  );
  return FirebaseWeeklyMenuPlanRepository(
    firestore: firestore,
    authRepository: mockAuth,
  );
}

class _MockQuery extends Mock implements Query<Map<String, dynamic>> {}

class _MockQuerySnapshot extends Mock
    implements QuerySnapshot<Map<String, dynamic>> {}

class _MockQueryDocSnapshot extends Mock
    implements QueryDocumentSnapshot<Map<String, dynamic>> {}

class _MockFirestore extends Mock implements FirebaseFirestore {}

class _MockCollectionRef extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class _MockDocRef extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

class _MockSnapshot extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

/// Drives the base helper with the DEFAULT (no opt-in), so the contrast in the
/// test above is against real behaviour rather than a described one.
class _BareCacheFirstProbe extends BaseFirebaseRepository<Object> {
  _BareCacheFirstProbe(this._ref)
    : super(firestore: FakeFirebaseFirestore(), authRepository: _auth());

  final DocumentReference<Map<String, dynamic>> _ref;

  static FakeAuthRepository _auth() {
    final a = FakeAuthRepository();
    a.setAuthState(
      user: FakeUser(uid: _alice),
      userId: _alice,
      isAuthenticated: true,
    );
    return a;
  }

  Future<void> run() => getDocCacheFirst(_ref);

  @override
  String get collectionName => 'probe';
  @override
  Object fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) => Object();
  @override
  Map<String, dynamic> toFirestore(Object entity) => const {};
  @override
  String getId(Object entity) => 'x';
  @override
  Future<bool> validateCreatePermission(String u, Object e) async => true;
  @override
  Future<bool> validateReadPermission(String u, String r, Object? e) async =>
      true;
  @override
  Future<bool> validateUpdatePermission(String u, String r, Object e) async =>
      true;
  @override
  Future<bool> validateDeletePermission(String u, String r) async => true;
}
