/// Unit tests for the cook record's write and its Ångra on
/// [FirebaseCookEventRepository]: `logCookEvent` hands back the event it
/// wrote, and `undoCookEvent` deletes that event and lowers the recipe's
/// count, restores `lastCookedAt` only while the recipe still
/// shows the undone cook, and writes nothing for an event already gone or one
/// that belongs to another recipe.
///
/// fake_cloud_firestore checks no security rules; what the server accepts is
/// pinned by the emulator suite (functions/src/__tests__/firestore-rules.test.ts).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_cook_event_repository.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

const _alice = 'user-alice';
const _recipeId = 'recipe-1';

class _MockAuditRepository extends Mock implements FirebaseAuditRepository {}

FakeAuthRepository _auth(String? uid) {
  final auth = FakeAuthRepository();
  auth.setAuthState(
    user: uid == null ? null : FakeUser(uid: uid),
    userId: uid,
    isAuthenticated: uid != null,
  );
  return auth;
}

FirebaseCookEventRepository _repo(
  FakeFirebaseFirestore firestore, {
  String? uid = _alice,
  FirebaseAuditRepository? audit,
}) {
  final auth = _auth(uid);
  return FirebaseCookEventRepository(
    firestore: firestore,
    authRepository: auth,
    auditRepository: audit,
    recipeRepository: FirebaseRecipeRepository(
      firestore: firestore,
      authRepository: auth,
    ),
  );
}

DocumentReference<Map<String, dynamic>> _recipeDoc(
  FakeFirebaseFirestore firestore, [
  String recipeId = _recipeId,
]) => firestore
    .collection('users')
    .doc(_alice)
    .collection('recipes')
    .doc(recipeId);

DocumentReference<Map<String, dynamic>> _eventDoc(
  FakeFirebaseFirestore firestore,
  String eventId,
) => firestore
    .collection('recipe_cook_events')
    .doc(_alice)
    .collection('events')
    .doc(eventId);

Future<void> _seedRecipe(
  FakeFirebaseFirestore firestore, {
  String recipeId = _recipeId,
  int? cookCount = 3,
  DateTime? lastCookedAt,
}) => _recipeDoc(firestore, recipeId).set({
  'core': {
    'title': 'Köttbullar',
    'cookCount': ?cookCount,
    if (lastCookedAt != null) 'lastCookedAt': Timestamp.fromDate(lastCookedAt),
  },
});

Future<Map<String, dynamic>> _core(FakeFirebaseFirestore firestore) async =>
    ((await _recipeDoc(firestore).get()).data()!['core'] as Map)
        .cast<String, dynamic>();

void main() {
  final yesterday = DateTime(2026, 12, 8, 19);
  final cookedAt = DateTime(2026, 12, 9, 18, 30);

  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
  });

  group('logCookEvent', () {
    test('returns a receipt naming the event it wrote', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedRecipe(firestore);
      final repo = _repo(firestore);

      final receipt = await repo.logCookEvent(_recipeId, cookedAt);

      expect(receipt, isNotNull);
      expect(receipt!.recipeId, _recipeId);
      expect(receipt.cookedAt, cookedAt);
      expect(
        (await _eventDoc(firestore, receipt.eventId).get()).exists,
        isTrue,
      );
      expect(repo.lastLoggedEventId, receipt.eventId);
      expect((await _core(firestore))['cookCount'], 4);
    });

    test('a recipe another member owns gets its event alone, and Ångra takes '
        'that away', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      final receipt = await repo.logCookEvent(
        _recipeId,
        cookedAt,
        ownsRecipe: false,
      );

      expect(receipt, isNotNull);
      final event = _eventDoc(firestore, receipt!.eventId);
      expect((await event.get()).data()?['recipeId'], _recipeId);
      expect((await _recipeDoc(firestore).get()).exists, isFalse);

      expect(
        await repo.undoCookEvent(receipt.eventId, _recipeId),
        CookUndoOutcome.undone,
      );
      expect((await event.get()).exists, isFalse);
    });

    test('returns null when nobody is signed in', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedRecipe(firestore);

      expect(
        await _repo(firestore, uid: null).logCookEvent(_recipeId, cookedAt),
        isNull,
      );
    });
  });

  group('undoCookEvent', () {
    test('deletes the event, lowers the count, restores the previous time '
        'and names the event', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedRecipe(firestore, lastCookedAt: yesterday);
      final repo = _repo(firestore);
      final receipt = (await repo.logCookEvent(_recipeId, cookedAt))!;

      final outcome = await repo.undoCookEvent(
        receipt.eventId,
        _recipeId,
        previousLastCookedAt: yesterday,
      );

      expect(outcome, CookUndoOutcome.undone);
      expect(
        (await _eventDoc(firestore, receipt.eventId).get()).exists,
        isFalse,
      );
      final core = await _core(firestore);
      expect(core['cookCount'], 3);
      expect((core['lastCookedAt'] as Timestamp).toDate(), yesterday);
      expect(core['undoneCookEventId'], receipt.eventId);
      expect(repo.lastLoggedEventId, isNull);
    });

    test(
      'removes lastCookedAt when the recipe had none before the cook',
      () async {
        final firestore = FakeFirebaseFirestore();
        await _seedRecipe(firestore, cookCount: 0);
        final repo = _repo(firestore);
        final receipt = (await repo.logCookEvent(_recipeId, cookedAt))!;
        // Premise: the cook set the time.
        expect((await _core(firestore)).containsKey('lastCookedAt'), isTrue);

        await repo.undoCookEvent(receipt.eventId, _recipeId);

        final core = await _core(firestore);
        expect(core['cookCount'], 0);
        expect(core.containsKey('lastCookedAt'), isFalse);
      },
    );

    test('keeps lastCookedAt when a later cook has moved it since', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedRecipe(firestore, lastCookedAt: yesterday);
      final repo = _repo(firestore);
      final receipt = (await repo.logCookEvent(_recipeId, cookedAt))!;
      final later = cookedAt.add(const Duration(hours: 1));
      await _recipeDoc(
        firestore,
      ).update({'core.lastCookedAt': Timestamp.fromDate(later)});

      await repo.undoCookEvent(
        receipt.eventId,
        _recipeId,
        previousLastCookedAt: yesterday,
      );

      final core = await _core(firestore);
      expect(core['cookCount'], 3);
      expect((core['lastCookedAt'] as Timestamp).toDate(), later);
    });

    test('a second undo of the same event writes nothing', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedRecipe(firestore, lastCookedAt: yesterday);
      final repo = _repo(firestore);
      final receipt = (await repo.logCookEvent(_recipeId, cookedAt))!;

      final first = await repo.undoCookEvent(receipt.eventId, _recipeId);
      final second = await repo.undoCookEvent(receipt.eventId, _recipeId);

      expect(first, CookUndoOutcome.undone);
      expect(second, CookUndoOutcome.alreadyGone);
      expect((await _core(firestore))['cookCount'], 3);
    });

    test('an event that never existed writes nothing', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedRecipe(firestore);

      final outcome = await _repo(
        firestore,
      ).undoCookEvent('missing-event', _recipeId);

      expect(outcome, CookUndoOutcome.alreadyGone);
      expect((await _core(firestore))['cookCount'], 3);
    });

    test('an event of another recipe is refused, audit-logged, and nothing '
        'is written', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedRecipe(firestore);
      await _seedRecipe(firestore, recipeId: 'recipe-2');
      final audit = _MockAuditRepository();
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
      final repo = _repo(firestore, audit: audit);
      final receipt = (await repo.logCookEvent('recipe-2', cookedAt))!;

      final outcome = await repo.undoCookEvent(receipt.eventId, _recipeId);

      expect(outcome, CookUndoOutcome.denied);
      expect(
        (await _eventDoc(firestore, receipt.eventId).get()).exists,
        isTrue,
      );
      expect((await _core(firestore))['cookCount'], 3);
      verify(
        () => audit.logPermissionCheck(
          userId: _alice,
          operation: 'undoCookEvent',
          resourceType: any(named: 'resourceType'),
          resourceId: receipt.eventId,
          granted: false,
          metadata: any(named: 'metadata'),
        ),
      ).called(1);
    });

    test('a recipe at 0 loses the event but keeps its count', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedRecipe(firestore, cookCount: 0, lastCookedAt: yesterday);
      final repo = _repo(firestore);
      final eventRef = _eventDoc(firestore, 'ev-zero');
      await eventRef.set({
        'recipeId': _recipeId,
        'cookedAt': Timestamp.fromDate(cookedAt),
      });

      final outcome = await repo.undoCookEvent('ev-zero', _recipeId);

      expect(outcome, CookUndoOutcome.undone);
      expect((await eventRef.get()).exists, isFalse);
      final core = await _core(firestore);
      expect(core['cookCount'], 0);
      expect(core.containsKey('undoneCookEventId'), isFalse);
    });

    test('fails without writing when nobody is signed in', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedRecipe(firestore);
      final eventRef = _eventDoc(firestore, 'ev-1');
      await eventRef.set({
        'recipeId': _recipeId,
        'cookedAt': Timestamp.fromDate(cookedAt),
      });

      final outcome = await _repo(
        firestore,
        uid: null,
      ).undoCookEvent('ev-1', _recipeId);

      expect(outcome, CookUndoOutcome.failed);
      expect((await eventRef.get()).exists, isTrue);
    });
  });

  group('undoCookEvent without ids', () {
    test('an empty event id or recipe id is a failed undo', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedRecipe(firestore);
      await _eventDoc(firestore, 'ev-1').set({'recipeId': _recipeId});
      final repo = _repo(firestore);

      expect(
        await repo.undoCookEvent('', _recipeId),
        CookUndoOutcome.failed,
      );
      expect(await repo.undoCookEvent('ev-1', ''), CookUndoOutcome.failed);
      expect((await _eventDoc(firestore, 'ev-1').get()).exists, isTrue);
      expect((await _core(firestore))['cookCount'], 3);
    });
  });
}
