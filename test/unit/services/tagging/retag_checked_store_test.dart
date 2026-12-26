library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/services/auth/local_user_data_registry.dart';
import 'package:butlery/services/tagging/retag_checked_store.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

void main() {
  const store = RetagCheckedStore();
  final readAt = DateTime.utc(2026, 1, 1);

  setUp(() => SharedPreferences.setMockInitialValues({'other': 'keep'}));

  Recipe recipe({String version = '2.4.24', String line = '1 dl mjölk'}) =>
      RecipeFactory.build(id: 'r1', ingredients: [line]).copyWith(
        tagResult: TagResult(
          tags: const {},
          allergenStatus: const {},
          dietaryStatus: const {},
          coverage: 1,
          unknownIngredients: const [],
          generatedAt: readAt,
          generatorVersion: version,
        ),
      );

  test('notes are kept per account', () async {
    await store.write('anna', {'r1': 'a'});
    await store.write('bo', {'r1': 'b'});

    expect(await store.read('anna'), {'r1': 'a'});
    expect(await store.read('bo'), {'r1': 'b'});
    expect(await store.read('cia'), isEmpty);
  });

  test('a stored value that cannot be read reads as empty', () async {
    SharedPreferences.setMockInitialValues({
      '${RetagCheckedStore.keyPrefix}anna': 'inte json',
    });

    expect(await store.read('anna'), isEmpty);
  });

  test('the note changes with the ingredients, the registry time and the '
      'tagger version', () {
    final base = recipe();
    final note = RetagCheckedStore.noteFor(base, readAt);

    expect(RetagCheckedStore.noteFor(base, readAt), note);
    final changed = {
      'ingredients': RetagCheckedStore.noteFor(
        base.copyWith(ingredients: ['1 dl grädde']),
        readAt,
      ),
      'registry time': RetagCheckedStore.noteFor(
        base,
        readAt.add(const Duration(seconds: 1)),
      ),
      'tagger version': RetagCheckedStore.noteFor(
        recipe(version: '99.0.0'),
        readAt,
      ),
    };
    for (final MapEntry(:key, :value) in changed.entries) {
      expect(value, isNot(note), reason: key);
    }
  });

  test('an explicit sign-out clears every account\'s notes', () async {
    await store.write('anna', {'r1': 'a'});
    await store.write('bo', {'r1': 'b'});

    await LocalUserDataRegistry.clearDrafts(
      userId: 'anna',
      reason: DeviceCleanupReason.explicitSignOut,
    );

    expect(await store.read('anna'), isEmpty);
    expect(await store.read('bo'), isEmpty);
    expect((await SharedPreferences.getInstance()).getString('other'), 'keep');
  });
}
