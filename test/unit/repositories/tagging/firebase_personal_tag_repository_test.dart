/// Unit tests for FirebasePersonalTagRepository batch operations.
///
/// Tests the repository methods that were identified in issue #9:
/// - getByIds(): Get multiple tags efficiently
/// - reorder(): Batch update sort orders
/// - clearGroupFromTags(): Clear groupId from all tags in a group
/// - addClearGroupToBatch(): Add clear operations to external batch (#7)
/// - newWriteBatch(): Create batch for atomic operations (#7)
library;

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_async/fake_async.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
// fake_cloud_firestore throws through it and does not export it.
// ignore: depend_on_referenced_packages
import 'package:mock_exceptions/mock_exceptions.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/models/tagging/cookbook_details.dart';
import 'package:butlery/repositories/firebase/firebase_personal_tag_repository.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';

import '../../../infrastructure/builders/personal_tag_builder.dart';

// Only project-interface mocks are kept — SDK shapes come from FakeFirebaseFirestore.
class MockAuthRepository extends Mock implements AuthRepository {}

// The fake always answers, so the one test of silence needs these.
class _MockFirestore extends Mock implements FirebaseFirestore {}

// ignore: subtype_of_sealed_class
class _MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockDoc extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

void main() {
  late FakeFirebaseFirestore fakeFirestore;
  late MockAuthRepository mockAuthRepository;
  late FirebasePersonalTagRepository repository;

  const testUserId = 'test-user-123';

  // Convenience for the user subcollection the repo writes into:
  // users/{uid}/personal_tags
  CollectionReference<Map<String, dynamic>> tagsRef() => fakeFirestore
      .collection('users')
      .doc(testUserId)
      .collection('personal_tags');

  setUpAll(() {
    registerFallbackValue(PersonalTagBuilder().build());
    registerFallbackValue(const GetOptions());
  });

  setUp(() {
    fakeFirestore = FakeFirebaseFirestore();
    mockAuthRepository = MockAuthRepository();

    when(() => mockAuthRepository.currentUserId).thenReturn(testUserId);

    repository = FirebasePersonalTagRepository(
      firestore: fakeFirestore,
      authRepository: mockAuthRepository,
    );
  });

  group('namesOnServer (BUT-2715)', () {
    test('names every tag by id', () async {
      await tagsRef()
          .doc('tag-1')
          .set(
            PersonalTagBuilder()
                .withId('tag-1')
                .withName('Ett')
                .build()
                .toFirestore(),
          );
      expect(await repository.namesOnServer(), {'tag-1': 'Ett'});
    });

    test('a server that never answers is no answer', () {
      fakeAsync((async) {
        final store = _MockFirestore();
        final users = _MockCollection();
        final user = _MockDoc();
        final tags = _MockCollection();
        when(() => store.collection('users')).thenReturn(users);
        when(() => users.doc(testUserId)).thenReturn(user);
        when(() => user.collection('personal_tags')).thenReturn(tags);
        when(() => tags.get(any())).thenAnswer(
          (_) => Completer<QuerySnapshot<Map<String, dynamic>>>().future,
        );
        Object? answer = 'waiting';
        unawaited(
          FirebasePersonalTagRepository(
            firestore: store,
            authRepository: mockAuthRepository,
          ).namesOnServer().then((names) => answer = names),
        );
        async.elapse(queuedWritePatience - const Duration(milliseconds: 1));
        expect(answer, 'waiting');
        async.elapse(const Duration(milliseconds: 1));
        expect(answer, isNull);
      });
    });
  });

  group('#9: FirebasePersonalTagRepository batch operations', () {
    group('getByIds', () {
      test('returns tags for valid IDs', () async {
        // Arrange: seed two tags in the user subcollection.
        final tag1 = PersonalTagBuilder()
            .withId('tag-1')
            .withName('Tag One')
            .build();
        final tag2 = PersonalTagBuilder()
            .withId('tag-2')
            .withName('Tag Two')
            .build();
        await tagsRef().doc('tag-1').set(tag1.toFirestore());
        await tagsRef().doc('tag-2').set(tag2.toFirestore());

        // Act
        final result = await repository.getByIds(['tag-1', 'tag-2']);

        // Assert
        expect(result.length, 2);
        expect(result.any((t) => t.id == 'tag-1'), isTrue);
        expect(result.any((t) => t.id == 'tag-2'), isTrue);
      });

      test('returns empty list for empty IDs', () async {
        final result = await repository.getByIds([]);
        expect(result, isEmpty);
      });

      test('ignores missing IDs silently', () async {
        // Arrange: only tag-1 exists.
        final tag1 = PersonalTagBuilder()
            .withId('tag-1')
            .withName('Tag One')
            .build();
        await tagsRef().doc('tag-1').set(tag1.toFirestore());

        // Act: request one existing + one missing.
        final result = await repository.getByIds(['tag-1', 'missing-tag']);

        // Assert: missing IDs are simply absent.
        expect(result.length, 1);
        expect(result.first.id, 'tag-1');
      });
    });

    group('reorder', () {
      test('updates sortOrder for all tags', () async {
        // Arrange: seed three tags with arbitrary sort orders.
        for (final id in ['tag-1', 'tag-2', 'tag-3']) {
          await tagsRef()
              .doc(id)
              .set(
                PersonalTagBuilder()
                    .withId(id)
                    .withName(id)
                    .build()
                    .toFirestore(),
              );
        }

        // Act
        await repository.reorder(['tag-1', 'tag-2', 'tag-3']);

        // Assert: sortOrder matches position in list.
        final doc1 = await tagsRef().doc('tag-1').get();
        final doc2 = await tagsRef().doc('tag-2').get();
        final doc3 = await tagsRef().doc('tag-3').get();
        expect(doc1.data()!['sortOrder'], 0);
        expect(doc2.data()!['sortOrder'], 1);
        expect(doc3.data()!['sortOrder'], 2);
      });

      test('handles empty list', () async {
        // Act & assert: no documents to reorder, no exception.
        await expectLater(repository.reorder([]), completes);
      });
    });

    group('clearGroupFromTags', () {
      test('clears groupId from all tags in group', () async {
        // Arrange: two tags in group-1, one in a different group.
        await tagsRef()
            .doc('tag-1')
            .set(
              PersonalTagBuilder()
                  .withId('tag-1')
                  .withGroupId('group-1')
                  .build()
                  .toFirestore(),
            );
        await tagsRef()
            .doc('tag-2')
            .set(
              PersonalTagBuilder()
                  .withId('tag-2')
                  .withGroupId('group-1')
                  .build()
                  .toFirestore(),
            );
        await tagsRef()
            .doc('tag-3')
            .set(
              PersonalTagBuilder()
                  .withId('tag-3')
                  .withGroupId('group-other')
                  .build()
                  .toFirestore(),
            );

        // Act
        final count = await repository.clearGroupFromTags('group-1');

        // Assert
        expect(count, 2);
        final doc1 = await tagsRef().doc('tag-1').get();
        final doc2 = await tagsRef().doc('tag-2').get();
        final doc3 = await tagsRef().doc('tag-3').get();
        // FieldValue.delete removes the field entirely.
        expect(doc1.data()!.containsKey('groupId'), isFalse);
        expect(doc2.data()!.containsKey('groupId'), isFalse);
        // Untouched tag keeps its group.
        expect(doc3.data()!['groupId'], 'group-other');
      });

      test('returns 0 for empty group', () async {
        final count = await repository.clearGroupFromTags('empty-group');
        expect(count, 0);
      });
    });

    group('#7: addClearGroupToBatch', () {
      test('adds update operations to external batch', () async {
        // Arrange: one tag in group-1.
        await tagsRef()
            .doc('tag-1')
            .set(
              PersonalTagBuilder()
                  .withId('tag-1')
                  .withGroupId('group-1')
                  .build()
                  .toFirestore(),
            );

        final externalBatch = fakeFirestore.batch();

        // Act
        final count = await repository.addClearGroupToBatch(
          externalBatch,
          'group-1',
        );

        // Assert: operation added but NOT committed yet.
        expect(count, 1);
        var doc = await tagsRef().doc('tag-1').get();
        expect(
          doc.data()!['groupId'],
          'group-1',
          reason: 'caller must commit the external batch',
        );

        // Once caller commits, the update lands.
        await externalBatch.commit();
        doc = await tagsRef().doc('tag-1').get();
        expect(doc.data()!.containsKey('groupId'), isFalse);
      });

      test('returns 0 and adds nothing for empty group', () async {
        final externalBatch = fakeFirestore.batch();
        final count = await repository.addClearGroupToBatch(
          externalBatch,
          'empty-group',
        );
        expect(count, 0);
        // Committing an empty batch is a no-op.
        await expectLater(externalBatch.commit(), completes);
      });
    });

    group('#7: newWriteBatch', () {
      test('creates a WriteBatch from firestore', () {
        final batch = repository.newWriteBatch();
        expect(batch, isA<WriteBatch>());
      });
    });
  });

  group('BUT-2715: namesOnServer', () {
    test('gives every tag name by id', () async {
      await tagsRef().doc('t1').set({'name': 'Fredag'});
      await tagsRef().doc('t2').set({'sortOrder': 1});

      expect(await repository.namesOnServer(), {'t1': 'Fredag', 't2': ''});
    });

    test('gives null, not an empty list of tags, when the server does not '
        'answer', () async {
      // The fake lists a collection by reading each of its documents.
      await tagsRef().doc('t1').set({'name': 'Fredag'});
      whenCalling(Invocation.method(#get, null))
          .on(tagsRef().doc('t1'))
          .thenThrow(
            FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
          );

      expect(await repository.namesOnServer(), isNull);
    });
  });

  group('BUT-1325: cookbook writes', () {
    const stored = CookbookDetails(
      description: 'Nyare',
      recipeOrder: ['r2', 'r1'],
      recipeNotes: {'r1': 'Dubbel sats'},
    );

    Future<void> seed() => tagsRef()
        .doc('tag-1')
        .set(
          PersonalTagBuilder()
              .withId('tag-1')
              .withName('Jul')
              .build()
              .copyWith(cookbook: stored)
              .toFirestore(),
        );

    test('a rename from an older copy keeps the stored cookbook', () async {
      await seed();
      final olderCopy = PersonalTagBuilder()
          .withId('tag-1')
          .withName('Julmat')
          .build()
          .copyWith(cookbook: const CookbookDetails(description: 'Äldre'));

      await repository.update(olderCopy);

      final data = (await tagsRef().doc('tag-1').get()).data()!;
      expect(data['name'], 'Julmat');
      expect(
        CookbookDetails.fromMap(data['cookbook'] as Map<String, dynamic>),
        stored,
      );
    });

    test('updateCookbook writes the map and null removes it', () async {
      await seed();
      const edited = CookbookDetails(description: 'Ny text');

      await repository.updateCookbook('tag-1', edited.toMap());
      var data = (await tagsRef().doc('tag-1').get()).data()!;
      // fake_cloud_firestore merges nested maps on update, so only the
      // changed field is asserted here.
      expect((data['cookbook'] as Map)['description'], 'Ny text');

      await repository.updateCookbook('tag-1', null);
      data = (await tagsRef().doc('tag-1').get()).data()!;
      expect(data.containsKey('cookbook'), isFalse);
      expect(data['name'], 'Jul');
    });
  });
}
