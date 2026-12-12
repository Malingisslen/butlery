/// Unit tests for FirebaseBlockRepository.
///
/// Tests permission validation, block CRUD operations, and edge cases
/// for the user blocking system using composite-key documents.
library;

// `Query` and `CollectionReference` are sealed in cloud_firestore, and the
// group below has to mock them to see which `GetOptions` reach `get()` —
// `fake_cloud_firestore` ignores the option entirely, so there is nothing to
// observe through it. Same exemption several suites under `test/` already take.
// ignore_for_file: subtype_of_sealed_class

import 'package:flutter_test/flutter_test.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/repositories/firebase/firebase_block_repository.dart';
import 'package:butlery/models/block_record.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';

import '../../test_support/base_unit_test.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';

void main() {
  group('FirebaseBlockRepository', () {
    late FirebaseBlockRepository repository;
    late FakeFirebaseFirestore fakeFirestore;
    late FakeAuthRepository mockAuthRepo;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
    });

    setUp(() {
      fakeFirestore = FakeFirebaseFirestore();
      mockAuthRepo = FakeAuthRepository();
      mockAuthRepo.setAuthState(
        user: FakeUser(uid: 'user-123'),
        userId: 'user-123',
        isAuthenticated: true,
      );
      repository = FirebaseBlockRepository(
        firestore: fakeFirestore,
        authRepository: mockAuthRepo,
      );
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    group('Permission Validation', () {
      test(
        'should grant create permission when blockerId matches userId',
        () async {
          // Arrange
          final record = BlockRecord.create(
            blockerId: 'user-123',
            blockedId: 'target-456',
          );

          // Act
          final result = await repository.validateCreatePermission(
            'user-123',
            record,
          );

          // Assert
          expect(result, isTrue);
        },
      );

      test(
        'should reject create permission when blockerId does not match userId',
        () async {
          // Arrange
          final record = BlockRecord.create(
            blockerId: 'other-user',
            blockedId: 'target-456',
          );

          // Act
          final result = await repository.validateCreatePermission(
            'user-123',
            record,
          );

          // Assert
          expect(result, isFalse);
        },
      );

      test('should always return false for update permission', () async {
        // Arrange
        final record = BlockRecord.create(
          blockerId: 'user-123',
          blockedId: 'target-456',
        );

        // Act
        final result = await repository.validateUpdatePermission(
          'user-123',
          record.id,
          record,
        );

        // Assert
        expect(result, isFalse);
      });

      test(
        'should grant delete permission when blockerId matches in composite ID',
        () async {
          // Arrange
          final compositeId = BlockRecord.compositeId('user-123', 'target-456');

          // Act
          final result = await repository.validateDeletePermission(
            'user-123',
            compositeId,
          );

          // Assert
          expect(result, isTrue);
        },
      );

      test(
        'should reject delete permission when blockerId does not match in composite ID',
        () async {
          // Arrange
          final compositeId = BlockRecord.compositeId(
            'other-user',
            'target-456',
          );

          // Act
          final result = await repository.validateDeletePermission(
            'user-123',
            compositeId,
          );

          // Assert
          expect(result, isFalse);
        },
      );
    });

    group('Block CRUD Operations', () {
      test(
        'should create doc with composite ID when blocking a user',
        () async {
          // Act
          await repository.blockUser('target-456');

          // Assert
          final expectedId = BlockRecord.compositeId('user-123', 'target-456');
          final doc = await fakeFirestore
              .collection('blocks')
              .doc(expectedId)
              .get();
          expect(doc.exists, isTrue);
        },
      );

      test('should store correct fields when blocking a user', () async {
        // Act
        await repository.blockUser('target-456');

        // Assert
        final expectedId = BlockRecord.compositeId('user-123', 'target-456');
        final doc = await fakeFirestore
            .collection('blocks')
            .doc(expectedId)
            .get();
        final data = doc.data()!;

        expect(data['blockerId'], equals('user-123'));
        expect(data['blockedId'], equals('target-456'));
        expect(data['blockedAt'], isNotNull);
      });

      test('should delete the block doc when unblocking a user', () async {
        // Arrange
        await repository.blockUser('target-456');
        final expectedId = BlockRecord.compositeId('user-123', 'target-456');

        // Verify block exists
        var doc = await fakeFirestore
            .collection('blocks')
            .doc(expectedId)
            .get();
        expect(doc.exists, isTrue);

        // Act
        await repository.unblockUser('target-456');

        // Assert
        doc = await fakeFirestore.collection('blocks').doc(expectedId).get();
        expect(doc.exists, isFalse);
      });

      test(
        'should return true for blocked user and false for unblocked',
        () async {
          // Arrange
          await repository.blockUser('target-456');

          // Act & Assert
          expect(await repository.isBlocked('target-456'), isTrue);
          expect(await repository.isBlocked('other-user'), isFalse);
        },
      );

      test(
        'should return true for isBlockedBy when reverse block exists',
        () async {
          // Arrange - create a block record where target blocks current user
          final reverseId = BlockRecord.compositeId('target-456', 'user-123');
          await fakeFirestore.collection('blocks').doc(reverseId).set({
            'blockerId': 'target-456',
            'blockedId': 'user-123',
            'blockedAt': DateTime.now().toIso8601String(),
          });

          // Act & Assert
          expect(await repository.isBlockedBy('target-456'), isTrue);
          expect(await repository.isBlockedBy('other-user'), isFalse);
        },
      );

      test('should return correct set of blocked user IDs', () async {
        // Arrange
        await repository.blockUser('target-1');
        await repository.blockUser('target-2');
        await repository.blockUser('target-3');

        // Act
        final blockedIds = await repository.getBlockedUserIds();

        // Assert
        expect(blockedIds, equals({'target-1', 'target-2', 'target-3'}));
      });
    });

    group('getBlockedAtByUserId', () {
      test(
        'keeps only MY rows with a readable time, keyed by blocked uid',
        () async {
          final blocks = fakeFirestore.collection('blocks');
          final readable = DateTime.utc(2026, 2, 3, 4, 5, 6);
          await blocks.doc('user-123_target-1').set({
            'blockerId': 'user-123',
            'blockedId': 'target-1',
            'blockedAt': Timestamp.fromDate(readable),
          });
          await blocks.doc('user-123_target-2').set({
            'blockerId': 'user-123',
            'blockedId': 'target-2',
            // A map whose `seconds` is not an int makes the date parse throw;
            // a MISSING blockedAt would not, it defaults to the current time.
            'blockedAt': {'seconds': 'not-a-number'},
          });
          await blocks.doc('someone-else_target-3').set({
            'blockerId': 'someone-else',
            'blockedId': 'target-3',
            'blockedAt': Timestamp.fromDate(DateTime.utc(2026, 1, 1)),
          });

          final result = await repository.getBlockedAtByUserId();

          expect(result.keys, ['target-1']);
          expect(result['target-1']!.toUtc(), readable);
        },
      );
    });

    // BUT-2022: a second block of somebody already blocked.
    // `set()` on an existing document is evaluated as an UPDATE, and
    // `firestore.rules` makes a block immutable — so that retry comes back
    // permission-denied. `fake_cloud_firestore` enforces no rules, which is
    // exactly why this group uses a mocked collection: the behaviour under
    // test is what happens WHEN the server refuses.
    group('re-blocking someone already blocked (BUT-2022)', () {
      late _MockFirestore firestore;
      late _MockCollection collectionRef;
      late _MockDocRef docRef;
      late FirebaseBlockRepository mockedRepo;

      setUpAll(() {
        registerFallbackValue(<String, dynamic>{});
        registerFallbackValue(const GetOptions());
      });

      setUp(() {
        firestore = _MockFirestore();
        collectionRef = _MockCollection();
        docRef = _MockDocRef();

        when(() => firestore.collection(any())).thenReturn(collectionRef);
        when(() => collectionRef.doc(any())).thenReturn(docRef);
        when(() => docRef.set(any())).thenThrow(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          ),
        );

        mockedRepo = FirebaseBlockRepository(
          firestore: firestore,
          authRepository: mockAuthRepo,
        );
      });

      void stubExistingRow({required bool exists, String? blockerId}) {
        final snap = _MockDocSnapshot();
        when(() => snap.exists).thenReturn(exists);
        when(() => snap.data()).thenReturn(
          blockerId == null
              ? null
              : {'blockerId': blockerId, 'blockedId': 'target-456'},
        );
        when(() => docRef.get(any())).thenAnswer((_) async => snap);
      }

      test(
        'a denial over MY existing block row is treated as success',
        () async {
          stubExistingRow(exists: true, blockerId: 'user-123');
          await expectLater(mockedRepo.blockUser('target-456'), completes);

          // From the SERVER, not the cache. This read decides whether the
          // user is told they are protected, and a cached row is not
          // evidence that the server holds one (the BUT-1922 distinction the
          // other reads in this file already make). `any()` above matches
          // either, so without this the option is unpinned.
          verify(
            () => docRef.get(
              const GetOptions(source: Source.server),
            ),
          ).called(1);
        },
      );

      test('a denial over a row SOMEBODY ELSE placed still throws', () async {
        // The document id is derived from my own uid, so this should not
        // arise — but answering "already blocked" from a row I did not place
        // would report a protection I do not have.
        stubExistingRow(exists: true, blockerId: 'somebody-else');
        await expectLater(
          mockedRepo.blockUser('target-456'),
          throwsA(isA<FirebaseException>()),
        );
      });

      test('a NON-denial error does not trigger the confirming read', () async {
        // The doc says the ordinary block costs one write and no read. This
        // is what holds the `e.code == 'permission-denied'` conjunct: drop it
        // and every failed write pays a server read before rethrowing.
        when(() => docRef.set(any())).thenThrow(
          FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
        );

        await expectLater(
          mockedRepo.blockUser('target-456'),
          throwsA(isA<FirebaseException>()),
        );
        verifyNever(() => docRef.get(any()));
      });

      test('a denial with NO existing row still throws', () async {
        stubExistingRow(exists: false);
        await expectLater(
          mockedRepo.blockUser('target-456'),
          throwsA(isA<FirebaseException>()),
        );
      });

      test('a denial whose confirming read ALSO fails still throws', () async {
        // Fails closed: unable to confirm is not the same as confirmed.
        when(() => docRef.get(any())).thenThrow(Exception('offline'));
        await expectLater(
          mockedRepo.blockUser('target-456'),
          throwsA(isA<FirebaseException>()),
        );
      });
    });

    group('Edge Cases', () {
      test(
        'should throw AuthenticationException when blocking while unauthenticated',
        () async {
          // Arrange
          mockAuthRepo.setAuthState(
            user: null,
            userId: null,
            isAuthenticated: false,
          );

          // Act & Assert
          expect(
            () => repository.blockUser('target-456'),
            throwsA(isA<AuthenticationException>()),
          );
        },
      );

      // BUT-1917: `deleteAllBlocksForUser` and its two tests are GONE. Why the
      // method could not have worked is stated on the tombstone in
      // `firebase_block_repository.dart` — repeating the argument here would be
      // another copy of one explanation, free to drift apart.
      //
      // What belongs here is the trap rather than an accident:
      // `fake_cloud_firestore` enforces no rules, so a client-side erasure of
      // other people's documents will always pass there — and it is not
      // something a client may do.

      test(
        'should return empty set stream when unauthenticated for watchBlockedUserIds',
        () async {
          // Arrange
          mockAuthRepo.setAuthState(
            user: null,
            userId: null,
            isAuthenticated: false,
          );

          // Act
          final stream = repository.watchBlockedUserIds();

          // Assert
          expect(stream, emits(isEmpty));
        },
      );
    });

    // BUT-1922. `fake_cloud_firestore` IGNORES `GetOptions(source:)` (recorded
    // in the testing digest), so no fake-backed test can tell the decision
    // path's server read from an ordinary one — both answer the same way and
    // neither throws. Without this the `const GetOptions(source: Source.server)`
    // could be dropped and every suite would stay green while the offline hole
    // it closes reopens: a plain `get()` answers from the local cache with no
    // error, so a block made on the user's OTHER device stops reaching
    // `closePoll` and the ballot it should have removed decides the week.
    //
    // What survives the fake is WHICH OPTIONS ARE HANDED TO `get`, so the query
    // is driven through mocks that record them.
    group('read sources are part of the contract', () {
      late _MockFirestore firestore;
      late _MockCollection collectionRef;
      late _MockQuery query;
      late _MockQuerySnapshot snapshot;
      late FirebaseBlockRepository repo;

      setUpAll(() {
        registerFallbackValue(const GetOptions());
      });

      setUp(() {
        firestore = _MockFirestore();
        collectionRef = _MockCollection();
        query = _MockQuery();
        snapshot = _MockQuerySnapshot();

        when(() => firestore.collection(any())).thenReturn(collectionRef);
        when(
          () => collectionRef.where(any(), isEqualTo: any(named: 'isEqualTo')),
        ).thenReturn(query);
        // BUT-1917: the incoming readers are bounded, so `where(...)` is
        // followed by `.limit(...)`. Returning the same query keeps the chain
        // one recording object rather than two.
        when(() => query.limit(any())).thenReturn(query);
        when(() => snapshot.docs).thenReturn([]);
        when(() => query.get(any())).thenAnswer((_) async => snapshot);
        when(() => query.get()).thenAnswer((_) async => snapshot);

        repo = FirebaseBlockRepository(
          firestore: firestore,
          authRepository: mockAuthRepo,
        );
      });

      test('the DECISION read demands the server', () async {
        await repo.getBlockedUserIdsFromServer();

        final options = verify(
          () => query.get(captureAny()),
        ).captured.cast<GetOptions?>();
        expect(options, hasLength(1));
        expect(
          options.single?.source,
          Source.server,
          reason:
              'a cache-served answer here is indistinguishable from a current '
              'one, which is the whole defect BUT-1922 closes',
        );
      });

      // ── BUT-1917: the INCOMING readers, same contract ──────────────────
      //
      // The outgoing pair above is pinned; without these the incoming twins
      // were not, and these mutants were green across the whole repo: dropping
      // `Source.server` from the incoming decision read (the BUT-1922 defect,
      // re-entering through the direction this ticket added), swapping the
      // query field, and swapping the mapper — a wrong-path Firestore read
      // "matches zero" and no analyzer sees it.

      test('the INCOMING decision read demands the server', () async {
        await repo.getBlockedByUserIdsFromServer();

        final options = verify(
          () => query.get(captureAny()),
        ).captured.cast<GetOptions?>();
        expect(options, hasLength(1));
        expect(
          options.single?.source,
          Source.server,
          reason:
              'offline this must throw so `closePoll` refuses, exactly as the '
              'outgoing twin does',
        );
      });

      test('the INCOMING display read does NOT demand the server', () async {
        await repo.getBlockedByUserIds();

        final options = verify(
          () => query.get(captureAny()),
        ).captured.cast<GetOptions?>();
        expect(options.single?.source, isNot(Source.server));
      });

      test('the INCOMING readers are BOUNDED at the server cap', () async {
        // Without this, deleting `.limit(maxIncomingBlocks)` from all three
        // readers is green: the `limit` stub returns the same query object, so
        // the chain works either way. The incoming set is chosen by OTHER
        // people, which is why it needs a bound the outgoing one does not.
        await repo.getBlockedByUserIds();

        final limits = verify(() => query.limit(captureAny())).captured;
        expect(limits.single, FirebaseBlockRepository.maxIncomingBlocks);
        expect(
          FirebaseBlockRepository.maxIncomingBlocks,
          1000,
          reason: 'the same number sync-block-mirror.ts caps the mirror at',
        );
      });

      test('the INCOMING readers query blockedId, not blockerId', () async {
        await repo.getBlockedByUserIds();

        final fields = verify(
          () => collectionRef.where(
            captureAny(),
            isEqualTo: any(named: 'isEqualTo'),
          ),
        ).captured;
        expect(
          fields.single,
          'blockedId',
          reason:
              'querying blockerId returns who the user BLOCKED, which is the '
              'other direction entirely — and it would match rows rather than '
              'throw, so nothing would look broken',
        );
      });

      test('the INCOMING readers map to the BLOCKER of each row', () async {
        final doc = _MockQueryDocSnapshot();
        when(() => doc.data()).thenReturn({
          'blockerId': 'they-blocked-me',
          'blockedId': 'me',
          // BUT-2025: `blockedAt`, an ISO STRING — what `BlockRecord.toFirestore`
          // actually writes. The old `createdAt: Timestamp` matched no producer
          // in the app. Nothing on this path reads the stamp, so it was not a
          // live bug; it was a trap for whoever next writes a test that does.
          'blockedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
        });
        when(() => doc.id).thenReturn('they-blocked-me_me');
        when(() => snapshot.docs).thenReturn([doc]);

        expect(await repo.getBlockedByUserIds(), {'they-blocked-me'});
      });

      test('the DISPLAY read does NOT demand the server', () async {
        // The other half, and it must stay green for the opposite reason: a
        // server-only read on this path throws offline, the fail-open catch
        // above it swallows that, and the chat is then served unfiltered.
        await repo.getBlockedUserIds();

        final options = verify(
          () => query.get(captureAny()),
        ).captured.cast<GetOptions?>();
        expect(
          options.single?.source,
          isNot(Source.server),
          reason: 'the display path may answer from the local cache',
        );
      });
    });
  });
}

class _MockFirestore extends Mock implements FirebaseFirestore {}

class _MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class _MockDocRef extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

class _MockDocSnapshot extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

class _MockQuery extends Mock implements Query<Map<String, dynamic>> {}

class _MockQuerySnapshot extends Mock
    implements QuerySnapshot<Map<String, dynamic>> {}

class _MockQueryDocSnapshot extends Mock
    implements QueryDocumentSnapshot<Map<String, dynamic>> {}
