library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/registry_snapshot.dart';
import '../../../infrastructure/mocks/production_mocks.dart'
    show FakePermissionService;

final _t0 = DateTime.utc(2026, 1, 1, 12);
final _t1 = DateTime.utc(2026, 1, 1, 13);

/// Runs [duringLookup] once, while a tagging is looking its lines up.
class _Registry extends FirebaseIngredientRepository {
  _Registry({required super.firestore});

  Future<void> Function()? duringLookup;

  @override
  Future<IngredientData?> findByName(
    String name, {
    String language = 'sv',
  }) async {
    final hook = duringLookup;
    duringLookup = null;
    await hook?.call();
    return super.findByName(name, language: language);
  }
}

void main() {
  late FakeFirebaseFirestore firestore;
  late _Registry registry;
  late TaggingService service;

  Future<void> seed(String id, String swedish, DateTime at) =>
      firestore.collection(FirestoreCollections.ingredients).doc(id).set({
        'id': id,
        'swedish': swedish,
        'english': id,
        'group': 'spice',
        'properties': <String>[],
        'aliasesSv': <String>[],
        'aliasesEn': <String>[],
        'updatedAt': Timestamp.fromDate(at),
      });

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    await seed('a', 'kanel', _t0);
    registry = _Registry(firestore: firestore);
    service = TaggingService(
      lookupService: IngredientLookupService(
        ingredientRepository: registry,
        userIngredientRepository: NoUserIngredients(),
      ),
      permissionService: FakePermissionService(),
    );
  });

  Recipe recipe(String id, {String? version}) {
    final built = RecipeFactory.build(id: id, ingredients: ['kanel']);
    if (version == null) return built;
    return built.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: const {},
        dietaryStatus: const {},
        coverage: 1,
        unknownIngredients: const [],
        generatedAt: _t0,
        generatorVersion: version,
      ),
    );
  }

  final reads = <String, Future<TagResult?> Function(Recipe)>{
    'generateTags': (r) => service.generateTags(r),
    'readTags': (r) => service.readTags(r),
  };

  for (final MapEntry(key: name, value: read) in reads.entries) {
    test('$name stamps the registry time from before the lookups', () async {
      registry.duringLookup = () async {
        await seed('b', 'saffran', _t1);
        await registry.refreshTo(_t1);
      };

      final result = await read(recipe('r1'));

      expect((await registry.readAt())!.isAtSameMomentAs(_t1), isTrue);
      expect(result!.ingredientsAt!.isAtSameMomentAs(_t0), isTrue);
    });
  }

  const newer = ['99.0.0', 'stale-properties@99.0.0'];

  test('a recipe a newer app tagged does not need retagging here', () {
    for (final version in newer) {
      expect(
        service.needsRetagging(recipe('r', version: version)),
        isFalse,
        reason: version,
      );
    }
    expect(service.needsRetagging(recipe('r', version: '0.0.1')), isTrue);
  });

  for (final force in [false, true]) {
    test('retagUserRecipes(forceRetag: $force) leaves what a newer app tagged '
        'alone', () async {
      final saved = <Recipe>[];
      final progress = <(int, int)>[];

      final count = await service.retagUserRecipes(
        userId: 'u1',
        forceRetag: force,
        getRecipes: () async => [
          for (final (i, version) in newer.indexed)
            recipe('newer$i', version: version),
          recipe('old', version: '0.0.1'),
        ],
        saveRecipe: (r) async {
          saved.add(r);
          return true;
        },
        onProgress: (current, total) => progress.add((current, total)),
      );

      expect(saved.map((r) => r.id), ['old']);
      expect(saved.single.tagResult!.generatorVersion, kTagGeneratorVersion);
      expect(count, 1);
      expect(progress, [(1, 1)]);
    });
  }

  test('a run that only finds what is already stored is no failure', () async {
    final stored = TagResult(
      tags: const {},
      allergenStatus: const {},
      dietaryStatus: const {},
      coverage: 1,
      unknownIngredients: const [],
      generatedAt: _t0,
      generatorVersion: kTagGeneratorVersion,
      ingredientsAt: _t1,
    );

    var saves = 0;
    final count = await service.retagUserRecipes(
      userId: 'u1',
      forceRetag: true,
      getRecipes: () async => [recipe('r1').copyWith(tagResult: stored)],
      saveRecipe: (_) async {
        saves++;
        return true;
      },
    );

    expect(count, 0);
    expect(saves, 0);
  });
}
