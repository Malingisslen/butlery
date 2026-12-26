/// BUT-2705: the live recipe listener covers the most recently changed
/// recipes only. A recipe pushed out of it still exists; a deleted one, on
/// any device, does not.
library;

// ignore_for_file: subtype_of_sealed_class, must_be_immutable

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/models/recipe/recipe_serialization.dart';
import 'package:butlery/models/recipe_change.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe_window.dart';
import 'package:butlery/models/trash_item.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/repositories/firebase/firebase_trash_repository.dart';
import 'package:butlery/repositories/firebase/modules/recipe_live_window.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/services/unified/modules/recipe_cache_module.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../test_support/base_unit_test.dart';

const _uid = 'anna';

Recipe _recipe(String id, int minute) => RecipeFactory.build(
  id: id,
  title: id,
  createdBy: _uid,
  updatedAt: DateTime(2026, 1, 1, 0, minute),
);

typedef _Json = Map<String, dynamic>;

class _Metadata extends Fake implements SnapshotMetadata {
  _Metadata({required this.isFromCache, required this.hasPendingWrites});

  @override
  final bool isFromCache;
  @override
  final bool hasPendingWrites;
}

class _Doc extends Fake implements QueryDocumentSnapshot<_Json> {
  _Doc(this.id, this._data);

  @override
  final String id;
  final _Json _data;

  @override
  _Json data() => _data;
}

class _Change extends Fake implements DocumentChange<_Json> {
  _Change(this.type, this.doc);

  @override
  final DocumentChangeType type;
  @override
  final _Doc doc;
}

class _Snapshot extends Fake implements QuerySnapshot<_Json> {
  _Snapshot(
    this.docs, {
    this.docChanges = const [],
    bool isFromCache = false,
    bool hasPendingWrites = false,
  }) : metadata = _Metadata(
         isFromCache: isFromCache,
         hasPendingWrites: hasPendingWrites,
       );

  @override
  final List<_Doc> docs;
  @override
  final List<_Change> docChanges;
  @override
  final SnapshotMetadata metadata;
}

/// A query the test answers itself: fake_cloud_firestore has no cache state
/// and reports one write at a time.
class _Query extends Fake implements Query<_Json> {
  final answers = StreamController<_Snapshot>(sync: true);
  int listens = 0;
  int? limitedTo;
  final pages = <List<_Doc>>[];
  final asked = <String>[];
  Source? source;
  bool? withMetadata;

  @override
  Query<_Json> limit(int limit) {
    limitedTo = limit;
    return this;
  }

  @override
  Query<_Json> startAfterDocument(DocumentSnapshot<Object?> snapshot) {
    asked.add('after ${snapshot.id}');
    return this;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != #where) return super.noSuchMethod(invocation);
    final floor = invocation.namedArguments[#isGreaterThanOrEqualTo];
    asked.add('from ${(floor as Timestamp).toDate().minute}');
    return this;
  }

  @override
  Future<QuerySnapshot<_Json>> get([GetOptions? options]) async {
    source = options?.source;
    return _Snapshot(pages.removeAt(0));
  }

  @override
  Stream<QuerySnapshot<_Json>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    listens++;
    withMetadata = includeMetadataChanges;
    return answers.stream;
  }
}

_Doc _doc(String id, Object? updatedAt) => _Doc(id, {
  'core': {'title': id, 'updatedAt': updatedAt},
});

_Doc _at(String id, int minute) =>
    _doc(id, Timestamp.fromDate(DateTime(2026, 1, 1, 0, minute)));

_Doc _trashRow(String id) => _Doc(
  id,
  TrashItem.fromRecipe(_recipe(id, 0), ownerId: _uid).toFirestore(),
);

_Change _removed(_Doc doc) => _Change(DocumentChangeType.removed, doc);
_Change _added(_Doc doc) => _Change(DocumentChangeType.added, doc);

void main() {
  late FakeFirebaseFirestore firestore;
  late FirebaseRecipeRepository repository;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repository = FirebaseRecipeRepository(
      firestore: firestore,
      authRepository: FakeAuthRepository()
        ..setAuthState(user: FakeUser(), userId: _uid, isAuthenticated: true),
    );
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  CollectionReference<Map<String, dynamic>> recipes() =>
      firestore.collection('users').doc(_uid).collection('recipes');

  Future<void> save(String id, int minute) =>
      recipes().doc(id).set(_recipe(id, minute).toFirestore());

  group('through the device cache and the list on screen', () {
    late FakeJsonCacheHelper cache;
    late RecipeCacheModule module;
    late Set<String> onScreen;

    setUp(() async {
      if (GetIt.instance.isRegistered<RecipeRepository>()) {
        await GetIt.instance.unregister<RecipeRepository>();
      }
      GetIt.instance.registerSingleton<RecipeRepository>(repository);
      cache = FakeJsonCacheHelper();
      onScreen = {};
      module = RecipeCacheModule(
        cacheHelper: cache,
        getCurrentUserId: () => _uid,
        setError: (_) {},
        notifyListeners: () {},
        onRecipeUpdated: (recipe) => onScreen.add(recipe.id),
        onRecipeRemoved: (id) => onScreen.remove(id),
      );
      for (var i = 1; i <= 100; i++) {
        await save('r$i', i);
      }
      await module.startFirebaseSync();
      await pumpEventQueue();
      expect(onScreen, hasLength(100));
    });

    tearDown(() async {
      await module.dispose();
      await GetIt.instance.unregister<RecipeRepository>();
    });

    test('a new 101st recipe leaves the oldest one in place', () async {
      await save('new', 500);
      await pumpEventQueue();

      expect(onScreen, containsAll(['new', 'r1', 'r2']));
      expect(await module.loadRecipeFromCache('r1'), isNotNull);
    });

    test('a recipe deleted elsewhere goes from both', () async {
      await recipes().doc('r50').delete();
      await pumpEventQueue();

      expect(onScreen, isNot(contains('r50')));
      expect(await module.loadRecipeFromCache('r50'), isNull);
    });
  });

  group('through the repository, with a window of two', () {
    late FirebaseTrashRepository trash;

    setUp(() {
      trash = FirebaseTrashRepository(
        firestore: firestore,
        authRepository: FakeAuthRepository()
          ..setAuthState(user: FakeUser(), userId: _uid, isAuthenticated: true),
      );
    });

    test('one deleted outside it is reported, and its restore too', () async {
      final seen = <String>[];
      await save('old', 1);
      await save('mid', 2);
      await save('new', 3);
      final sub = repository.subscribeToUserRecipes(
        _uid,
        (changes) => seen.addAll([
          for (final c in changes) '${c.type.name} ${c.recipe.id}',
        ]),
        pageSize: 2,
      );
      await pumpEventQueue();
      seen.clear();

      // moveRecipeToTrash's two writes, the delete first: the fake applies a
      // batch one write at a time and would show the row before the delete.
      await recipes().doc('old').delete();
      await firestore
          .collection('users')
          .doc(_uid)
          .collection('trash')
          .doc('old')
          .set(_trashRow('old').data());
      await pumpEventQueue();
      expect(seen, ['removed old']);

      await trash.restoreRecipe((await trash.listTrash()).single);
      await pumpEventQueue();
      expect(seen, ['removed old', 'added old']);
      await sub.cancel();
    });
  });

  group('RecipeLiveWindow', () {
    late _Query recipes;
    late _Query trash;
    late List<String> seen;
    late List<Object> errors;
    late List<(bool, bool)> statuses;
    late List<RecipeWindow> windows;
    late List<List<String>> lookups;
    late Set<String> onServer;
    late bool serverAnswers;
    late StreamSubscription<List<RecipeChange>> sub;

    final a = _at('a', 30);
    final b = _at('b', 20);
    final c = _at('c', 10);

    setUp(() {
      recipes = _Query();
      trash = _Query();
      seen = [];
      errors = [];
      statuses = [];
      windows = [];
      lookups = [];
      onServer = {};
      serverAnswers = true;
      sub =
          RecipeLiveWindow(
            newestFirst: recipes,
            trash: trash,
            size: 2,
            parse: (doc) => doc.id == 'broken'
                ? throw const FormatException()
                : RecipeSerialization.fromMap(doc.id, doc.data()!),
            readOnServer: (ids) async {
              lookups.add(ids);
              if (!serverAnswers) throw StateError('offline');
              return _Snapshot([
                for (final id in ids)
                  if (onServer.contains(id)) _at(id, 1),
              ]);
            },
            onSyncStatusChanged: (pending, cached) =>
                statuses.add((pending, cached)),
            onWindow: windows.add,
          ).changes.listen((changes) {
            expect(changes, isNotEmpty);
            seen.addAll([
              for (final c in changes) '${c.type.name} ${c.recipe.id}',
            ]);
          }, onError: errors.add);
    });

    tearDown(() => sub.cancel());

    void window(List<_Doc> docs, [List<_Change> changes = const []]) =>
        recipes.answers.add(_Snapshot(docs, docChanges: changes));
    Future<void> inTrash(List<String> ids, {bool isFromCache = false}) {
      trash.answers.add(
        _Snapshot([
          for (final id in ids) _trashRow(id),
        ], isFromCache: isFromCache),
      );
      return pumpEventQueue();
    }

    test('asks for the size it was given', () {
      expect(recipes.limitedTo, 2);
      expect(trash.limitedTo, isNull);
    });

    test('the window is told once the server has confirmed it, even if '
        'nothing changed', () {
      expect(recipes.withMetadata, isTrue);
      recipes.answers.add(
        _Snapshot(
          [a, b],
          docChanges: [_added(a), _added(b)],
          isFromCache: true,
        ),
      );
      expect(windows, isEmpty);
      window([a, b]);
      expect(windows.single.isFull, isTrue);
      expect(windows.single.updatedAt.keys, ['a', 'b']);
      window([a, _doc('x', 'no time')]);
      expect(windows.last.updatedAt['x'], isNull);
      window([a]);
      expect(windows.last.isFull, isFalse);
    });

    test('what is older is read from the server, a page at a time', () async {
      window([a, b]);
      final full = [
        for (var i = 0; i < RecipeLiveWindow.olderPageSize; i++) _at('r$i', 5),
      ];
      recipes.pages.addAll([
        full,
        [_doc('broken', null), c],
      ]);
      final got = await windows.single.older().toList();
      expect([for (final page in got) page.length], [full.length, 1]);
      expect(got.last.single.id, 'c');
      expect(recipes.asked, ['after b', 'after ${full.last.id}']);
      expect(recipes.source, Source.server);
    });

    test('only down to the time asked for', () async {
      window([a, b]);
      recipes.pages.add([]);
      await windows.single
          .older(downTo: DateTime(2026, 1, 1, 0, 7).microsecondsSinceEpoch)
          .drain<void>();
      expect(recipes.asked, ['from 7', 'after b']);
    });

    test('additions and edits are passed on', () {
      window(
        [a, b],
        [_added(a), _Change(DocumentChangeType.modified, b)],
      );
      expect(seen, ['added a', 'modified b']);
    });

    test('one that sorts after a full window was pushed out', () {
      window([a, b], [_removed(c), _added(a)]);
      expect(seen, ['added a']);
    });

    test('one that sorts before the last of a full window is deleted', () {
      window([a, c], [_removed(b)]);
      expect(seen, ['removed b']);
    });

    test('one missing from a window with room left is deleted', () {
      window([a], [_removed(c)]);
      expect(seen, ['removed c']);
    });

    test('at the same time the id decides, the higher one first', () {
      window([a, _at('m', 20)], [_removed(_at('k', 20))]);
      expect(seen, isEmpty);
      window([a, _at('m', 20)], [_removed(_at('p', 20))]);
      expect(seen, ['removed p']);
    });

    test('a time that cannot be compared keeps the recipe', () {
      window([a, b], [_removed(_doc('x', '2026-01-01'))]);
      window([a, _doc('y', null)], [_removed(b)]);
      expect(seen, isEmpty);
    });

    test('the trash is listened to once, from the first full window', () {
      window([a]);
      expect(trash.listens, 0);
      window([a, b]);
      window([a, b]);
      expect(trash.listens, 1);
      expect(trash.withMetadata, isTrue);
    });

    test('a trash list the server has not confirmed says nothing', () async {
      window([a, b]);
      await inTrash(['old'], isFromCache: true);
      expect(lookups, isEmpty);
      await inTrash(['old']);
      expect(seen, ['removed old']);
    });

    test('a deletion is looked up and reported once', () async {
      window([a, b]);
      await inTrash(['old']);
      await inTrash(['old', 'older']);
      window([a, b]);
      await pumpEventQueue();
      expect(seen, ['removed old', 'removed older']);
      expect(lookups, [
        ['old'],
        ['older'],
      ]);
    });

    test('a long trash is looked up thirty to a query', () async {
      window([a, b]);
      await inTrash([for (var i = 0; i < 31; i++) 'r$i']);
      expect([for (final ids in lookups) ids.length], [30, 1]);
      expect(seen, hasLength(31));
    });

    group('a recipe that lives beside its trash row', () {
      setUp(() => onServer.add('b'));

      test('stays when it is pushed out of the window', () async {
        window([a, b]);
        await inTrash(['b']);
        expect(lookups, isEmpty, reason: 'b is in the window');
        window([_at('fresh', 40), a], [_removed(b)]);
        await pumpEventQueue();
        expect(lookups, [
          ['b'],
        ]);
        expect(seen, isEmpty);
      });

      test('stays after a restart, when it was never in the window', () async {
        window([a, c]);
        await inTrash(['b']);
        expect(seen, isEmpty);
      });
    });

    test('one restored elsewhere, outside the window, comes back', () async {
      window([a, b]);
      await inTrash(['old']);
      onServer.add('old');
      await inTrash([]);
      expect(seen, ['removed old', 'added old']);

      onServer.remove('old');
      await inTrash(['old']);
      expect(seen, ['removed old', 'added old', 'removed old']);
    });

    test('one deleted for good stays gone', () async {
      window([a, b]);
      await inTrash(['old']);
      await inTrash([]);
      expect(seen, ['removed old']);
    });

    test('one restored into the window is told by the window alone', () async {
      window([a, b]);
      await inTrash(['old']);
      final old = _at('old', 25);
      onServer.add('old');
      window([a, old], [_removed(b), _added(old)]);
      await inTrash([]);
      expect(seen, ['removed old', 'added old']);
    });

    test('without an answer nothing is reported, and it asks again', () async {
      window([a, b]);
      serverAnswers = false;
      await inTrash(['old']);
      expect(seen, isEmpty);
      serverAnswers = true;
      window([a, b]);
      await pumpEventQueue();
      expect(seen, ['removed old']);

      serverAnswers = false;
      onServer.add('old');
      await inTrash([]);
      serverAnswers = true;
      window([a, b]);
      await pumpEventQueue();
      expect(seen, ['removed old', 'added old']);
    });

    test('what changes while the server is asked counts', () async {
      window([a, b]);
      unawaited(inTrash(['x', 'y']));
      // Both are looked up; before the answer x is restored and y arrives.
      trash.answers.add(_Snapshot([_trashRow('y')]));
      window([a, _at('y', 25)], [_added(_at('y', 25))]);
      await pumpEventQueue();
      expect(seen, ['added y']);
    });

    group('the last one deleted together with a new one arriving', () {
      final fresh = _at('fresh', 40);

      test('the trash first', () async {
        window([a, b]);
        await inTrash(['b']);
        expect(seen, isEmpty, reason: 'b is still in the window');
        window([fresh, a], [_removed(b), _added(fresh)]);
        await pumpEventQueue();
        expect(seen, ['added fresh', 'removed b']);
      });

      test('the window first', () async {
        window([a, b]);
        window([fresh, a], [_removed(b), _added(fresh)]);
        expect(seen, ['added fresh']);
        await inTrash(['b']);
        expect(seen, ['added fresh', 'removed b']);
      });
    });

    test('a trash row that cannot be read costs only itself', () async {
      window([a, b]);
      final torn = _Doc('torn', {
        ..._trashRow('torn').data(),
        'payload': {'core': 'text'},
      });
      trash.answers.add(
        _Snapshot([_Doc('broken', const {}), torn, _trashRow('old')]),
      );
      await pumpEventQueue();
      expect(seen, ['removed old']);
    });

    test('a refused trash does not stop the recipes', () {
      window([a, b]);
      trash.answers.addError(StateError('refused'));
      window([a, c], [_removed(b)]);
      expect(errors, isEmpty);
      expect(seen, ['removed b']);
    });

    test('a failed recipe listener is reported', () {
      recipes.answers.addError(StateError('refused'));
      expect(errors, [isA<StateError>()]);
    });

    test('the sync status comes with every answer', () {
      recipes.answers.add(
        _Snapshot(const [], hasPendingWrites: true),
      );
      recipes.answers.add(_Snapshot(const [], isFromCache: true));
      expect(statuses, [(true, false), (false, true)]);
    });

    test('cancelling stops both', () async {
      window([a, b]);
      expect(recipes.answers.hasListener, isTrue);
      expect(trash.answers.hasListener, isTrue);
      await sub.cancel();
      expect(recipes.answers.hasListener, isFalse);
      expect(trash.answers.hasListener, isFalse);
    });
  });
}
