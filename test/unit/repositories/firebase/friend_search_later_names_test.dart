// BUT-2614: friend search finds a person by any word of their name, without
// showing anyone the search did not already allow and without reading more
// than 20 profiles.

// ignore_for_file: subtype_of_sealed_class

import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/later_name_words.dart';
import 'package:butlery/models/profile_field.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/firebase/firebase_user_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

class _MockFirestore extends Mock implements FirebaseFirestore {}

class _MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class _MockDoc extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

class _MockQuery extends Mock implements Query<Map<String, dynamic>> {}

class _MockSnapshot extends Mock
    implements QuerySnapshot<Map<String, dynamic>> {}

class _MockMetadata extends Mock implements SnapshotMetadata {}

class _MockFunctions extends Mock implements FirebaseFunctions {}

class _MockCallable extends Mock implements HttpsCallable {}

/// What a query answers when the server cannot be reached and the phone has
/// nothing stored.
QuerySnapshot<Map<String, dynamic>> _emptyFromCache() {
  final metadata = _MockMetadata();
  when(() => metadata.isFromCache).thenReturn(true);
  final snapshot = _MockSnapshot();
  when(() => snapshot.docs).thenReturn([]);
  when(() => snapshot.metadata).thenReturn(metadata);
  return snapshot;
}

const _me = 'me';

FirebaseUserRepository _repo(
  FirebaseFirestore firestore, {
  FirebaseFunctions? functions,
}) {
  final auth = FakeAuthRepository()
    ..setAuthState(
      user: FakeUser(uid: _me),
      userId: _me,
      isAuthenticated: true,
    );
  return FirebaseUserRepository(
    firestore: firestore,
    authRepository: auth,
    functions: functions,
  );
}

UserProfile _profile(String uid, String name) => UserProfile(
  uid: uid,
  displayName: name,
  email: '',
  isSearchable: true,
  joinedAt: DateTime.utc(2026, 1, 1),
  lastActiveAt: DateTime.utc(2026, 1, 1),
);

DocumentReference<Map<String, dynamic>> _doc(
  FirebaseFirestore db,
  String uid,
) => db.collection('public_profiles').doc(uid);

/// A profile as the app stores it, with [overrides] on top.
Future<void> _seed(
  FakeFirebaseFirestore db,
  String uid,
  String name, {
  Map<String, dynamic> overrides = const {},
}) => _doc(db, uid).set({
  ..._profile(uid, name).toFirestore(),
  'displayNameLower': name.toLowerCase(),
  'displayNameWordPrefixes': LaterNameWords.prefixes(name),
  ...overrides,
});

/// A profile saved before the field existed.
Future<void> _seedOld(
  FakeFirebaseFirestore db,
  String uid,
  String name,
) async {
  await _seed(db, uid, name);
  await _doc(db, uid).update({'displayNameWordPrefixes': FieldValue.delete()});
}

void main() {
  setUpAll(() => registerFallbackValue(const GetOptions()));

  late FakeFirebaseFirestore db;
  late FirebaseUserRepository repo;

  setUp(() {
    db = FakeFirebaseFirestore();
    repo = _repo(db);
  });

  Future<List<String>> found(String query) async => [
    for (final p in await repo.searchProfiles(query)) p.uid,
  ];

  group('search', () {
    test('finds a person by any word of the name', () async {
      await _seed(db, 'anna', 'Anna Maria Svensson');
      await _seed(db, 'bo', 'Bo Ek');

      expect(await found('sven'), ['anna']);
      expect(await found('Maria Sv'), ['anna']);
      expect(await found('anna m'), ['anna']);
      expect(await found('ensson'), isEmpty);
    });

    test('a searchable profile saved by the app is found', () async {
      await _repo(db).saveProfile(
        _profile(_me, 'Anna Svensson'),
        fields: ProfileField.all,
      );
      final other = FakeAuthRepository()
        ..setAuthState(
          user: FakeUser(uid: 'bo'),
          userId: 'bo',
          isAuthenticated: true,
        );
      final asBo = FirebaseUserRepository(firestore: db, authRepository: other);

      final hits = await asBo.searchProfiles('sven');
      expect(hits.map((p) => p.uid), [_me]);
    });

    test('never shows someone not searchable, hidden, or oneself', () async {
      await _seed(db, 'open', 'Eva Svensson');
      await _seed(
        db,
        'closed',
        'Bo Svensson',
        overrides: {'isSearchable': false},
      );
      await _seed(db, 'hidden', 'Ida Svensson', overrides: {'isHidden': true});
      await _seed(db, _me, 'Jag Svensson');

      expect(await found('sven'), ['open']);
    });

    test('stored words that are not in the name find nobody', () async {
      await _seed(
        db,
        'forged',
        'Bo Ek',
        overrides: {
          'displayNameWordPrefixes': LaterNameWords.prefixes('Anna Svensson'),
        },
      );

      expect(await found('sven'), isEmpty);
    });

    test('a profile without the field is found by the first word', () async {
      await _seedOld(db, 'old', 'Anna Svensson');

      expect(await found('anna'), ['old']);
      expect(await found('sven'), isEmpty);
    });

    test('exact name first, then names that start with it, then the '
        'rest', () async {
      await _seed(db, 'later', 'Anna Sven');
      await _seed(db, 'start', 'Svenne Berg');
      await _seed(db, 'exact', 'Sven');

      expect(await found('sven'), ['exact', 'start', 'later']);
    });

    test('a name that holds the word twice is shown once', () async {
      await _seed(db, 'twice', 'Sven Svensson');

      expect(await found('sven'), ['twice']);
    });
  });

  group('reads', () {
    // Real snapshots from the fake behind mocked queries, so the limit each
    // query asks for can be read.
    late _MockQuery later;
    late FirebaseUserRepository counted;

    Future<void> build({
      required int startHits,
      Object? laterError,
      Object? startError,
      bool offline = false,
      Object? emailError,
    }) async {
      for (var i = 0; i < startHits; i++) {
        await _seed(db, 'sven$i', 'Sven Nr$i');
      }
      final startSnapshot = await db.collection('public_profiles').get();
      final emptySnapshot = await db.collection('none').get();

      final firestore = _MockFirestore();
      final collection = _MockCollection();
      final searchable = _MockQuery();
      final start = _MockQuery();
      later = _MockQuery();
      when(() => firestore.collection(any())).thenReturn(collection);
      when(
        () => collection.where('isSearchable', isEqualTo: true),
      ).thenReturn(searchable);
      when(
        () => searchable.where(
          'displayNameLower',
          isGreaterThanOrEqualTo: any(named: 'isGreaterThanOrEqualTo'),
        ),
      ).thenReturn(start);
      when(
        () => start.where(
          'displayNameLower',
          isLessThan: any(named: 'isLessThan'),
        ),
      ).thenReturn(start);
      when(() => start.limit(any())).thenReturn(start);
      when(() => start.get()).thenAnswer((_) async {
        if (startError != null) throw startError;
        return offline ? _emptyFromCache() : startSnapshot;
      });
      // The slower search tried after an error: it answers, with nobody.
      final slow = _MockQuery();
      when(() => searchable.limit(any())).thenReturn(slow);
      when(() => slow.get()).thenAnswer((_) async => emptySnapshot);
      when(
        () => searchable.where(
          'displayNameWordPrefixes',
          arrayContains: any(named: 'arrayContains'),
        ),
      ).thenReturn(later);
      when(() => later.limit(any())).thenReturn(later);
      when(() => later.get()).thenAnswer((_) async {
        if (laterError != null) throw laterError;
        return emptySnapshot;
      });
      final functions = _MockFunctions();
      final callable = _MockCallable();
      when(() => functions.httpsCallable(any())).thenReturn(callable);
      when(
        () => callable.call<Map<dynamic, dynamic>>(any()),
      ).thenAnswer((_) async => throw emailError ?? StateError('not set'));
      counted = _repo(firestore, functions: functions);
    }

    test('the search on later names asks only for the places left', () async {
      await build(startHits: 15);

      await counted.searchProfiles('sven');

      verify(() => later.limit(5)).called(1);
      verify(() => later.get()).called(1);
    });

    test('it is not sent when the first search filled every place', () async {
      await build(startHits: 20);

      expect(await counted.searchProfiles('sven'), hasLength(20));
      verifyNever(() => later.get());
    });

    test('it is not sent for an address', () async {
      await build(startHits: 0);

      await counted.searchProfiles('sven@example.com');
      verifyNever(() => later.get());
    });

    test('a refused search on later names keeps the other hits', () async {
      await build(
        startHits: 2,
        laterError: FirebaseException(
          plugin: 'cloud_firestore',
          code: 'failed-precondition',
        ),
      );

      final result = await counted.searchProfilesResult('sven');
      verify(() => later.get()).called(1);
      expect(result.hits, hasLength(2));
      expect(result.failed, isFalse);
    });

    // BUT-2723: "nobody matched" is only said when the whole search was
    // answered.
    group('found nobody', () {
      final refused = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
      FirebaseFunctionsException emailRefused(String code) =>
          FirebaseFunctionsException(message: code, code: code);

      Future<bool> failed(String query) async {
        final result = await counted.searchProfilesResult(query);
        expect(result.hits, isEmpty);
        return result.failed;
      }

      test('with every part answered it is a plain empty answer', () async {
        await build(startHits: 0);
        expect(await failed('sven'), isFalse);
      });

      test('while the search on later names was refused, it failed', () async {
        await build(startHits: 0, laterError: refused);
        expect(await failed('sven'), isTrue);
      });

      test('while only the slower search answered, it failed', () async {
        await build(startHits: 0, startError: refused);
        expect(await failed('sven'), isTrue);
      });

      test('from the phone alone, it failed', () async {
        await build(startHits: 0, offline: true);
        expect(await failed('sven'), isTrue);
      });

      test('while the address search was refused, it failed', () async {
        await build(startHits: 0, emailError: emailRefused('unauthenticated'));
        expect(await failed('anna@example.com'), isTrue);
      });

      test('for a half-typed address it is a plain empty answer', () async {
        await build(startHits: 0, emailError: emailRefused('invalid-argument'));
        expect(await failed('anna@'), isFalse);
      });
    });

    // The fake answers a query whose index is missing; production refuses it.
    test('the index the search needs is declared', () {
      final indexes =
          (jsonDecode(File('firestore.indexes.json').readAsStringSync())
                  as Map<String, dynamic>)['indexes']
              as List<dynamic>;
      expect(
        indexes,
        contains(
          equals({
            'collectionGroup': 'public_profiles',
            'queryScope': 'COLLECTION',
            'fields': [
              {'fieldPath': 'isSearchable', 'order': 'ASCENDING'},
              {
                'fieldPath': 'displayNameWordPrefixes',
                'arrayConfig': 'CONTAINS',
              },
            ],
          }),
        ),
      );
    });
  });

  group('saving the name', () {
    test('a rename replaces the words, also with none', () async {
      await repo.saveProfile(
        _profile(_me, 'Anna Svensson'),
        fields: ProfileField.all,
      );
      expect(
        (await _doc(db, _me).get()).data()!['displayNameWordPrefixes'],
        contains('svensson'),
      );

      await repo.saveProfile(
        _profile(_me, 'Anna'),
        fields: {ProfileField.displayName},
      );
      expect(
        (await _doc(db, _me).get()).data()!['displayNameWordPrefixes'],
        isEmpty,
      );
    });
  });

  group('filling an older own profile', () {
    test('adds the words and changes nothing else', () async {
      await _seedOld(db, _me, 'Anna Svensson');
      final before = (await _doc(db, _me).get()).data()!;

      await repo.fillOwnNameWordPrefixes(_me);

      expect((await _doc(db, _me).get()).data(), {
        ...before,
        'displayNameWordPrefixes': LaterNameWords.prefixes('Anna Svensson'),
      });
    });

    // An app from before the field renames without touching the words.
    for (final (name, words) in [
      ('Anna Berg', LaterNameWords.prefixes('Anna Berg')),
      ('Anna', <String>[]),
    ]) {
      test('replaces the words of a former name when the name is '
          '"$name"', () async {
        await _seed(
          db,
          _me,
          name,
          overrides: {
            'displayNameWordPrefixes': LaterNameWords.prefixes('Anna Svensson'),
          },
        );

        await repo.fillOwnNameWordPrefixes(_me);

        expect(
          (await _doc(db, _me).get()).data()!['displayNameWordPrefixes'],
          words,
        );
      });
    }

    group("with this device's copy apart from the server's", () {
      late _MockDoc ref;
      late FirebaseUserRepository own;

      Matcher from(Source source) =>
          isA<GetOptions>().having((o) => o.source, 'source', source);

      Future<void> build({
        required String cachedUid,
        required String? serverUid,
      }) async {
        final cached = await _doc(db, cachedUid).get();
        final server = serverUid == null
            ? null
            : await _doc(db, serverUid).get();
        final firestore = _MockFirestore();
        final collection = _MockCollection();
        ref = _MockDoc();
        when(() => firestore.collection(any())).thenReturn(collection);
        when(() => collection.doc(_me)).thenReturn(ref);
        when(
          () => ref.get(any(that: from(Source.cache))),
        ).thenAnswer((_) async => cached);
        when(() => ref.get(any(that: from(Source.server)))).thenAnswer((
          _,
        ) async {
          if (server != null) return server;
          throw FirebaseException(
            plugin: 'cloud_firestore',
            code: 'unavailable',
          );
        });
        when(() => ref.update(any())).thenAnswer((_) async {});
        own = _repo(firestore);
      }

      test('a former name still on this device is not published', () async {
        await _seedOld(db, 'cached', 'Anna Svensson');
        await _seedOld(db, 'server', 'Anna Berg');
        await build(cachedUid: 'cached', serverUid: 'server');

        await own.fillOwnNameWordPrefixes(_me);

        final written = verify(() => ref.update(captureAny())).captured.single;
        expect(written, {
          'displayNameWordPrefixes': LaterNameWords.prefixes('Anna Berg'),
        });
      });

      test(
        'nothing is written when the server already has the words',
        () async {
          await _seedOld(db, 'cached', 'Anna Svensson');
          await _seed(db, 'server', 'Anna Berg');
          await build(cachedUid: 'cached', serverUid: 'server');

          await own.fillOwnNameWordPrefixes(_me);

          verify(() => ref.get(any(that: from(Source.server)))).called(1);
          verifyNever(() => ref.update(any()));
        },
      );

      test('without a connection nothing is written', () async {
        await _seedOld(db, 'cached', 'Anna Svensson');
        await build(cachedUid: 'cached', serverUid: null);

        await expectLater(
          own.fillOwnNameWordPrefixes(_me),
          throwsA(isA<FirebaseException>()),
        );
        verifyNever(() => ref.update(any()));
      });

      test('a copy with the right words asks the server nothing', () async {
        await _seed(db, 'cached', 'Anna Svensson');
        await _seedOld(db, 'server', 'Anna Berg');
        await build(cachedUid: 'cached', serverUid: 'server');

        await own.fillOwnNameWordPrefixes(_me);

        verifyNever(() => ref.get(any(that: from(Source.server))));
        verifyNever(() => ref.update(any()));
      });
    });

    test('writes nothing for a name of one word or no profile', () async {
      await repo.fillOwnNameWordPrefixes(_me);
      expect((await _doc(db, _me).get()).exists, isFalse);

      await _seedOld(db, _me, 'Anna');
      await repo.fillOwnNameWordPrefixes(_me);
      expect(
        (await _doc(db, _me).get()).data()!.containsKey(
          'displayNameWordPrefixes',
        ),
        isFalse,
      );
    });

    test('leaves a profile that search cannot find, a guest\'s too', () async {
      await _seedOld(db, _me, 'Anna Svensson');
      await _doc(db, _me).update({'isSearchable': false});

      await repo.fillOwnNameWordPrefixes(_me);

      expect(
        (await _doc(
          db,
          _me,
        ).get()).data()!.containsKey('displayNameWordPrefixes'),
        isFalse,
      );
    });

    test("another person's profile is refused", () async {
      await _seedOld(db, 'bo', 'Bo Ek');

      await expectLater(
        repo.fillOwnNameWordPrefixes('bo'),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect(
        (await _doc(db, 'bo').get()).data()!.containsKey(
          'displayNameWordPrefixes',
        ),
        isFalse,
      );
    });
  });
}
