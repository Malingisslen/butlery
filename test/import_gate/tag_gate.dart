/// The tag half of the import gate: every recipe the gate imports is tagged as
/// the app tags it (its lines looked up in the committed copy of the
/// ingredient registry, then the real tagger) and read as the app reads it,
/// through [AllergenVerdict].
///
/// `test/evaluation/tag_scorecard_eval_test.dart` hands the tagger finished
/// registry rows, so a line the lookup misreads cannot fail there. Here the
/// line is the one the import produced.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../infrastructure/mocks/production_mocks.dart'
    show FakePermissionService;
import 'gate_scoring.dart';

class _NoUserIngredients extends Mock implements UserIngredientRepository {}

class ImportedRecipe {
  final String corpus;
  final GoldRecipe gold;
  final Recipe recipe;
  const ImportedRecipe(this.corpus, this.gold, this.recipe);

  String get id => '$corpus/${gold.id}';
  Set<String> get goldAllergens => {
    for (final i in gold.ingredients) ?i.allergen,
  };
}

/// What a gold allergen label rules out in a diet. Meat carries no label in
/// the gold, so a meat dish is not checked here.
const _ruledOut = {
  'vegetarisk': {'fisk', 'skaldjur'},
  'vegansk': {'fisk', 'skaldjur', 'mjölk', 'ägg'},
};

class TagGateScore {
  int recipes = 0;

  /// Labelled allergens, and the ones the app shows as CONTAINS.
  int labelled = 0;
  int found = 0;

  /// Labelled allergens, or diets the labels rule out, the app shows as FREE,
  /// and recipes with any FREE while one of their lines is unknown.
  final falseFree = <String>[];

  /// Labelled allergens the app shows as UNKNOWN.
  final undecided = <String>[];

  /// Imported lines, and the ones whose every name the registry knows.
  int lines = 0;
  int knownLines = 0;
  final unknownNames = <String>{};

  /// EU allergens shown as FREE over all recipes. Falls when lines stop being
  /// recognised and when an allergen is claimed where there is none.
  int freeVerdicts = 0;

  Map<String, num> get measured => {
    'found': found,
    'knownLines': knownLines,
    'freeVerdicts': freeVerdicts,
  };

  List<String> problems(Map<String, num> floors) => [
    for (final m in measured.entries)
      if (floors[m.key] == null)
        'taggar: golvet "${m.key}" saknas i floors.json'
      else if (m.value < floors[m.key]!)
        'taggar: ${m.key} sjönk till ${m.value} (golv ${floors[m.key]})',
    for (final f in falseFree)
      'taggar: $f visas som FRI. Falskt fria ska vara noll.',
  ];

  String report(Map<String, num> floors) =>
      '''
### Taggar på de importerade recepten

| Mått | Värde |
|---|---|
| Recept | $recipes |
| Märkta allergener som visas som INNEHÅLLER | $found/$labelled (golv ${floors['found']}) |
| Falskt fria | ${falseFree.length} (tak 0) |
| Rader registret känner igen | $knownLines/$lines (golv ${floors['knownLines']}) |
| EU-allergener som visas som FRI | $freeVerdicts/${recipes * AllergenConfig.euAllergens.length} (golv ${floors['freeVerdicts']}) |

${undecided.isEmpty ? '' : 'Visas som OKÄND: ${undecided.join('; ')}\n'}Namn registret saknar: ${(unknownNames.toList()..sort()).join(', ')}
''';
}

Map<String, num> readTagFloors(File f) =>
    ((jsonDecode(f.readAsStringSync()) as Map<String, dynamic>)['tags']
            as Map<String, dynamic>)
        .cast<String, num>();

/// Over the registry copy in
/// `scripts/crf/data` (`test/tools/ingredient_snapshot_test.dart` keeps it
/// equal to the registry's own file). The copy holds no prices, so [pricePerKilo]
/// (ingredient id to kronor) adds them for a test that needs them.
Future<
  ({
    IngredientLookupService lookup,
    IngredientRepository repository,
    TaggingService tagger,
  })
>
buildTagger({Map<String, double> pricePerKilo = const {}}) async {
  final firestore = FakeFirebaseFirestore();
  final rows =
      jsonDecode(
            File(
              'scripts/crf/data/firebase_ingredients.json',
            ).readAsStringSync(),
          )
          as List;
  for (final row in rows.cast<Map<String, dynamic>>()) {
    await firestore
        .collection(FirestoreCollections.ingredients)
        .doc(row['id'] as String)
        .set({
          ...row,
          'avgPriceSek': ?pricePerKilo[row['id']],
        });
  }
  final repo = FirebaseIngredientRepository(firestore: firestore);
  await repo.initialize();
  final registry = IngredientRegistryService(ingredientRepository: repo);
  await registry.enrichFromFirestore();
  final lookup = IngredientLookupService(
    ingredientRepository: repo,
    userIngredientRepository: _NoUserIngredients(),
    registry: () => registry,
  );
  return (
    lookup: lookup,
    repository: repo,
    tagger: TaggingService(
      lookupService: lookup,
      permissionService: FakePermissionService(),
    ),
  );
}

Future<TagGateScore> scoreTags(List<ImportedRecipe> imported) async {
  final (:lookup, repository: _, :tagger) = await buildTagger();
  final score = TagGateScore();
  for (final i in imported) {
    final tags = await tagger.generateTags(i.recipe);
    if (tags == null) throw StateError('${i.id}: ingen taggning');
    final recipe = i.recipe.copyWith(tagResult: tags);
    score.recipes++;

    final read = await lookup.lookupFromRaw(i.recipe.core.ingredients);
    score
      ..lines += read.lines.length
      ..knownLines += read.lines.where((l) => l.known).length
      ..unknownNames.addAll(read.unmatched);

    TriState allergen(String key) =>
        AllergenVerdict.forAllergen(recipe, key).effective;
    for (final key in i.goldAllergens) {
      score.labelled++;
      switch (allergen(key)) {
        case TriState.contains:
          score.found++;
        case TriState.free:
          score.falseFree.add('${i.id}: $key');
        case TriState.unknown:
          score.undecided.add('${i.id}: $key');
      }
    }
    for (final MapEntry(key: diet, value: against) in _ruledOut.entries) {
      if (i.goldAllergens.any(against.contains) &&
          AllergenVerdict.forDietary(recipe, diet).effective == TriState.free) {
        score.falseFree.add('${i.id}: $diet');
      }
    }
    final free = AllergenConfig.euAllergens
        .where((a) => allergen(a.key) == TriState.free)
        .length;
    score.freeVerdicts += free;
    if (free > 0 && read.lines.any((l) => !l.known)) {
      score.falseFree.add('${i.id}: $free allergener trots en okänd rad');
    }
  }
  return score;
}
