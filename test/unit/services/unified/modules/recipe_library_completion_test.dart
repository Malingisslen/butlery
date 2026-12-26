/// BUT-2707: a device without the recipes gets the whole library, not only
/// the most recently changed ones the live listener covers, and an ordinary
/// start costs no more reads than the listener alone.
library;

// ignore_for_file: subtype_of_sealed_class, must_be_immutable

import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe_window.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/services/unified/modules/cache_optimization.dart';
import 'package:butlery/services/unified/modules/recipe_cache_module.dart';
import 'package:butlery/services/unified/modules/recipe_library_completion.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../test_support/base_unit_test.dart';

const _uid = 'anna';

typedef _Json = Map<String, dynamic>;

Recipe _recipe(String id, int minute, [String title = 'old']) =>
    RecipeFactory.build(
      id: id,
      title: title,
      createdBy: _uid,
      updatedAt: DateTime(2026, 1, 1, 0, minute),
    );

/// What Firestore would bill for the recipes: each document handed over, and
/// one for a query that finds none.
class _Bill {
  _Bill({this.thirdAnswer});
  int reads = 0;
  int queries = 0;

  /// The third query, the second page of older recipes, waits for this.
  final Future<void>? thirdAnswer;
}

class _Firestore extends Fake implements FirebaseFirestore {
  _Firestore(this._inner, this._bill);
  final FirebaseFirestore _inner;
  final _Bill _bill;

  @override
  CollectionReference<_Json> collection(String path) =>
      _Collection(_inner.collection(path), _bill);
}

class _Document extends Fake implements DocumentReference<_Json> {
  _Document(this._inner, this._bill);
  final DocumentReference<_Json> _inner;
  final _Bill _bill;

  @override
  CollectionReference<_Json> collection(String path) =>
      _Collection(_inner.collection(path), _bill);
}

class _Collection extends _Counted implements CollectionReference<_Json> {
  _Collection(CollectionReference<_Json> super.inner, super._bill)
    : _collection = inner,
      super(counts: inner.id == 'recipes');
  final CollectionReference<_Json> _collection;

  @override
  DocumentReference<_Json> doc([String? path]) =>
      _Document(_collection.doc(path), _bill);
}

class _Counted extends Fake implements Query<_Json> {
  _Counted(this._inner, this._bill, {required this.counts});
  final Query<_Json> _inner;
  final _Bill _bill;
  final bool counts;

  _Counted _next(Query<_Json> query) => _Counted(query, _bill, counts: counts);

  @override
  Query<_Json> limit(int limit) => _next(_inner.limit(limit));
  @override
  Query<_Json> orderBy(Object field, {bool descending = false}) =>
      _next(_inner.orderBy(field, descending: descending));
  @override
  Query<_Json> startAfterDocument(DocumentSnapshot<Object?> snapshot) =>
      _next(_inner.startAfterDocument(snapshot));
  @override
  Query<_Json> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) => _next(
    isGreaterThanOrEqualTo == null
        ? _inner.where(field, whereIn: whereIn)
        : _inner.where(field, isGreaterThanOrEqualTo: isGreaterThanOrEqualTo),
  );

  @override
  Future<QuerySnapshot<_Json>> get([GetOptions? options]) async {
    final found = await _inner.get(options);
    if (counts) {
      _bill
        ..queries += 1
        ..reads += max(1, found.docs.length);
      if (_bill.queries == 3) await _bill.thirdAnswer;
    }
    return found;
  }

  @override
  Stream<QuerySnapshot<_Json>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    if (counts) _bill.queries++;
    return _inner.snapshots(includeMetadataChanges: includeMetadataChanges).map(
      (snapshot) {
        if (counts) {
          _bill.reads += snapshot.docChanges
              .where((c) => c.type != DocumentChangeType.removed)
              .length;
        }
        return snapshot;
      },
    );
  }
}

/// A device: its cache outlives [stop], as an app that is closed.
class _Phone {
  _Phone(this.server);
  FirebaseFirestore server;
  final cache = _DamageableCache();
  Map<String, String> onScreen = {};
  int redraws = 0;
  late RecipeCacheModule module;

  Future<_Bill> start({Future<void>? thirdAnswer}) async {
    final bill = _Bill(thirdAnswer: thirdAnswer);
    if (GetIt.instance.isRegistered<RecipeRepository>()) {
      await GetIt.instance.unregister<RecipeRepository>();
    }
    GetIt.instance.registerSingleton<RecipeRepository>(
      FirebaseRecipeRepository(
        firestore: _Firestore(server, bill),
        authRepository: FakeAuthRepository()
          ..setAuthState(user: FakeUser(), userId: _uid, isAuthenticated: true),
      ),
    );
    module = RecipeCacheModule(
      cacheHelper: cache,
      getCurrentUserId: () => _uid,
      setError: (_) {},
      notifyListeners: () {},
      onRecipeUpdated: (recipe) => onScreen[recipe.id] = recipe.title,
      onRecipesLoaded: (recipes) {
        redraws++;
        onScreen.addAll({for (final r in recipes) r.id: r.title});
      },
      onRecipeRemoved: onScreen.remove,
    );
    onScreen = {
      for (final r in await module.initializeCache()) r.id: r.title,
    };
    await module.startFirebaseSync();
    await settle();
    return bill;
  }

  Future<void> settle() => pumpEventQueue(times: 300);

  Future<void> stop() async {
    await settle();
    await module.dispose();
  }

  /// What the module does once a day.
  Future<void> cleanCache() async {
    final timer = CacheOptimization.startPeriodicCleanup(
      cleanupInterval: const Duration(milliseconds: 1),
      cacheHelper: cache,
      getCurrentUserId: () => _uid,
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    timer.cancel();
    await settle();
  }
}

class _DamageableCache extends FakeJsonCacheHelper {
  final damaged = <String>{};

  @override
  Future<Map<String, dynamic>?> loadJson(String key) async =>
      damaged.contains(key) ? null : await super.loadJson(key);

  @override
  Future<int> saveJsonBatch(Map<String, Map<String, dynamic>> items) {
    damaged.removeAll(items.keys);
    return super.saveJsonBatch(items);
  }
}

void main() {
  setUpAll(() async => BaseUnitTest.setupUnit());
  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  group('through the repository', () {
    late FakeFirebaseFirestore server;
    late _Phone phone;

    setUp(() {
      server = FakeFirebaseFirestore();
      phone = _Phone(server);
    });
    tearDown(() => phone.module.dispose());

    CollectionReference<_Json> recipes() =>
        server.collection('users').doc(_uid).collection('recipes');

    Future<void> save(int from, int to, {int at = 0, String title = 'old'}) =>
        Future.wait([
          for (var i = from; i < to; i++)
            recipes()
                .doc('r$i')
                .set(_recipe('r$i', at + i, title).toFirestore()),
        ]);

    for (final (library, newPhone) in [
      (99, 99),
      (100, 101),
      (300, 300),
      (1000, 1000),
    ]) {
      test('$library recipes: a new phone gets all for $newPhone reads, and '
          'the next start asks for nothing extra', () async {
        await save(0, library);

        final first = await phone.start();
        expect(phone.onScreen, hasLength(library));
        expect(await phone.module.getCachedRecipeCount(), library);
        expect(first.reads, newPhone);
        await phone.stop();

        final second = await phone.start();
        expect(second.queries, 1, reason: 'the listener alone');
        expect(second.reads, min(library, 100));
        expect(phone.onScreen, hasLength(library));
      });
    }

    test('the list on screen is rebuilt once a page', () async {
      await save(0, 600);
      await phone.start();
      expect(phone.redraws, 2);
    });

    test('ninety changed elsewhere cost nothing extra', () async {
      await save(0, 300);
      await phone.start();
      await phone.stop();
      await save(0, 90, at: 1000, title: 'new');

      final bill = await phone.start();
      expect(bill.queries, 1);
      expect(phone.onScreen.values.where((t) => t == 'new'), hasLength(90));
    });

    test('recipes deleted elsewhere cost nothing extra', () async {
      await save(0, 300);
      await phone.start();
      await phone.stop();
      for (var i = 290; i < 300; i++) {
        await recipes().doc('r$i').delete();
      }
      expect((await phone.start()).queries, 1);
    });

    test('more changed than the listener covers: only those are read, though '
        'their times are older than the newest one here', () async {
      await save(0, 400);
      await save(399, 400, at: 9000);
      await phone.start();
      await phone.stop();
      // Every recipe retagged on a phone whose clock is behind.
      await save(0, 240, at: 5000, title: 'new');

      final bill = await phone.start();
      expect(
        [for (var i = 0; i < 240; i++) phone.onScreen['r$i']],
        everyElement('new'),
      );
      // The listener's hundred, the other 141 changed, and the ninety-nine
      // unchanged ones the last window held.
      expect(bill.reads, 100 + 141 + 99);
    });

    for (final (library, otherPhone) in [
      (100, 101),
      (300, 300),
      (1000, 1000),
    ]) {
      test(
        'all $library retagged elsewhere: $otherPhone reads, once',
        () async {
          await save(0, library);
          await phone.start();
          await phone.stop();
          // A new server with the outcome: the fake is slow to overwrite many.
          phone.server = server = FakeFirebaseFirestore();
          await save(0, library, at: 5000, title: 'new');

          expect((await phone.start()).reads, otherPhone);
          expect(phone.onScreen.values.toSet(), {'new'});
          await phone.stop();
          expect((await phone.start()).queries, 1);
        },
      );
    }

    test('all retagged on this phone, one by one, ask for nothing', () async {
      await save(0, 150);
      final bill = await phone.start();
      final before = bill.queries;
      for (var i = 0; i < 150; i++) {
        await save(i, i + 1, at: 5000, title: 'new');
      }
      await phone.settle();
      expect(bill.queries, before);
    });

    test('the daily cleanup takes no own recipe, so no start after it reads '
        'more', () async {
      await save(0, 150);
      // Accepted by the app, and stored by older versions of it.
      await recipes().doc('r3').update({'core.createdBy': null});
      await phone.start();
      for (var day = 0; day < 2; day++) {
        await phone.cleanCache();
        await phone.stop();
        expect((await phone.start()).queries, 1);
        expect(phone.onScreen, hasLength(150));
      }
    });

    test('a damaged recipe the cleanup removes is read again, once', () async {
      await save(0, 150);
      await phone.start();
      phone.cache.damaged.add('r3');
      await phone.cleanCache();
      expect(await phone.cache.getAllKeys(), hasLength(149));
      await phone.stop();

      expect((await phone.start()).reads, 150);
      expect(phone.onScreen, hasLength(150));
      await phone.cleanCache();
      await phone.stop();
      expect((await phone.start()).queries, 1);
    });

    test('the damage is also repaired without a restart', () async {
      await save(0, 150);
      await phone.start();
      phone.cache.damaged.add('r3');
      await phone.cleanCache();
      await save(149, 150, at: 5000);
      await phone.settle();
      expect(await phone.cache.getAllKeys(), hasLength(150));
    });

    test('signed out and in again, everything is read once more', () async {
      await save(0, 150);
      await phone.start();
      phone.module.onAuthStateChanged(null);
      await phone.settle();
      expect(await phone.cache.getAllKeys(), isEmpty);
      await phone.stop();

      await phone.start();
      expect(phone.onScreen, hasLength(150));
    });

    test('signed out halfway through the first read, everything is read at '
        'the next sign-in', () async {
      await save(0, 400);
      final lastPage = Completer<void>();
      await phone.start(thirdAnswer: lastPage.future);
      expect(await phone.cache.getAllKeys(), hasLength(350));

      // As the sign-out does: the device is emptied while the service lives.
      phone.module.stopLibraryCompletion();
      await phone.cache.clear();
      lastPage.complete();
      await phone.settle();
      expect(await phone.cache.getAllKeys(), isEmpty);
      await phone.stop();

      await phone.start();
      expect(phone.onScreen, hasLength(400));
    });
  });

  group('one run', () {
    late FakeJsonCacheHelper cache;
    late String? signedIn;
    late Set<String> unsent;
    late Map<String, String> onScreen;
    late RecipeLibraryCompletion run;
    late List<int?> asked;

    RecipeLibraryCompletion start([FakeJsonCacheHelper? on]) =>
        run = RecipeLibraryCompletion(
          userId: _uid,
          getCurrentUserId: () => signedIn,
          cache: on ?? cache,
          hasUnsentWrite: (id) async => unsent.contains(id),
          onLoaded: (recipes) =>
              onScreen.addAll({for (final r in recipes) r.id: r.title}),
        );

    setUp(() {
      cache = FakeJsonCacheHelper();
      signedIn = _uid;
      unsent = {};
      onScreen = {};
      asked = [];
      start();
    });

    /// A full window, newest first, over what [pages] answers.
    RecipeWindow window(
      Map<String, int?> updatedAt,
      Stream<List<Recipe>> Function() pages,
    ) => RecipeWindow(
      updatedAt: updatedAt,
      isFull: true,
      older: ({downTo}) {
        asked.add(downTo);
        return pages();
      },
    );

    final page = [_recipe('a', 1), _recipe('b', 2)];
    Stream<List<Recipe>> both() => Stream.value(page);
    Stream<List<Recipe>> halfway() async* {
      yield [page.first];
      throw StateError('no connection');
    }

    Future<bool> marked() async =>
        RecipeWindowMark.fromJson(await cache.loadNote()) != null;

    test('an interrupted read leaves no mark and is done again', () async {
      run.onWindow(window({'x': 9}, halfway));
      await pumpEventQueue();
      expect(onScreen.keys, ['a']);
      expect(await marked(), isFalse);

      start().onWindow(window({'x': 9}, both));
      await pumpEventQueue();
      expect(onScreen.keys, ['a', 'b']);
      expect(await marked(), isTrue);
    });

    test('an interrupted gap is read again from where it was', () async {
      run.onWindow(window({'x': 9}, both));
      run.onWindow(window({'y': 20}, halfway));
      run.onWindow(window({'z': 30}, both));
      await pumpEventQueue();
      expect(asked, [null, 9, 9]);
    });

    test('a server that keeps failing is asked three times', () async {
      for (var i = 0; i < 5; i++) {
        run.onWindow(window({'x': i}, halfway));
      }
      await pumpEventQueue();
      expect(asked, hasLength(RecipeLibraryCompletion.maxFailedReads));
      expect(await marked(), isFalse);
    });

    test('another account while a page is on its way gets none of it, and '
        'no more pages are asked for', () async {
      final arrives = Completer<void>();
      var pages = 0;
      run.onWindow(
        window({'x': 9}, () async* {
          pages++;
          await arrives.future;
          yield page;
          pages++;
          yield page;
        }),
      );
      await pumpEventQueue();
      signedIn = 'bo';
      arrives.complete();
      await pumpEventQueue();
      expect(pages, 1);
      expect(onScreen, isEmpty);
      expect(await cache.getAllKeys(), isEmpty);
      expect(await marked(), isFalse);
    });

    test('the same account signed in anew does not get the old run', () async {
      final arrives = Completer<void>();
      run.onWindow(
        window({'x': 9}, () async* {
          await arrives.future;
          yield page;
        }),
      );
      await pumpEventQueue();
      run.cancel();
      arrives.complete();
      await pumpEventQueue();
      expect(await cache.getAllKeys(), isEmpty);
    });

    test('a recipe with an unsent edit keeps the edit', () async {
      unsent.add('a');
      run.onWindow(window({'x': 9}, both));
      await pumpEventQueue();
      expect(onScreen.keys, ['b']);
      expect(await cache.getAllKeys(), ['b']);
      expect(await marked(), isTrue);
    });

    test('one changed or deleted meanwhile is not put back', () async {
      final arrives = Completer<void>();
      run.onWindow(
        window({'x': 9}, () async* {
          await arrives.future;
          yield page;
        }),
      );
      await pumpEventQueue();
      run.touch('a');
      arrives.complete();
      await pumpEventQueue();
      expect(onScreen.keys, ['b']);
      expect(await cache.getAllKeys(), ['b']);
    });

    test('a window whose recipes were not saved moves no mark', () async {
      run.waitFor(Future.value(false));
      run.onWindow(window({'x': 9}, both));
      run.onWindow(window({'y': 10}, both));
      await pumpEventQueue();
      expect(asked, isEmpty);
      expect(await marked(), isFalse);
    });

    test('a device that cannot save asks for nothing', () async {
      start(_FullDevice()).onWindow(window({'x': 9}, both));
      await pumpEventQueue();
      expect(asked, isEmpty);
    });

    test('a page only part saved moves no mark', () async {
      final device = _FullDevice(notesFit: true);
      start(device).onWindow(window({'x': 9}, both));
      await pumpEventQueue();
      expect(onScreen, isEmpty);
      expect(RecipeWindowMark.fromJson(await device.loadNote()), isNull);
    });
  });

  group('RecipeWindowMark', () {
    RecipeWindow window(Map<String, int?> updatedAt, {bool isFull = true}) =>
        RecipeWindow(
          updatedAt: updatedAt,
          isFull: isFull,
          older: ({downTo}) => const Stream.empty(),
        );
    const mark = RecipeWindowMark(
      updatedAt: {'a': 30, 'b': 20, 'c': 10},
      isFull: true,
    );

    test('reaches a window that ends in a recipe it has', () {
      expect(mark.reaches(window({'n': 40, 'a': 30, 'b': 20})), isTrue);
    });

    test('reaches one that ends at or below its floor', () {
      expect(mark.reaches(window({'a': 30, 'c': 10, 'd': 9})), isTrue);
      expect(mark.reaches(window({'a': 30, 'b': 20, 'd': 10})), isTrue);
    });

    test('not one that ends in a changed or unknown recipe', () {
      expect(mark.reaches(window({'n': 50, 'c': 40})), isFalse);
      expect(mark.reaches(window({'a': 30, 'late': 11})), isFalse);
      expect(mark.reaches(window({'a': 30, 'b': null})), isFalse);
    });

    test('a window with room left is the whole library', () {
      expect(mark.reaches(window({'n': 50}, isFull: false)), isTrue);
    });

    test('a mark of a whole library has no floor', () {
      const whole = RecipeWindowMark(updatedAt: {'a': 30}, isFull: false);
      expect(whole.floor, isNull);
      expect(whole.reaches(window({'n': 40, 'old': 5})), isFalse);
      expect(whole.reaches(window({'n': 40, 'a': 30})), isTrue);
    });

    test('comes back from the device, in order', () {
      final back = RecipeWindowMark.fromJson(mark.toJson())!;
      expect(back.sameAs(mark), isTrue);
      expect(back.floor, 10);
      expect(RecipeWindowMark.fromJson(const {}), isNull);
      expect(RecipeWindowMark.fromJson(null), isNull);
    });
  });
}

class _FullDevice extends FakeJsonCacheHelper {
  _FullDevice({this.notesFit = false});
  final bool notesFit;

  @override
  Future<bool> saveNote(Map<String, dynamic> note) async =>
      notesFit && await super.saveNote(note);
  @override
  Future<int> saveJsonBatch(Map<String, Map<String, dynamic>> items) async => 0;
}
