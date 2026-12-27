/// BUT-2709: the last guard over the server's tagging on a content save.
///
/// fake_cloud_firestore merges a map into the stored one where Firestore
/// replaces it, so a field a save drops from `tagResult` is read from the
/// recipe the write was built from, not from the fake.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/repositories/firebase/modules/recipe_revision_operations.dart';

import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';

const _uid = 'test-user-123';
final _created = DateTime(2026, 10, 8, 12);
final _staleAt = DateTime(2026, 10, 9, 12);

void main() {
  late FakeFirebaseFirestore fake;
  late FirebaseRecipeRepository repository;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() {
    fake = FakeFirebaseFirestore();
    final auth = FakeAuthRepository()
      ..setAuthState(user: FakeUser(), userId: _uid, isAuthenticated: true);
    repository = FirebaseRecipeRepository(
      firestore: fake,
      authRepository: auth,
    );
  });

  DocumentReference<Map<String, dynamic>> doc() =>
      fake.collection('users').doc(_uid).collection('recipes').doc('r1');

  Future<Map<String, dynamic>> core() async =>
      (await doc().get()).data()!['core'] as Map<String, dynamic>;

  TagResult tagged(
    String version, {
    required String tag,
    int minute = 0,
    DateTime? ingredientsAt,
    DateTime? staleAt,
  }) => TagResult(
    tags: {tag},
    allergenStatus: const {},
    dietaryStatus: const {},
    coverage: 1,
    unknownIngredients: const [],
    generatedAt: _created.add(Duration(minutes: minute)),
    generatorVersion: version,
    ingredientsAt: ingredientsAt,
    staleAt: staleAt,
  );

  Recipe recipe(
    String title,
    TagResult tagResult, {
    List<String> ingredients = const ['2 dl linser'],
  }) => Recipe(
    core: RecipeCore(
      id: 'r1',
      title: title,
      description: '',
      mealType: 'Middag',
      ingredients: ingredients,
      instructions: const ['Koka'],
      createdAt: _created,
      updatedAt: _created,
      createdBy: _uid,
      tagResult: tagResult,
    ),
    type: RecipeType.personal,
    rev: 0,
  );

  Future<void> seed(TagResult stored) =>
      doc().set({...recipe('Gryta', stored).toFirestore(), 'rev': 0});

  final saves = <String, Future<void> Function(Recipe)>{
    'update': (r) => repository.update(r),
    'updateAtRevision': (r) => repository.updateAtRevision(r, expectedRev: 0),
  };

  for (final MapEntry(key: name, value: save) in saves.entries) {
    group(name, () {
      test('an older tagger over the same rows keeps the newer result and '
          'saves the title', () async {
        await seed(tagged('99.0.0', tag: 'nyare'));

        await save(
          recipe('Ny titel', tagged('2.4.24', tag: 'äldre', minute: 1)),
        );

        final after = await core();
        expect(after['title'], 'Ny titel');
        expect(after['tagResult']['generatorVersion'], '99.0.0');
        expect(after['tagResult']['tags'], ['nyare']);
      });

      test('over changed rows the older tagger\'s result is written', () async {
        await seed(tagged('99.0.0', tag: 'nyare'));

        await save(
          recipe(
            'Gryta',
            tagged('2.4.24', tag: 'äldre', minute: 1),
            ingredients: const ['2 dl mjölk'],
          ),
        );

        final after = await core();
        expect(after['tagResult']['generatorVersion'], '2.4.24');
        expect(after['tagResult']['tags'], ['äldre']);
      });

      test('the outdated mark stays on a result made from older '
          'ingredients', () async {
        await seed(
          tagged('stale-properties@2.4.24', tag: 'gammal', staleAt: _staleAt),
        );

        await save(
          recipe(
            'Ny titel',
            tagged(
              '2.4.24',
              tag: 'ny',
              minute: 1,
              ingredientsAt: _staleAt.subtract(const Duration(seconds: 1)),
            ),
          ),
        );

        final after = await core();
        expect(after['title'], 'Ny titel');
        expect(after['tagResult']['tags'], ['ny']);
        expect(
          after['tagResult']['generatorVersion'],
          'stale-properties@2.4.24',
        );
        expect(after['tagResult']['staleAt'], Timestamp.fromDate(_staleAt));
      });

      test('a newer tagger\'s marked result stays as it is under an older '
          'one', () async {
        await seed(
          tagged('stale-properties@99.0.0', tag: 'nyare', staleAt: _staleAt),
        );
        final before = (await core())['tagResult'];

        await save(
          recipe('Ny titel', tagged('2.4.24', tag: 'äldre', minute: 1)),
        );

        final after = await core();
        expect(after['title'], 'Ny titel');
        expect(after['tagResult'], before);
      });

      test('a result made from ingredients as new as the change clears the '
          'mark', () async {
        await seed(
          tagged('stale-properties@2.4.24', tag: 'gammal', staleAt: _staleAt),
        );

        await save(
          recipe(
            'Gryta',
            tagged('2.4.24', tag: 'ny', minute: 1, ingredientsAt: _staleAt),
          ),
        );

        final after = await core();
        expect(after['tagResult']['generatorVersion'], '2.4.24');
        expect(after['tagResult']['tags'], ['ny']);
      });
    });
  }

  test('the write that clears the mark carries no staleAt', () {
    final operations = RecipeRevisionOperations(
      firestore: fake,
      toFirestore: (r) => r.toFirestore(),
      checkOwner: (_) async {},
    );

    final patch = operations.contentPatch(
      recipe(
        'Gryta',
        tagged('2.4.24', tag: 'ny', minute: 1, ingredientsAt: _staleAt),
      ),
      recipe(
        'Gryta',
        tagged('stale-properties@2.4.24', tag: 'gammal', staleAt: _staleAt),
      ),
    );

    final written = patch['core.tagResult'] as Map<String, dynamic>;
    expect(written['generatorVersion'], '2.4.24');
    expect(written.containsKey('staleAt'), isFalse);
  });

  test(
    'a marked save sent again after its answer was lost counts as done',
    () async {
      await seed(
        tagged('stale-properties@2.4.24', tag: 'gammal', staleAt: _staleAt),
      );
      final edit = recipe('Ny titel', tagged('2.4.24', tag: 'ny', minute: 1));

      expect(await repository.updateAtRevision(edit, expectedRev: 0), 1);
      final once = await core();
      expect(once['tagResult']['generatorVersion'], 'stale-properties@2.4.24');

      expect(await repository.updateAtRevision(edit, expectedRev: 0), 1);
      expect(await core(), once);
    },
  );
}
