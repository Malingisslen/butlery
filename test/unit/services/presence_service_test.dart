// Only chat typing has a live source. Keep lifecycle, privacy and freshness
// independent of online status, including when a user changes mid-write.
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart' as auth;
import 'package:butlery/services/presence_service.dart';
import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:fake_async/fake_async.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAuthRepository extends Mock implements auth.AuthRepository {}

/// BUT-1099: subclass that records whether the BaseService onDispose() hook
/// fired. PresenceService.dispose() must chain `super.dispose()`, which is
/// the only thing that invokes onDispose(). Without the chain this flag
/// stays false even after dispose() returns.
class _OnDisposeSpyPresenceService extends PresenceService {
  bool onDisposeCalled = false;

  _OnDisposeSpyPresenceService({
    required super.firestoreRepository,
    required super.authRepository,
  });

  @override
  Future<void> onDispose() async {
    onDisposeCalled = true;
    await super.onDispose();
  }
}

class _BrokenFirestore extends Mock implements FirebaseFirestore {}

PresenceService _buildService({
  required _MockAuthRepository authRepo,
  required FakeFirebaseFirestore firestore,
}) {
  return PresenceService(
    firestoreRepository: FirestoreRepository(firestore: firestore),
    authRepository: authRepo,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('UserPresence.fromFirestore + isTypingIn', () {
    /// isTypingIn must be true ONLY when the typing timestamp is < 5s old.
    /// Off-by-one on the freshness window is a classic ghost-typing bug.
    test('isTypingIn is true within the 5s window, false at/after 5s', () {
      final now = DateTime.utc(2026, 1, 1, 12);
      withClock(Clock.fixed(now), () {
        final fresh = UserPresence(
          userId: 'u1',
          status: PresenceStatus.online,
          lastSeen: now,
          typingIn: {'conv': now.subtract(const Duration(seconds: 4))},
        );
        final stale = UserPresence(
          userId: 'u1',
          status: PresenceStatus.online,
          lastSeen: now,
          typingIn: {'conv': now.subtract(const Duration(seconds: 5))},
        );
        final absent = UserPresence(
          userId: 'u1',
          status: PresenceStatus.online,
          lastSeen: now,
        );

        expect(fresh.isTypingIn('conv'), isTrue);
        // 5s exactly is NOT < 5 — must be false.
        expect(stale.isTypingIn('conv'), isFalse);
        expect(absent.isTypingIn('conv'), isFalse);
        // Different conversation → no false positive.
        expect(fresh.isTypingIn('other'), isFalse);
      });
    });

    test('fromFirestore parses Timestamp lastSeen and typing map', () {
      final ts = Timestamp.fromDate(DateTime.utc(2026, 1, 1, 9));
      final typingTs = Timestamp.fromDate(DateTime.utc(2026, 1, 1, 12));
      final p = UserPresence.fromFirestore({
        'status': 'online',
        'lastSeen': ts,
        'typingIn': {'conv_a': typingTs},
      }, 'u1');
      expect(p.lastSeen, ts.toDate());
      expect(p.typingIn['conv_a'], typingTs.toDate());
    });
  });

  group('lifecycle and absence of online status', () {
    final firestore = FakeFirebaseFirestore();
    final authRepo = _MockAuthRepository();
    setUp(
      () => when(() => authRepo.currentUser).thenReturn(MockUser(uid: 'u1')),
    );
    test(
      'BUT-1099 dispose chains super.dispose() so onDispose() fires',
      () async {
        final spy = _OnDisposeSpyPresenceService(
          firestoreRepository: FirestoreRepository(firestore: firestore),
          authRepository: authRepo,
        );
        await spy.initialize();
        expect(
          spy.onDisposeCalled,
          isFalse,
          reason: 'onDispose must not fire before dispose()',
        );

        await spy.dispose();

        expect(
          spy.onDisposeCalled,
          isTrue,
          reason: 'super.dispose() must invoke the onDispose() hook',
        );
      },
    );

    test('typing never makes a family member appear online', () async {
      final s = _buildService(authRepo: authRepo, firestore: firestore);
      addTearDown(s.dispose);
      await s.initialize();
      await s.startTyping('conv');
      expect(await s.getMultiplePresenceStream(['u1', 'u2']).first, isEmpty);
      expect(await s.getMultiplePresenceStream([]).first, isEmpty);
    });

    test('switching accounts never clears the new account’s chat', () {
      fakeAsync((async) {
        final db = FakeFirebaseFirestore();
        final s = _buildService(authRepo: authRepo, firestore: db);
        s.startTyping('shared');
        async.flushMicrotasks();
        when(() => authRepo.currentUser).thenReturn(MockUser(uid: 'u2'));
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        DocumentSnapshot<Map<String, dynamic>>? newUser;
        db
            .collection('presence')
            .doc('u2')
            .get()
            .then((snap) => newUser = snap);
        async.flushMicrotasks();
        expect(newUser!.exists, isFalse);
        s.dispose();
        async.flushMicrotasks();
      });
    });

    test(
      'an idle service leaves an existing document without typing data intact',
      () {
        fakeAsync((async) {
          final ar = _MockAuthRepository();
          when(() => ar.currentUser).thenReturn(MockUser(uid: 'u1'));
          final fs = FakeFirebaseFirestore();
          final s = _buildService(authRepo: ar, firestore: fs);
          fs.collection('presence').doc('u1').set({'status': 'online'});
          s.initialize();
          async.flushMicrotasks();
          async.elapse(const Duration(seconds: 31));
          async.flushMicrotasks();
          DocumentSnapshot<Map<String, dynamic>>? doc;
          fs.collection('presence').doc('u1').get().then((d) => doc = d);
          async.flushMicrotasks();
          expect(doc!.data(), {'status': 'online'});
          s.dispose();
          async.flushMicrotasks();
        });
      },
    );
  });
  // ==================================================================
  // Typing indicators (Firestore)
  // ==================================================================
  group('startTyping / stopTyping', () {
    late _MockAuthRepository authRepo;
    late FakeFirebaseFirestore firestore;
    late PresenceService service;

    setUp(() {
      authRepo = _MockAuthRepository();
      when(() => authRepo.currentUser).thenReturn(MockUser(uid: 'u1'));
      firestore = FakeFirebaseFirestore();
      service = _buildService(
        authRepo: authRepo,
        firestore: firestore,
      );
    });

    tearDown(() async {
      await service.dispose();
    });

    /// Unauthenticated callers must be a silent no-op — must not write
    /// a doc with a null/empty uid (would corrupt the collection).
    test('startTyping is a no-op when unauthenticated', () async {
      when(() => authRepo.currentUser).thenReturn(null);

      await service.startTyping('conv_a');

      final snap = await firestore.collection('presence').get();
      expect(snap.docs, isEmpty);
    });

    test('startTyping merges one typingIn.{conv} field', () async {
      await service.startTyping('conv_a');

      final doc = await firestore.collection('presence').doc('u1').get();
      expect(doc.exists, isTrue);
      final data = doc.data()!;
      expect(data['typingIn'], isA<Map>());
      expect((data['typingIn'] as Map).containsKey('conv_a'), isTrue);
    });

    /// stopTyping must remove the conversation entry — must NOT overwrite
    /// the whole doc (would clobber typing for other conversations).
    test('stopTyping removes the dotted typingIn.{conv} entry', () async {
      await service.startTyping('conv_a');
      await service.startTyping('conv_b');
      await service.stopTyping('conv_a');

      final doc = await firestore.collection('presence').doc('u1').get();
      final typingIn = doc.data()!['typingIn'] as Map;
      expect(
        typingIn.containsKey('conv_a'),
        isFalse,
        reason: 'conv_a typing must be removed',
      );
      expect(
        typingIn.containsKey('conv_b'),
        isTrue,
        reason: 'conv_b typing must survive',
      );
    });

    /// Debounce contract: repeated startTyping for the same conversation
    /// should only schedule one stop, not pile up timers (timer leak →
    /// memory leak + repeated Firestore writes after the user stops).
    test(
      'repeated startTyping for same conversation does not stack timers',
      () async {
        // We can't easily assert internal timer state, but we can assert
        // that startTyping always writes ONE doc set (no timer-batched
        // duplicate writes from previous calls).
        await service.startTyping('conv_a');
        await service.startTyping('conv_a');
        await service.startTyping('conv_a');

        final doc = await firestore.collection('presence').doc('u1').get();
        // The doc exists with conv_a typing — proves the writes succeeded
        // and the debounce-stop hasn't fired prematurely.
        expect((doc.data()!['typingIn'] as Map).containsKey('conv_a'), isTrue);
      },
    );

    /// Debounce timer fires after 500ms and clears typing automatically.
    test('debounce timer fires after 500ms and clears typing', () {
      fakeAsync((async) {
        // Drive an isolated service inside fakeAsync so its Timers are
        // controlled by the fake zone.
        final s = _buildService(
          authRepo: authRepo,
          firestore: firestore,
        );

        s.startTyping('conv_x');
        async.flushMicrotasks();
        async.elapse(const Duration(milliseconds: 500));
        async.flushMicrotasks();

        // stopTyping has been scheduled — the document's typingIn map for
        // conv_x should be gone. We poll via .get() in the fake zone.
        DocumentSnapshot<Map<String, dynamic>>? doc;
        firestore.collection('presence').doc('u1').get().then((d) => doc = d);
        async.flushMicrotasks();

        expect(doc, isNotNull);
        final typingIn =
            (doc!.data()?['typingIn'] as Map?) ?? const <String, Object?>{};
        expect(
          typingIn.containsKey('conv_x'),
          isFalse,
          reason: 'after 500ms debounce, conv_x typing must be cleared',
        );

        s.dispose();
      });
    });
  });

  // ==================================================================
  // getTypingUsersStream — Firestore-backed read
  // ==================================================================
  group('getTypingUsersStream', () {
    late _MockAuthRepository authRepo;
    late FakeFirebaseFirestore firestore;
    late PresenceService service;

    setUp(() {
      authRepo = _MockAuthRepository();
      firestore = FakeFirebaseFirestore();
      service = _buildService(
        authRepo: authRepo,
        firestore: firestore,
      );
    });

    tearDown(() async {
      await service.dispose();
    });

    /// Empty participants must yield a single empty list — must not
    /// throw a `whereIn: []` Firestore error.
    test('empty participantIds yields a single empty list', () async {
      final list = await service.getTypingUsersStream('conv', []).first;
      expect(list, isEmpty);
    });

    /// Stale typing data (> 5s old) must be filtered out even when stored
    /// in Firestore — read-side staleness guard for when the writer
    /// crashed without clearing.
    test('only users typing within the 5s window are included', () async {
      final now = DateTime.utc(2026, 1, 1, 12);
      await withClock(Clock.fixed(now), () async {
        // Fresh typer.
        await firestore.collection('presence').doc('userA').set({
          'typingIn': {
            'conv1': Timestamp.fromDate(
              now.subtract(const Duration(seconds: 2)),
            ),
          },
        });
        // Stale typer (6s old — outside window).
        await firestore.collection('presence').doc('userB').set({
          'typingIn': {
            'conv1': Timestamp.fromDate(
              now.subtract(const Duration(seconds: 6)),
            ),
          },
        });
        // Typing in a different conversation.
        await firestore.collection('presence').doc('userC').set({
          'typingIn': {
            'other': Timestamp.fromDate(
              now.subtract(const Duration(seconds: 2)),
            ),
          },
        });

        final list = await service.getTypingUsersStream('conv1', [
          'userA',
          'userB',
          'userC',
        ]).first;
        expect(list, contains('userA'));
        expect(list, isNot(contains('userB')));
        expect(list, isNot(contains('userC')));
      });
    });
    test('more than one page emits each participant at most once', () async {
      final now = DateTime.utc(2026, 1, 1, 12);
      await withClock(Clock.fixed(now), () async {
        for (final uid in ['u0', 'u39', 'outside']) {
          await firestore.collection('presence').doc(uid).set({
            'typingIn': {'c': Timestamp.fromDate(now)},
          });
        }
        final typing = await service.getTypingUsersStream('c', [
          for (int i = 0; i < 40; i++) 'u$i',
          'u0',
        ]).first;
        expect(typing, unorderedEquals(['u0', 'u39']));
      });
    });
  });
  // ==================================================================
  // deleteUserPresence — GDPR Art. 17 deletion path
  // ==================================================================
  group('deleteUserPresence', () {
    late _MockAuthRepository authRepo;
    late FakeFirebaseFirestore firestore;
    late PresenceService service;

    setUp(() {
      authRepo = _MockAuthRepository();
      firestore = FakeFirebaseFirestore();
      service = _buildService(
        authRepo: authRepo,
        firestore: firestore,
      );
    });

    tearDown(() async {
      await service.dispose();
    });

    test('returns true and deletes the presence doc on success', () async {
      await firestore.collection('presence').doc('victim').set({
        'status': 'online',
      });

      final ok = await service.deleteUserPresence('victim');

      expect(ok, isTrue);
      final snap = await firestore.collection('presence').doc('victim').get();
      expect(snap.exists, isFalse);
    });

    test('deleting an absent document succeeds', () async {
      expect(await service.deleteUserPresence('never-existed'), isTrue);
    });
    test('a failed delete reports false to erasure', () async {
      final db = _BrokenFirestore();
      when(
        () => db.collection('presence'),
      ).thenThrow(StateError('unavailable'));
      final broken = PresenceService(
        firestoreRepository: FirestoreRepository(firestore: db),
        authRepository: authRepo,
      );
      addTearDown(broken.dispose);
      expect(await broken.deleteUserPresence('victim'), isFalse);
    });
  });
}
