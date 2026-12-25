/// BUT-2483: which corrections an account has sent is kept on the phone as
/// hashes, since a list of what someone corrects about allergens says something
/// about them.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/services/auth/local_user_data_registry.dart';
import 'package:butlery/services/tagging/sent_food_corrections_store.dart';

const _store = SentFoodCorrectionsStore();
const _correction = {
  'name': 'vetemjöl',
  'kind': 'allergen',
  'target': 'gluten',
  'direction': 'contains->free',
};

Future<List<String>> _storedFor(String uid) async =>
    (await SharedPreferences.getInstance()).getStringList(
      '${SentFoodCorrectionsStore.keyPrefix}$uid',
    ) ??
    const [];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('an added correction is known, for that account only', () async {
    expect(await _store.contains('u1', _correction), isFalse);

    await _store.add('u1', _correction);

    expect(await _store.contains('u1', _correction), isTrue);
    expect(await _store.contains('u2', _correction), isFalse);
  });

  test('the order of the fields does not matter, their values do', () async {
    await _store.add('u1', _correction);

    final reordered = {
      for (final key in _correction.keys.toList().reversed)
        key: _correction[key]!,
    };
    expect(await _store.contains('u1', reordered), isTrue);
    expect(
      await _store.contains('u1', {..._correction, 'target': 'ägg'}),
      isFalse,
    );
  });

  test('nothing readable is stored', () async {
    await _store.add('u1', _correction);

    final stored = (await _storedFor('u1')).join();
    expect(stored, matches(RegExp(r'^[0-9a-f]{64}$')));
    final prefs = await SharedPreferences.getInstance();
    final everything = [
      for (final key in prefs.getKeys()) '$key ${prefs.get(key)}',
    ].join();
    for (final word in ['vetemjöl', 'gluten', 'allergen', 'free']) {
      expect(everything, isNot(contains(word)));
    }
  });

  test('the oldest goes first above the cap', () async {
    Map<String, String> nth(int i) => {'name': 'vara $i'};
    for (var i = 0; i <= SentFoodCorrectionsStore.maxKept; i++) {
      await _store.add('u1', nth(i));
    }

    expect(await _storedFor('u1'), hasLength(SentFoodCorrectionsStore.maxKept));
    expect(await _store.contains('u1', nth(0)), isFalse);
    expect(await _store.contains('u1', nth(1)), isTrue);
    expect(
      await _store.contains('u1', nth(SentFoodCorrectionsStore.maxKept)),
      isTrue,
    );
  });

  test('a list that cannot be read answers "not sent"', () async {
    SharedPreferences.setMockInitialValues({
      '${SentFoodCorrectionsStore.keyPrefix}u1': 3,
    });

    expect(await _store.contains('u1', _correction), isFalse);
  });

  test('clearAll empties every account and leaves other keys', () async {
    SharedPreferences.setMockInitialValues({'unrelated': 'keep'});
    await _store.add('u1', _correction);
    await _store.add('u2', _correction);

    await SentFoodCorrectionsStore.clearAll();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'unrelated'});
  });

  test('the list goes on an explicit sign-out, not an automatic one', () async {
    await _store.add('u1', _correction);

    await LocalUserDataRegistry.clearDrafts(
      userId: 'u1',
      reason: DeviceCleanupReason.automaticSignOut,
    );
    expect(await _store.contains('u1', _correction), isTrue);

    await LocalUserDataRegistry.clearDrafts(
      userId: 'u1',
      reason: DeviceCleanupReason.explicitSignOut,
    );
    expect(await _store.contains('u1', _correction), isFalse);
  });
}
