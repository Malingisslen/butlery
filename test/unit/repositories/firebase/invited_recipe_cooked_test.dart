/// BUT-2660: a cook of a recipe the user is invited to, its Ångra and the week
/// review count on the user's own part of their copy. The event names the
/// owner's recipe id, and neither the owner's content nor the user's own
/// recipes are written. What the server accepts is pinned on the emulator by
/// recipe-invitations-rules.test.ts.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/repositories/firebase/firebase_cook_event_repository.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/repositories/firebase/firebase_week_review_repository.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

class _RecipeRepository extends Mock implements FirebaseRecipeRepository {}

class _Firestore extends Mock implements FirebaseFirestore {}

class _Batch extends Mock implements WriteBatch {}

const _copyId = 'anna_r1';
const _copyPath = 'users/me/invited_recipes/$_copyId';
const _week = WeekReviewTarget(
  householdId: null,
  ownerId: 'me',
  weekKey: '2026-W51',
  storedRevId: 'rev0',
);

void main() {
  final before = DateTime(2026, 12, 8, 19);
  final cookedAt = DateTime(2026, 12, 15, 18);

  late FakeFirebaseFirestore store;
  late _RecipeRepository recipes;
  late FakeAuthRepository auth;

  setUpAll(() {
    registerFallbackValue(FakeFirebaseFirestore().doc('a/b'));
    registerFallbackValue(<String, dynamic>{});
  });

  setUp(() async {
    store = FakeFirebaseFirestore();
    // Unstubbed: any question to it throws.
    recipes = _RecipeRepository();
    auth = FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: 'me'),
        userId: 'me',
        isAuthenticated: true,
      );
    await store.doc(_copyPath).set({
      'ownerId': 'anna',
      'recipeId': 'r1',
      'state': 'active',
      'core': {'title': 'Lasagne', 'cookCount': 40},
      'mine': {
        'isFavorite': true,
        'personalTagIds': <String>[],
        'personalTags': <Object>[],
        'cookCount': 2,
        'lastCookedAt': Timestamp.fromDate(before),
      },
    });
    await store.doc('weekly_menu_plans/me_2026-W51').set({'revId': 'rev0'});
  });

  FirebaseCookEventRepository cooks([FirebaseFirestore? firestore]) =>
      FirebaseCookEventRepository(
        firestore: firestore ?? store,
        authRepository: auth,
        recipeRepository: recipes,
      );

  FirebaseWeekReviewRepository review() =>
      FirebaseWeekReviewRepository(firestore: store, authRepository: auth);

  Future<(int, DateTime?)> mine() async {
    final copy = (await store.doc(_copyPath).get()).data()!;
    expect(copy['core'], {'title': 'Lasagne', 'cookCount': 40});
    final mine = copy['mine'] as Map;
    expect(mine.keys, hasLength(5));
    expect(mine['isFavorite'], isTrue);
    return (
      mine['cookCount'] as int,
      (mine['lastCookedAt'] as Timestamp?)?.toDate(),
    );
  }

  Future<List<Object?>> events() async => [
    for (final doc
        in (await store.collection('recipe_cook_events/me/events').get()).docs)
      doc.data()['recipeId'],
  ];

  tearDown(() async {
    verifyZeroInteractions(recipes);
    expect((await store.collection('users/me/recipes').get()).docs, isEmpty);
  });

  group('"Lagat idag"', () {
    test('raises the user\'s count and logs the owner\'s recipe id', () async {
      final receipt = await cooks().logCookEvent(
        'r1',
        cookedAt,
        invitedCopyId: _copyId,
      );

      expect(receipt?.recipeId, 'r1');
      expect(await mine(), (3, cookedAt));
      expect(await events(), ['r1']);
    });

    test('Ångra takes both back and restores the date', () async {
      for (final previous in [before, null]) {
        final receipt = await cooks().logCookEvent(
          'r1',
          cookedAt,
          invitedCopyId: _copyId,
        );
        final outcome = await cooks().undoCookEvent(
          receipt!.eventId,
          'r1',
          previousLastCookedAt: previous,
          invitedCopyId: _copyId,
        );

        expect(outcome, CookUndoOutcome.undone);
        expect(await mine(), (2, previous));
        expect(await events(), isEmpty);
      }
    });

    test('Ångra leaves the date a later cook has set', () async {
      final first = await cooks().logCookEvent(
        'r1',
        cookedAt,
        invitedCopyId: _copyId,
      );
      final later = cookedAt.add(const Duration(days: 1));
      await cooks().logCookEvent('r1', later, invitedCopyId: _copyId);

      await cooks().undoCookEvent(
        first!.eventId,
        'r1',
        previousLastCookedAt: before,
        invitedCopyId: _copyId,
      );
      expect(await mine(), (3, later));
    });

    test('Ångra after the invitation ended takes the event alone', () async {
      final receipt = await cooks().logCookEvent(
        'r1',
        cookedAt,
        invitedCopyId: _copyId,
      );
      await store.doc(_copyPath).delete();

      expect(
        await cooks().undoCookEvent(
          receipt!.eventId,
          'r1',
          invitedCopyId: _copyId,
        ),
        CookUndoOutcome.undone,
      );
      expect(await events(), isEmpty);
    });

    // The fake store applies a batch write by write, so that both go in one
    // batch is what can be shown here; the server then takes both or neither.
    test('event and count are one batch, and a refused one is no '
        'cook', () async {
      final firestore = _Firestore();
      final batch = _Batch();
      final written = <String>[];
      when(() => firestore.collection(any())).thenAnswer(
        (call) => store.collection(call.positionalArguments.single as String),
      );
      when(firestore.batch).thenReturn(batch);
      when(
        () => batch.set<Map<String, dynamic>>(any(), any()),
      ).thenAnswer((call) => written.add(_path(call)));
      when(
        () => batch.update<Map<String, Object?>>(any(), any()),
      ).thenAnswer((call) => written.add(_path(call)));
      when(batch.commit).thenAnswer(
        (_) => Future.error(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          ),
        ),
      );

      final receipt = await cooks(firestore).logCookEvent(
        'r1',
        cookedAt,
        invitedCopyId: _copyId,
      );

      expect(receipt, isNull);
      expect(written, [
        startsWith('recipe_cook_events/me/events/'),
        _copyPath,
      ]);
      verify(batch.commit).called(1);
    });
  });

  group('"Hur gick veckan"', () {
    Future<void> settle({DateTime? previous}) => review().settle(
      userId: 'me',
      week: _week,
      auto: false,
      pantryHouseholdId: null,
      takes: const [],
      cooks: [
        WeekReviewCook(
          eventId: 'e1',
          recipeId: 'r1',
          cookedAt: cookedAt,
          bumpsRecipe: true,
          previousLastCookedAt: previous,
          invitedCopyId: _copyId,
        ),
      ],
      onLateRefusal: (_) {},
    );

    Future<void> undo() => review().undo(
      userId: 'me',
      week: _week,
      pantryHouseholdId: null,
      takes: const [],
      eventIds: const ['e1'],
      unbumps: [
        WeekReviewUnbump(
          recipeId: 'r1',
          eventId: 'e1',
          lastCookedAt: before,
          invitedCopyId: _copyId,
        ),
      ],
    );

    Future<bool> undone() async {
      final week = await store.doc('weekly_menu_plans/me_2026-W51').get();
      return (week.data()!['review'] as Map)['undone'] == true;
    }

    test('counts on the copy, and Ångra puts it back', () async {
      await settle(previous: before);
      expect(await mine(), (3, cookedAt));
      expect(await events(), ['r1']);

      await undo();
      expect(await mine(), (2, before));
      expect(await events(), isEmpty);
      expect(await undone(), isTrue);
    });

    test('leaves a later date alone', () async {
      await settle(previous: cookedAt.add(const Duration(days: 1)));
      expect(await mine(), (3, before));
    });

    test('Ångra goes through when the copy is gone', () async {
      await settle(previous: before);
      await store.doc(_copyPath).delete();

      await undo();
      expect(await events(), isEmpty);
      expect(await undone(), isTrue);
    });
  });
}

String _path(Invocation call) =>
    (call.positionalArguments.first as DocumentReference).path;
