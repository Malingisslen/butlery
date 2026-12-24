import 'dart:convert';

import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/pending_import_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _url = 'https://recept.se/kanelbullar';
const _page = 'Kanelbullar\nDeg\n5 dl mjölk\nBaka i 225 grader.';

/// Each key with a state, going round all of them.
Map<String, TriState> _everyState(Iterable<String> keys) => {
  for (final (i, key) in keys.indexed)
    key: TriState.values[i % TriState.values.length],
};

Recipe _imported() => Recipe(
  core: RecipeCore(
    id: 'r1',
    title: 'Kanelbullar',
    description: 'Mjuka bullar',
    portions: 24,
    timeMinutes: 90,
    prepTimeMinutes: 30,
    cookTimeMinutes: 60,
    ingredients: const ['5 dl mjölk', '2 dl socker'],
    structuredIngredients: const [
      RecipeIngredient(
        amount: 5,
        unit: 'dl',
        name: 'mjölk',
        raw: '5 dl mjölk',
        section: 'Deg',
        ingredientId: 'mjolk',
      ),
      RecipeIngredient(
        amount: 2,
        unit: 'dl',
        name: 'socker',
        note: 'fint',
        raw: '2 dl socker',
        section: 'Fyllning',
      ),
    ],
    instructions: const ['Värm mjölken.', 'Bred på fyllningen.'],
    instructionSections: const ['Deg', 'Fyllning'],
    mealType: 'Bakning',
    sourceUrl: _url,
    sourceAuthor: 'Anna',
    sourceText: _page,
    sourceArtefact: SourceArtefact(
      type: SourceArtefactType.url,
      payload: _url,
      fetchedAt: DateTime(2026, 12, 24, 10),
    ),
    imageUrls: const ['https://recept.se/bulle.jpg'],
    cuisine: 'Svenskt',
    difficulty: 'Lätt',
    createdAt: DateTime(2026, 12, 24, 10),
    updatedAt: DateTime(2026, 12, 24, 10, 5),
    createdBy: 'alice',
    tagResult: TagResult(
      tags: const {'bakning'},
      allergenStatus: _everyState(AllergenConfig.allKeys),
      dietaryStatus: _everyState(DietaryConfig.allKeys),
      coverage: 0.5,
      unknownIngredients: const ['socker'],
      generatedAt: DateTime(2026, 12, 24, 10),
      generatorVersion: 'v9',
      configRevision: 12,
    ),
  ),
  type: RecipeType.personal,
);

void main() {
  const aliceKey = '${PendingImportStore.keyPrefix}alice';
  const bobKey = '${PendingImportStore.keyPrefix}bob';

  late String? signedIn;
  late PendingImportStore store;

  PendingImportStore open() =>
      PendingImportStore(currentUserId: () => signedIn);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    signedIn = 'alice';
    store = open();
  });

  test('nothing saved reads as null', () async {
    expect(await store.load(), isNull);
  });

  test('a running link comes back with its restarts', () async {
    await store.saveRunning(_url);
    var kept = await open().load() as PendingRunning;
    expect((kept.url, kept.restarts), (_url, 0));

    await store.saveRunning('recept.se/kanelbullar', restarts: 2);
    kept = await open().load() as PendingRunning;
    expect((kept.url, kept.restarts), (_url, 2));
  });

  test('what is not a web link is not saved', () async {
    for (final input in [
      '',
      'bara text',
      'file:///etc/passwd',
      'https://a.se/1 och mer',
      'https://a.se/${'x' * PendingImportStore.maxUrlLength}',
    ]) {
      await store.saveRunning(input);
      expect(await store.load(), isNull, reason: input);
    }
  });

  test('a read recipe comes back whole', () async {
    final recipe = _imported();
    await store.saveRunning(_url);
    expect(await store.saveReady(recipe, ['Vaniljkräm']), isTrue);

    final kept = await open().load() as PendingReady;
    expect(kept.relatedNames, ['Vaniljkräm']);

    final core = kept.recipe.core;
    expect(core.sourceUrl, _url);
    expect(core.sourceText, _page);
    expect(core.sourceArtefact, recipe.core.sourceArtefact);
    expect(core.structuredIngredients, recipe.core.structuredIngredients);
    expect(core.structuredIngredients!.map((i) => i.section), [
      'Deg',
      'Fyllning',
    ]);
    expect(core.alignedInstructionSections, ['Deg', 'Fyllning']);
    expect(
      core.tagResult!.allergenStatus,
      _everyState(AllergenConfig.allKeys),
    );
    expect(core.tagResult!.dietaryStatus, _everyState(DietaryConfig.allKeys));
    expect(core.tagResult!.coverage, 0.5);
    // Every other field: the fields above are the ones a lossy form drops.
    expect(
      jsonDecode(jsonEncode(kept.recipe.toDeviceJson())),
      jsonDecode(jsonEncode(recipe.toDeviceJson())),
    );
  });

  test('clear forgets the import', () async {
    await store.saveReady(_imported(), const []);
    await store.clear();

    expect(await store.load(), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
  });

  group('accounts', () {
    test('another account sees nothing and the entry is deleted', () async {
      await store.saveReady(_imported(), const []);

      signedIn = 'bob';

      expect(await store.load(), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(aliceKey), isFalse);
    });

    test('with nobody signed in the entry is hidden, not deleted', () async {
      await store.saveRunning(_url);

      signedIn = null;
      expect(await store.load(), isNull);
      expect(await store.saveReady(_imported(), const []), isFalse);
      await store.clear();

      signedIn = 'alice';
      expect(await store.load(), isA<PendingRunning>());
    });

    test('a save under way when the account changes is dropped', () async {
      for (final next in [null, 'bob']) {
        signedIn = 'alice';
        final slow = PendingImportStore(
          currentUserId: () => signedIn,
          preferences: () async {
            final prefs = await SharedPreferences.getInstance();
            signedIn = next;
            return prefs;
          },
        );

        expect(await slow.saveReady(_imported(), const []), isFalse);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getKeys(), isEmpty, reason: '$next');
      }
    });
  });

  test('an entry that cannot be read is deleted', () async {
    for (final raw in [
      'not json',
      '[]',
      '{}',
      '{"url":"file:///x","restarts":0}',
      '{"recipe":{"core":{"ingredients":5}}}',
    ]) {
      SharedPreferences.setMockInitialValues({aliceKey: raw});

      expect(await store.load(), isNull, reason: raw);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty, reason: raw);
    }
  });

  test('storage that fails is reported as not saved, never thrown', () async {
    final broken = PendingImportStore(
      currentUserId: () => 'alice',
      preferences: () async => throw StateError('no storage'),
    );

    expect(await broken.saveReady(_imported(), const []), isFalse);
    await broken.saveRunning(_url);
    expect(await broken.load(), isNull);
    await broken.clear();
  });

  test('clearAll removes every account\'s import and nothing else', () async {
    SharedPreferences.setMockInitialValues({
      aliceKey: '{"url":"$_url","restarts":0}',
      bobKey: '{"url":"$_url","restarts":0}',
      'unrelated_setting': 'keep',
    });

    await PendingImportStore.clearAll();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'unrelated_setting'});
  });
}
