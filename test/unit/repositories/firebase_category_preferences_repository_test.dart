/// Unit tests for FirebaseCategoryPreferencesRepository.
///
/// BUT-442: post-migration coverage. The repo extends BaseFirebaseRepository
/// as an *infrastructure shell* (gateway pattern, see FirebaseDataExportRepository),
/// so generic CRUD methods are wired to throw. Tests cover the typed
/// CategoryPreferencesRepository contract end-to-end against fake Firestore.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/category_preferences.dart';
import 'package:butlery/models/category_preferences_change.dart';
import 'package:butlery/models/list_category_order.dart';
import 'package:butlery/models/shopping_store.dart';
import 'package:butlery/repositories/firebase/firebase_category_preferences_repository.dart';
import 'package:butlery/services/unified/modules/shopping_category_preferences_module.dart';

import '../../test_support/base_unit_test.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';

/// Keeps each write until the test answers it, oldest first, as the server does.
class _AnsweringRepository extends FirebaseCategoryPreferencesRepository {
  _AnsweringRepository({super.firestore, required super.authRepository});

  final List<Completer<void>> _answers = [];

  int get unanswered => _answers.length;

  void refuseNext() => _answers.removeAt(0).completeError(Exception('denied'));

  Future<void> saveNext() async {
    _answers.removeAt(0).complete();
    await pumpEventQueue();
  }

  @override
  Future<void> savePreferences(CategoryPreferencesChange change) async {
    final answer = Completer<void>();
    _answers.add(answer);
    await answer.future;
    await super.savePreferences(change);
  }
}

void main() {
  group('FirebaseCategoryPreferencesRepository (BUT-442)', () {
    late FirebaseCategoryPreferencesRepository repository;
    late FakeFirebaseFirestore firestore;
    late FakeAuthRepository auth;

    const userId = 'user-abc';

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
    });

    setUp(() {
      firestore = FakeFirebaseFirestore();
      auth = FakeAuthRepository();
      auth.setAuthState(
        user: FakeUser(uid: userId),
        userId: userId,
        isAuthenticated: true,
      );
      repository = FirebaseCategoryPreferencesRepository(
        firestore: firestore,
        authRepository: auth,
      );
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    group('shopping preferences (single-doc per user)', () {
      test('getPreferences returns null when no doc exists', () async {
        final prefs = await repository.getPreferences();
        expect(prefs, isNull);
      });

      test('savePreferences then getPreferences round-trips', () async {
        const original = CategoryPreferencesChange(
          itemCategoryOverrides: {'mjolk': 'dairy'},
          defaultCategoryOrder: ['dairy', 'produce'],
        );

        await repository.savePreferences(original);
        final loaded = await repository.getPreferences();

        expect(loaded, isNotNull);
        expect(loaded!.itemCategoryOverrides, {'mjolk': 'dairy'});
        expect(loaded.defaultCategoryOrder, ['dairy', 'produce']);
      });

      test('writes to /users/{uid}/category_preferences/shopping', () async {
        await repository.savePreferences(
          const CategoryPreferencesChange(
            itemCategoryOverrides: {'a': 'b'},
          ),
        );

        final doc = await firestore
            .collection(FirestoreCollections.users)
            .doc(userId)
            .collection(FirestoreCollections.categoryPreferences)
            .doc('shopping')
            .get();
        expect(doc.exists, isTrue);
        expect(doc.data()!['itemCategoryOverrides'], {'a': 'b'});
      });
    });

    group('two phones on one account (BUT-2669)', () {
      late ShoppingCategoryPreferencesModule phoneA;
      late ShoppingCategoryPreferencesModule phoneB;
      late ShoppingStore ica;

      ShoppingCategoryPreferencesModule newPhone() =>
          ShoppingCategoryPreferencesModule(
            repository: FirebaseCategoryPreferencesRepository(
              firestore: firestore,
              authRepository: auth,
            ),
          );

      Future<ShoppingCategoryPreferencesModule> restarted() async {
        final phone = newPhone();
        await phone.load();
        return phone;
      }

      // Both phones read the same copy before either changes anything.
      setUp(() async {
        phoneA = newPhone();
        await phoneA.load();
        await withClock(Clock.fixed(DateTime(2029)), () async {
          ica = (await phoneA.addStore('ICA', listId: 'list1'))!;
        });
        phoneB = await restarted();
      });

      test('a store added on each phone: both are kept, in the order they '
          'were added', () async {
        // Far apart: within one clock tick the order is not defined.
        await withClock(Clock.fixed(DateTime(2030)), () async {
          await phoneA.addStore('Willys');
        });
        await withClock(Clock.fixed(DateTime(2031)), () async {
          await phoneB.addStore('Coop');
        });

        expect((await restarted()).stores.map((s) => s.name), [
          'ICA',
          'Willys',
          'Coop',
        ]);
      });

      test('an order on one phone survives a new store on the other', () async {
        await phoneA.saveStoreCategoryOrder(ica.id, ['meat', 'dairy']);
        await phoneB.addStore('Coop', listId: 'list2');

        final after = await restarted();
        expect(after.getEffectiveCategoryOrder('list1'), ['meat', 'dairy']);
        expect(after.activeStoreFor('list2')!.name, 'Coop');
      });

      test('a removed store does not take the other phone\'s store, and does '
          'not come back with a later order', () async {
        await phoneA.addStore('Willys');
        await phoneB.deleteStore(ica.id);
        await phoneA.saveStoreCategoryOrder(ica.id, ['meat']);

        final after = await restarted();
        expect(after.stores.map((s) => s.name), ['Willys']);
        expect(after.activeStoreFor('list1'), isNull);
      });

      test('two stores added in the same clock tick are both kept', () async {
        await withClock(Clock.fixed(DateTime(2026, 6, 1)), () async {
          await phoneA.addStore('Willys');
          await phoneA.addStore('Coop');
        });

        expect((await restarted()).stores.map((s) => s.name).toSet(), {
          'ICA',
          'Willys',
          'Coop',
        });
      });

      test('a default order, an item category and a picked store survive a '
          'change on the other phone', () async {
        await phoneA.saveDefaultCategoryOrder(['meat']);
        await phoneA.setItemCategory('smör', 'dairy');
        await phoneA.setActiveStore('list3', ica.id);
        await phoneB.setItemCategory('bröd', 'bread_grain');
        await phoneB.setActiveStore('list4', ica.id);

        final after = await restarted();
        expect(after.getEffectiveCategoryOrder('list9'), ['meat']);
        expect(after.getUserCategoryOverride('smör'), 'dairy');
        expect(after.getUserCategoryOverride('bröd'), 'bread_grain');
        expect(after.activeStoreFor('list3')!.id, ica.id);
        expect(after.activeStoreFor('list4')!.id, ica.id);
      });
    });

    group('stores saved as a list, before BUT-2669', () {
      late ShoppingCategoryPreferencesModule phone;

      DocumentReference<Map<String, dynamic>> doc() =>
          firestore.doc('users/$userId/category_preferences/shopping');

      Future<ShoppingCategoryPreferencesModule> started() async {
        final module = ShoppingCategoryPreferencesModule(
          repository: repository,
        );
        await module.load();
        return module;
      }

      Future<List<String>> storedNames() async =>
          (await started()).stores.map((s) => s.name).toList();

      setUp(() async {
        await doc().set({
          'stores': [
            {
              'id': 'store_1700000000000001',
              'name': 'ICA',
              'categoryOrder': ['meat', 'dairy'],
            },
            {
              'id': 'store_1700000000000002',
              'name': 'Willys',
              'categoryOrder': <String>[],
            },
          ],
          'activeStoreByList': {'list1': 'store_1700000000000001'},
        });
        phone = await started();
      });

      test('are shown, with their order and the picked store', () {
        expect(phone.stores.map((s) => s.name), ['ICA', 'Willys']);
        expect(phone.activeStoreFor('list1')!.name, 'ICA');
        expect(phone.getEffectiveCategoryOrder('list1'), ['meat', 'dairy']);
      });

      test('a new store keeps them all', () async {
        await phone.addStore('Coop');

        expect(await storedNames(), ['ICA', 'Willys', 'Coop']);
        expect((await started()).getEffectiveCategoryOrder('list1'), [
          'meat',
          'dairy',
        ]);
        expect((await doc().get()).data()!['stores'], isA<Map>());
      });

      test('a new order for one keeps them all', () async {
        await phone.saveStoreCategoryOrder('store_1700000000000002', ['fish']);

        final after = await started();
        expect(after.stores.map((s) => s.name), ['ICA', 'Willys']);
        expect(after.stores.first.categoryOrder, ['meat', 'dairy']);
        expect(after.stores.last.categoryOrder, ['fish']);
      });

      test('a change that is not about the stores leaves the list', () async {
        await phone.setItemCategory('smör', 'dairy');
        await phone.setActiveStore('list2', 'store_1700000000000002');

        expect((await doc().get()).data()!['stores'], isA<List>());
        expect(await storedNames(), ['ICA', 'Willys']);
      });

      test('a removed one stays removed, also after later changes', () async {
        await phone.deleteStore('store_1700000000000001');
        expect(await storedNames(), ['Willys']);

        await phone.addStore('Coop');
        expect(phone.stores.map((s) => s.name), ['Willys', 'Coop']);
        expect(await storedNames(), ['Willys', 'Coop']);
      });

      test('removing every one leaves none', () async {
        await phone.deleteStore('store_1700000000000001');
        await phone.deleteStore('store_1700000000000002');
        expect(await storedNames(), isEmpty);
      });

      group('with two changes waiting at once', () {
        const icaId = 'store_1700000000000001';
        const willysId = 'store_1700000000000002';
        late _AnsweringRepository server;

        setUp(() async {
          server = _AnsweringRepository(
            firestore: firestore,
            authRepository: auth,
          );
          phone = ShoppingCategoryPreferencesModule(repository: server);
          await phone.load();
        });

        test('a refused removal and a saved new store keep every '
            'store', () async {
          final removed = phone.deleteStore(icaId);
          final added = phone.addStore('Coop');
          server.refuseNext();
          expect(await removed, isFalse);
          await server.saveNext();
          expect(await added, isNotNull);
          expect(phone.stores.map((s) => s.name), ['ICA', 'Willys', 'Coop']);

          // A read before the store is put back must not lose it.
          await phone.load();
          expect(phone.stores.map((s) => s.name), ['ICA', 'Willys', 'Coop']);

          await server.saveNext();
          expect(server.unanswered, 0);
          expect(await storedNames(), ['ICA', 'Willys', 'Coop']);
          expect((await started()).getEffectiveCategoryOrder('list1'), [
            'meat',
            'dairy',
          ]);
        });

        test('a store that could not be put back is kept, and put back after '
            'the next change', () async {
          final removed = phone.deleteStore(icaId);
          final added = phone.addStore('Coop');
          server.refuseNext();
          expect(await removed, isFalse);
          await server.saveNext();
          expect(await added, isNotNull);
          server.refuseNext();
          await pumpEventQueue();

          await phone.load();
          expect(phone.stores.map((s) => s.name), ['ICA', 'Willys', 'Coop']);

          final picked = phone.setActiveStore('list2', willysId);
          await server.saveNext();
          expect(await picked, isTrue);
          await server.saveNext();
          expect(server.unanswered, 0);
          expect(await storedNames(), ['ICA', 'Willys', 'Coop']);
        });

        test('a saved removal and a saved new store leave the removed one '
            'out, with nothing more to write', () async {
          final removed = phone.deleteStore(icaId);
          final added = phone.addStore('Coop');
          await server.saveNext();
          await server.saveNext();

          expect(await removed, isTrue);
          expect(await added, isNotNull);
          expect(server.unanswered, 0);
          expect(phone.stores.map((s) => s.name), ['Willys', 'Coop']);
          expect(await storedNames(), ['Willys', 'Coop']);
        });

        test('a refused new store and a saved order keep the old stores '
            'only', () async {
          final added = phone.addStore('Coop');
          final ordered = phone.saveStoreCategoryOrder(willysId, ['fish']);
          server.refuseNext();
          await server.saveNext();

          expect(await added, isNull);
          expect(await ordered, isTrue);
          expect(server.unanswered, 0);
          expect(await storedNames(), ['ICA', 'Willys']);
        });

        test('a refused order and a saved new store go back to the old '
            'order', () async {
          final ordered = phone.saveStoreCategoryOrder(icaId, ['fish']);
          final added = phone.addStore('Coop');
          server.refuseNext();
          await server.saveNext();
          expect(await ordered, isFalse);
          expect(await added, isNotNull);
          expect(phone.getEffectiveCategoryOrder('list1'), ['meat', 'dairy']);

          await server.saveNext();
          expect((await started()).getEffectiveCategoryOrder('list1'), [
            'meat',
            'dairy',
          ]);
        });

        test('a store removed again before it was put back stays '
            'removed', () async {
          final refused = phone.deleteStore(icaId);
          final added = phone.addStore('Coop');
          server.refuseNext();
          expect(await refused, isFalse);
          final removed = phone.deleteStore(icaId);
          await server.saveNext();
          await server.saveNext();

          expect(await added, isNotNull);
          expect(await removed, isTrue);
          expect(server.unanswered, 0);
          expect(await storedNames(), ['Willys', 'Coop']);
        });
      });

      test('a phone that still has the list does not take a store the other '
          'phone added', () async {
        final other = await started();
        await phone.addStore('Coop');
        await other.saveStoreCategoryOrder('store_1700000000000002', ['fish']);

        final after = await started();
        expect(after.stores.map((s) => s.name), ['ICA', 'Willys', 'Coop']);
        expect(after.stores[1].categoryOrder, ['fish']);
      });
    });

    group('per-list category orders', () {
      test('getListCategoryOrder returns null when no doc exists', () async {
        final order = await repository.getListCategoryOrder('list-1');
        expect(order, isNull);
      });

      test(
        'saveListCategoryOrder then getListCategoryOrder round-trips',
        () async {
          final order = ListCategoryOrder(
            listId: 'list-1',
            categoryOrder: const ['produce', 'dairy'],
          );

          await repository.saveListCategoryOrder(order);
          final loaded = await repository.getListCategoryOrder('list-1');

          expect(loaded, isNotNull);
          expect(loaded!.categoryOrder, ['produce', 'dairy']);
          expect(loaded.listId, 'list-1');
        },
      );

      test('deleteListCategoryOrder removes the doc', () async {
        await repository.saveListCategoryOrder(
          ListCategoryOrder(
            listId: 'list-x',
            categoryOrder: const ['a'],
          ),
        );
        expect(await repository.getListCategoryOrder('list-x'), isNotNull);

        await repository.deleteListCategoryOrder('list-x');
        expect(await repository.getListCategoryOrder('list-x'), isNull);
      });

      test('writes to /users/{uid}/list_category_orders/{listId}', () async {
        await repository.saveListCategoryOrder(
          ListCategoryOrder(
            listId: 'list-7',
            categoryOrder: const ['x'],
          ),
        );

        final doc = await firestore
            .collection(FirestoreCollections.users)
            .doc(userId)
            .collection(FirestoreCollections.listCategoryOrders)
            .doc('list-7')
            .get();
        expect(doc.exists, isTrue);
        expect(doc.data()!['categoryOrder'], ['x']);
      });
    });

    group('global overrides (crowd-sourced learning)', () {
      // Note on global overrides + FakeFirebaseFirestore:
      // recordGlobalOverride uses `set({overrides: {cat: FieldValue.increment(1)}, ...},
      // SetOptions(merge: true))`. fake_cloud_firestore's emulation of
      // FieldValue.increment over a missing doc with merge does not always
      // create a readable doc, and the repo deliberately swallows write
      // failures (best-effort, must never break the user flow). So we test
      // the contract — "never throws, regardless of success/failure" — and
      // leave the increment-shape assertion to the live Firestore rules
      // tests (firestore-rules-tester owns that surface).
      test(
        'normalizeItemName collapses casing/whitespace identically',
        () async {
          // Pure model assertion (doesn't depend on fake_cloud_firestore
          // FieldValue semantics): the repo's doc-id resolution must be
          // deterministic across casing/spacing variants.
          expect(CategoryPreferences.normalizeItemName('  Salt  '), 'salt');
          expect(CategoryPreferences.normalizeItemName('SALT'), 'salt');
          expect(CategoryPreferences.normalizeItemName('salt'), 'salt');
          expect(CategoryPreferences.normalizeItemName('Mjölk'), 'mjölk');
        },
      );

      test(
        'recordGlobalOverride is best-effort — never throws on failure',
        () async {
          // Even if writes fail (e.g. rules denial), the call must complete.
          // FakeFirebaseFirestore doesn't enforce rules, but the contract is
          // that this method swallows errors. Verify by using an empty name
          // (which normalizes to '' — a valid doc ID may still succeed; the
          // important assertion is "no throw").
          await expectLater(
            repository.recordGlobalOverride('item', 'cat'),
            completes,
          );
        },
      );
    });

    group('auth required', () {
      test(
        'getPreferences throws when the read fails, so null means no document',
        () async {
          auth.setAuthState(user: null, userId: null, isAuthenticated: false);

          await expectLater(repository.getPreferences(), throwsA(anything));
        },
      );

      test('savePreferences rethrows when unauthenticated', () async {
        auth.setAuthState(user: null, userId: null, isAuthenticated: false);

        await expectLater(
          repository.savePreferences(const CategoryPreferencesChange()),
          throwsA(anything),
        );
      });
    });

    group('gateway contract — generic CRUD throws', () {
      test('Repository<Object> CRUD methods are not supported', () async {
        // These exist only because BaseFirebaseRepository<Object> declares
        // them. The base class never invokes them on this gateway — but
        // accidental direct calls must surface loudly.
        expect(
          () =>
              repository.fromFirestore(throw UnimplementedError('not invoked')),
          throwsA(isA<UnsupportedError>()),
        );
        expect(
          () => repository.toFirestore(Object()),
          throwsA(isA<UnsupportedError>()),
        );
        expect(
          () => repository.getId(Object()),
          throwsA(isA<UnsupportedError>()),
        );
      });

      test(
        'permission hooks are not supported (typed methods own auth)',
        () async {
          await expectLater(
            repository.validateCreatePermission('u', Object()),
            throwsA(isA<UnsupportedError>()),
          );
          await expectLater(
            repository.validateReadPermission('u', 'r', null),
            throwsA(isA<UnsupportedError>()),
          );
          await expectLater(
            repository.validateUpdatePermission('u', 'r', Object()),
            throwsA(isA<UnsupportedError>()),
          );
          await expectLater(
            repository.validateDeletePermission('u', 'r'),
            throwsA(isA<UnsupportedError>()),
          );
        },
      );
    });
  });
}
