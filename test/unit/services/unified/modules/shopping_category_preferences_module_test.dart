/// Store → list → default precedence and the store bookkeeping around it.
library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/category_preferences.dart';
import 'package:butlery/models/category_preferences_change.dart';
import 'package:butlery/models/list_category_order.dart';
import 'package:butlery/models/shopping_store.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/interfaces/category_preferences_repository.dart';
import 'package:butlery/services/unified/modules/shopping_category_preferences_module.dart';

class _FakeRepo implements CategoryPreferencesRepository {
  CategoryPreferences? saved;
  final Map<String, ListCategoryOrder> listOrders = {};

  /// When set, reads answer only after the gate opens.
  Completer<void>? gate;

  bool readFails = false;
  int reads = 0;
  int saves = 0;

  bool writesFail = false;

  /// When set, writes complete only after the gate opens, as without a
  /// connection.
  Completer<void>? writeGate;

  /// Firestore lays these over a read, as the phone's own copy has them.
  final List<CategoryPreferencesChange> _unanswered = [];

  Future<void> _write() async {
    if (writesFail) throw Exception('denied');
    await writeGate?.future;
  }

  /// The next account's document; its cache holds nothing of the last one's.
  void switchAccount(CategoryPreferences next) {
    saved = next;
    _unanswered.clear();
  }

  @override
  Future<CategoryPreferences?> getPreferences() async {
    reads++;
    await gate?.future;
    if (readFails) throw Exception('unavailable');
    if (_unanswered.isEmpty) return saved;
    return _unanswered.fold<CategoryPreferences>(
      saved ?? CategoryPreferences(),
      (read, change) => change.applyTo(read),
    );
  }

  @override
  Future<void> savePreferences(CategoryPreferencesChange change) async {
    saves++;
    _unanswered.add(change);
    try {
      await _write();
    } finally {
      _unanswered.remove(change);
    }
    saved = change.applyTo(saved ?? CategoryPreferences());
  }

  @override
  Future<ListCategoryOrder?> getListCategoryOrder(String listId) async {
    final stored = listOrders[listId];
    await gate?.future;
    return stored;
  }

  @override
  Future<void> saveListCategoryOrder(ListCategoryOrder order) async {
    await _write();
    listOrders[order.listId] = order;
  }

  @override
  Future<void> deleteListCategoryOrder(String listId) async {
    await _write();
    listOrders.remove(listId);
  }

  @override
  Future<void> recordGlobalOverride(String itemName, String category) async {}
}

void main() {
  late _FakeRepo repo;
  late ShoppingCategoryPreferencesModule module;

  setUp(() async {
    repo = _FakeRepo();
    module = ShoppingCategoryPreferencesModule(repository: repo);
    await module.load();
  });

  test('with no store the order is the default', () {
    expect(
      module.getEffectiveCategoryOrder('list1'),
      ShoppingCategory.defaultStoreOrder,
    );
  });

  test('a store with an order beats the list order', () async {
    await module.saveListCategoryOrder('list1', ['dairy']);
    final store = (await module.addStore('ICA Maxi'))!;
    await module.saveStoreCategoryOrder(store.id, ['meat', 'dairy']);
    await module.setActiveStore('list1', store.id);

    expect(module.getEffectiveCategoryOrder('list1'), ['meat', 'dairy']);
    expect(
      module.getEffectiveCategoryOrder('list2'),
      ShoppingCategory.defaultStoreOrder,
    );
  });

  test(
    'a store with no order of its own falls back to the list order',
    () async {
      await module.saveListCategoryOrder('list1', ['dairy']);
      final store = (await module.addStore('Willys'))!;
      await module.setActiveStore('list1', store.id);

      expect(module.getEffectiveCategoryOrder('list1'), ['dairy']);
    },
  );

  test('choosing no store goes back to the list order', () async {
    final store = (await module.addStore('Coop'))!;
    await module.saveStoreCategoryOrder(store.id, ['meat']);
    await module.setActiveStore('list1', store.id);
    await module.setActiveStore('list1', null);

    expect(module.activeStoreFor('list1'), isNull);
    expect(
      module.getEffectiveCategoryOrder('list1'),
      ShoppingCategory.defaultStoreOrder,
    );
  });

  test('a blank name adds nothing and a long one is cut', () async {
    expect(await module.addStore('   '), isNull);
    final long = await module.addStore('x' * 100);
    expect(long!.name.length, ShoppingStore.maxNameLength);
  });

  test('the store limit is enforced', () async {
    for (var i = 0; i < ShoppingStore.maxStores; i++) {
      expect(await module.addStore('Butik $i'), isNotNull);
    }
    expect(await module.addStore('En till'), isNull);
    expect(module.stores.length, ShoppingStore.maxStores);
  });

  test('deleting the active store clears it from the list', () async {
    final store = (await module.addStore('ICA'))!;
    await module.setActiveStore('list1', store.id);
    await module.deleteStore(store.id);

    expect(module.stores, isEmpty);
    expect(module.activeStoreFor('list1'), isNull);
    expect(repo.saved!.activeStoreByList['list1'], '');
  });

  test('stores survive a reload from the saved document', () async {
    final store = (await module.addStore('ICA'))!;
    await module.saveStoreCategoryOrder(store.id, ['meat']);
    await module.setActiveStore('list1', store.id);

    final reloaded = ShoppingCategoryPreferencesModule(repository: repo);
    await reloaded.load();
    expect(reloaded.getEffectiveCategoryOrder('list1'), ['meat']);
  });

  test('deleting a store leaves other lists on their own store', () async {
    final a = (await module.addStore('ICA'))!;
    final b = (await module.addStore('Willys'))!;
    await module.setActiveStore('list1', a.id);
    await module.setActiveStore('list2', b.id);
    await module.deleteStore(a.id);

    expect(module.activeStoreFor('list1'), isNull);
    expect(module.activeStoreFor('list2')?.id, b.id);
  });

  test('a store name is trimmed', () async {
    expect((await module.addStore('  ICA  '))!.name, 'ICA');
  });

  group('after a failed read', () {
    late ShoppingCategoryPreferencesModule unread;
    late CategoryPreferences stored;

    setUp(() async {
      final store = (await module.addStore('ICA'))!;
      await module.setActiveStore('list1', store.id);
      await module.setItemCategory('mjölk', 'dairy');
      stored = repo.saved!;
      repo
        ..readFails = true
        ..saves = 0;
      unread = ShoppingCategoryPreferencesModule(repository: repo);
      await unread.load();
    });

    final changes =
        <String, Future<void> Function(ShoppingCategoryPreferencesModule)>{
          'an item category': (m) => m.setItemCategory('smör', 'dairy'),
          'a new store': (m) => m.addStore('Willys'),
          'a removed store': (m) => m.deleteStore('x'),
          'a picked store': (m) => m.setActiveStore('list2', 'x'),
          'a store order': (m) => m.saveStoreCategoryOrder('x', ['meat']),
          'a default order': (m) => m.saveDefaultCategoryOrder(['meat']),
        };
    changes.forEach((name, change) {
      test('$name is not saved over what the user has', () async {
        expect(unread.isLoaded, isFalse);
        await change(unread);

        expect(repo.saves, 0);
        expect(repo.saved, same(stored));
      });

      test('$name reads again first and keeps the rest', () async {
        repo.readFails = false;
        await change(unread);

        expect(repo.saves, 1);
        expect(repo.saved!.stores.map((s) => s.name), contains('ICA'));
        expect(repo.saved!.itemCategoryOverrides['mjölk'], 'dairy');
        expect(repo.saved!.activeStoreByList['list1'], isNotEmpty);
      });
    });

    test('a store that could not be added is reported as refused', () async {
      expect(await unread.addStore('Willys'), isNull);
      expect(unread.stores, isEmpty);
    });

    test('a change during the first read waits for that read', () async {
      final slow = ShoppingCategoryPreferencesModule(repository: repo);
      repo
        ..readFails = false
        ..reads = 0
        ..gate = Completer<void>();
      final loading = slow.load();
      final change = slow.addStore('Willys');
      repo.gate!.complete();
      await loading;
      await change;

      expect(repo.reads, 1);
      expect(repo.saved!.stores.map((s) => s.name), ['ICA', 'Willys']);
    });

    test('a sign-out during the read drops the change', () async {
      repo
        ..readFails = false
        ..gate = Completer<void>();
      final change = unread.addStore('Willys');
      unread.reset();
      repo.gate!.complete();

      expect(await change, isNull);
      expect(repo.saves, 0);
    });
  });

  group('a change that cannot be saved (BUT-2665)', () {
    late ShoppingStore ica;

    setUp(() async {
      ica = (await module.addStore('ICA', listId: 'list1'))!;
      await module.saveListCategoryOrder('list2', ['dairy']);
      repo.writesFail = true;
    });

    test('a new store is refused and not shown', () async {
      expect(await module.addStore('Willys', listId: 'list1'), isNull);
      expect(module.stores.map((s) => s.name), ['ICA']);
      expect(module.activeStoreFor('list1')!.id, ica.id);
    });

    test('a removed store is still there and still picked', () async {
      expect(await module.deleteStore(ica.id), isFalse);
      expect(module.activeStoreFor('list1')!.id, ica.id);
    });

    test('a picked store goes back to the one before', () async {
      expect(await module.setActiveStore('list1', null), isFalse);
      expect(module.activeStoreFor('list1')!.id, ica.id);
    });

    test('a store order goes back', () async {
      expect(await module.saveStoreCategoryOrder(ica.id, ['meat']), isFalse);
      expect(module.stores.single.categoryOrder, isEmpty);
    });

    test('a list order goes back, also when there was none', () async {
      expect(await module.saveListCategoryOrder('list2', ['meat']), isFalse);
      expect(module.getEffectiveCategoryOrder('list2'), ['dairy']);
      expect(await module.saveListCategoryOrder('list3', ['meat']), isFalse);
      expect(
        module.getEffectiveCategoryOrder('list3'),
        ShoppingCategory.defaultStoreOrder,
      );
    });

    test('a list order that could not be removed is kept', () async {
      expect(await module.resetListCategoryOrder('list2'), isFalse);
      expect(module.getEffectiveCategoryOrder('list2'), ['dairy']);
    });

    test('two changes refused while both were waiting leave what is saved '
        '(BUT-2669)', () async {
      repo
        ..writesFail = false
        ..writeGate = Completer<void>();
      final changes = [
        module.addStore('Willys', listId: 'list1').then((s) => s != null),
        module.saveStoreCategoryOrder(ica.id, ['meat']),
      ];
      await pumpEventQueue();
      expect(module.stores.map((s) => s.name), ['ICA', 'Willys']);
      repo.writeGate!.completeError(Exception('denied'));

      expect(await Future.wait(changes), everyElement(isFalse));
      expect(module.stores.single.name, 'ICA');
      expect(module.stores.single.categoryOrder, isEmpty);
      expect(module.activeStoreFor('list1')!.id, ica.id);
    });

    test('two list orders refused while both were waiting leave the saved '
        'one (BUT-2669)', () async {
      repo
        ..writesFail = false
        ..writeGate = Completer<void>();
      final changes = [
        module.saveListCategoryOrder('list2', ['meat']),
        module.saveListCategoryOrder('list2', ['fish']),
        module.saveListCategoryOrder('list3', ['meat']),
        module.resetListCategoryOrder('list3'),
      ];
      await pumpEventQueue();
      repo.writeGate!.completeError(Exception('denied'));

      expect(await Future.wait(changes), everyElement(isFalse));
      expect(module.getEffectiveCategoryOrder('list2'), ['dairy']);
      expect(
        module.getEffectiveCategoryOrder('list3'),
        ShoppingCategory.defaultStoreOrder,
      );
    });

    test('a list order read while a new one waits is what a refusal goes back '
        'to', () async {
      final fresh = ShoppingCategoryPreferencesModule(repository: repo);
      final read = Completer<void>();
      repo
        ..writesFail = false
        ..gate = read
        ..writeGate = Completer<void>();
      final reading = fresh.loadListCategoryOrder('list2');
      final saving = fresh.saveListCategoryOrder('list2', ['meat']);
      read.complete();
      expect(await reading, ['meat']);
      repo.writeGate!.completeError(Exception('denied'));

      expect(await saving, isFalse);
      expect(fresh.getEffectiveCategoryOrder('list2'), ['dairy']);
    });

    test('a refused change does not take a later saved one with it', () async {
      repo
        ..writesFail = false
        ..writeGate = Completer<void>();
      final refused = module.addStore('Willys');
      await pumpEventQueue();
      final refusal = repo.writeGate!;
      repo.writeGate = null;
      expect(await module.saveStoreCategoryOrder(ica.id, ['meat']), isTrue);
      refusal.completeError(Exception('denied'));

      expect(await refused, isNull);
      expect(module.stores.single.categoryOrder, ['meat']);
    });

    test('a change refused after the wait goes back too, and says so', () {
      fakeAsync((async) {
        var told = 0;
        final module = ShoppingCategoryPreferencesModule(
          repository: repo,
          onLateRefusal: () => told++,
        );
        unawaited(module.load());
        async.flushMicrotasks();
        repo
          ..writesFail = false
          ..writeGate = Completer<void>();
        unawaited(module.addStore('Willys'));
        async.elapse(queuedWritePatience);
        expect(module.stores.map((s) => s.name), ['ICA', 'Willys']);

        repo.writeGate!.completeError(Exception('denied'));
        async.flushMicrotasks();
        expect(module.stores.single.name, 'ICA');
        expect(told, 1);
      });
    });

    test('a refusal after a sign-out tells nobody', () {
      fakeAsync((async) {
        var told = 0;
        final module = ShoppingCategoryPreferencesModule(
          repository: repo,
          onLateRefusal: () => told++,
        );
        unawaited(module.load());
        async.flushMicrotasks();
        repo
          ..writesFail = false
          ..writeGate = Completer<void>();
        unawaited(module.addStore('Willys'));
        async.elapse(queuedWritePatience);
        module.reset();
        repo.writeGate!.completeError(Exception('denied'));
        async.flushMicrotasks();

        expect(told, 0);
      });
    });

    test('a new read while a change waits does not hide the change', () async {
      repo
        ..writesFail = false
        ..writeGate = Completer<void>();
      final adding = module.addStore('Willys');
      await module.load();
      expect(module.stores.map((s) => s.name), ['ICA', 'Willys']);

      repo.writeGate!.complete();
      await adding;
      expect(module.stores.map((s) => s.name), ['ICA', 'Willys']);
    });

    test('a change that a new read already had goes away when it is '
        'refused', () async {
      repo
        ..writesFail = false
        ..writeGate = Completer<void>();
      final adding = module.addStore('Willys');
      await module.load();
      expect(module.stores.map((s) => s.name), ['ICA', 'Willys']);

      repo.writeGate!.completeError(Exception('denied'));
      expect(await adding, isNull);
      expect(module.stores.map((s) => s.name), ['ICA']);
    });

    test('a sign-out during the save never brings the old stores or orders '
        'back', () async {
      repo
        ..writesFail = false
        ..writeGate = Completer<void>();
      final changes = [
        module.deleteStore(ica.id),
        module.saveListCategoryOrder('list2', ['meat']),
        module.resetListCategoryOrder('list2'),
      ];
      module.reset();
      repo.writeGate!.completeError(Exception('denied'));

      expect(await Future.wait(changes), everyElement(isFalse));
      expect(module.stores, isEmpty);
      expect(
        module.getEffectiveCategoryOrder('list2'),
        ShoppingCategory.defaultStoreOrder,
      );
    });
  });

  test('a save answered after a sign-out adds nothing to the next account\'s '
      'stores', () async {
    final answer = Completer<void>();
    repo.writeGate = answer;
    final adding = module.addStore('Willys');
    module.reset();
    repo.switchAccount(
      CategoryPreferences(
        stores: const [ShoppingStore(id: 'store_2', name: 'Coop')],
      ),
    );
    await module.load();

    answer.complete();
    await adding;

    expect(module.stores.map((s) => s.name), ['Coop']);
  });

  test('adding a store and picking it is one write and no new read', () async {
    repo.saves = 0;
    await module.addStore('ICA', listId: 'list1');
    expect(repo.saves, 1);
    expect(repo.reads, 1);
    expect(module.activeStoreFor('list1')!.name, 'ICA');
  });

  test('without a connection a change is kept, and the user is not left '
      'waiting', () {
    fakeAsync((async) {
      repo.writeGate = Completer<void>();
      ShoppingStore? added;
      unawaited(module.addStore('ICA').then((s) => added = s));
      async.elapse(queuedWritePatience);

      expect(added?.name, 'ICA');
      expect(module.stores.single.name, 'ICA');
    });
  });

  for (final (name, change)
      in <(String, Future<bool> Function(ShoppingCategoryPreferencesModule))>[
        ('a list order', (m) => m.saveListCategoryOrder('list1', ['meat'])),
        ('a list order reset', (m) => m.resetListCategoryOrder('list1')),
      ]) {
    test('$name without a connection does not keep the user waiting', () {
      fakeAsync((async) {
        repo.writeGate = Completer<void>();
        bool? saved;
        unawaited(change(module).then((s) => saved = s));
        async.elapse(queuedWritePatience);

        expect(saved, isTrue);
      });
    });
  }

  group('a read that outlives a reset (BUT-2510)', () {
    test('the next account loads while the old read still waits', () async {
      final oldRead = Completer<void>();
      repo.gate = oldRead;
      unawaited(module.load());
      module.reset();

      repo.gate = null;
      await module.load();
      expect(module.isLoaded, isTrue);
      oldRead.complete();
    });

    test('a waiting change never lands on the next account', () async {
      final oldRead = Completer<void>();
      module.reset();
      repo
        ..gate = oldRead
        ..saves = 0;
      final change = module.addStore('Willys');
      module.reset();

      repo.gate = null;
      await module.load();
      oldRead.complete();

      expect(await change, isNull);
      expect(module.stores, isEmpty);
      expect(repo.saves, 0);
    });

    test('load does not bring the previous account\'s settings back', () async {
      repo.gate = Completer<void>();
      final stale = module.load();

      module.reset();
      repo.gate!.complete();
      await stale;

      expect(module.isLoaded, isFalse);
    });

    test('a list order read does not put the previous order back', () async {
      await repo.saveListCategoryOrder(
        ListCategoryOrder(listId: 'list1', categoryOrder: const ['dairy']),
      );
      repo.gate = Completer<void>();
      final stale = module.loadListCategoryOrder('list1');

      module.reset();
      repo.gate!.complete();

      expect(await stale, ShoppingCategory.defaultStoreOrder);
      expect(
        module.getEffectiveCategoryOrder('list1'),
        ShoppingCategory.defaultStoreOrder,
      );
    });
  });
}
