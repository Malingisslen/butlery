/// The list of recipes whose stored page text the owner deleted and the server
/// has not yet confirmed: per account, kept in the device storage and in the
/// process, and gone on an explicit sign-out.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/services/offline/deleted_source_texts_store.dart';

const _key = '${DeletedSourceTextsStore.keyPrefix}u1';

Future<List<String>?> _stored() async =>
    (await SharedPreferences.getInstance()).getStringList(_key);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await DeletedSourceTextsStore.clearAll();
  });

  test('an added id is held in this process', () async {
    await const DeletedSourceTextsStore().add('u1', 'r1');

    expect(await const DeletedSourceTextsStore().contains('u1', 'r1'), isTrue);
    expect(await const DeletedSourceTextsStore().contains('u1', 'r2'), isFalse);
  });

  test('an add reaches the device storage', () async {
    await const DeletedSourceTextsStore().add('u1', 'r1');

    expect(await _stored(), ['r1']);
  });

  test('an id in the device storage is read after a restart', () async {
    SharedPreferences.setMockInitialValues({
      _key: ['r1'],
    });

    expect(await const DeletedSourceTextsStore().contains('u1', 'r1'), isTrue);
    expect(await const DeletedSourceTextsStore().contains('u2', 'r1'), isFalse);
  });

  test('only an id added in this process is held in process', () async {
    SharedPreferences.setMockInitialValues({
      _key: ['r1'],
    });
    const store = DeletedSourceTextsStore();
    await store.add('u1', 'r2');

    expect(store.heldInProcess('u1', 'r2'), isTrue);
    expect(store.heldInProcess('u1', 'r1'), isFalse);
    await store.remove('u1', 'r2');
    expect(store.heldInProcess('u1', 'r2'), isFalse);
  });

  test('another account reads nothing', () async {
    await const DeletedSourceTextsStore().add('u1', 'r1');

    expect(await const DeletedSourceTextsStore().contains('u2', 'r1'), isFalse);
  });

  test(
    'remove takes only that id, in memory and in the device storage',
    () async {
      const store = DeletedSourceTextsStore();
      await store.add('u1', 'r1');
      await store.add('u1', 'r2');

      await store.remove('u1', 'r1');

      expect(await store.contains('u1', 'r1'), isFalse);
      expect(await store.contains('u1', 'r2'), isTrue);
      expect(await _stored(), ['r2']);
    },
  );

  test('removing the last id leaves no key behind', () async {
    const store = DeletedSourceTextsStore();
    await store.add('u1', 'r1');

    await store.remove('u1', 'r1');

    expect(await _stored(), isNull);
  });

  test('clearAll empties every account and leaves other keys', () async {
    const store = DeletedSourceTextsStore();
    await store.add('u1', 'r1');
    await store.add('u2', 'r1');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('unrelated', 'kept');

    await DeletedSourceTextsStore.clearAll();

    expect(await store.contains('u1', 'r1'), isFalse);
    expect(await store.contains('u2', 'r1'), isFalse);
    expect(prefs.getKeys(), {'unrelated'});
  });

  test('an id added in this process is held even when the device storage '
      'is wiped under it', () async {
    const store = DeletedSourceTextsStore();
    await store.add('u1', 'r1');
    SharedPreferences.setMockInitialValues({});

    expect(await store.contains('u1', 'r1'), isTrue);
  });
}
