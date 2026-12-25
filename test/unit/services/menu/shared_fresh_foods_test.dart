/// Which fresh foods two dishes can share, read over the committed copy of
/// the ingredient registry, and when "Delar X med Y" may be said (BUT-2542).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/ingredient_match_service.dart';
import 'package:butlery/services/menu/shared_fresh_foods.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';

import '../../../import_gate/tag_gate.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockLookup extends Mock implements IngredientLookupService {}

Recipe _recipe(String title, List<String> rows) => Recipe(
  core: RecipeCore(
    id: title,
    title: title,
    description: '',
    ingredients: rows,
    instructions: const ['step'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late IngredientMatchService service;

  setUpAll(() async {
    final tagger = await buildTagger();
    service = IngredientMatchService(
      lookupService: tagger.lookup,
      ingredientRepository: tagger.repository,
    );
  });

  setUp(() async {
    await GetIt.instance.reset();
    ServiceLocator.initialize(DIContainer());
    final auth = _MockAuthRepository();
    when(() => auth.currentUserId).thenReturn('u');
    GetIt.instance.registerSingleton<AuthRepository>(auth);
  });

  tearDown(() => GetIt.instance.reset());

  Future<Set<String>> foodsOf(List<String> rows) async {
    final byId = await service.freshFoodsOf([_recipe('R', rows)]);
    return byId['R']?.values.toSet() ?? const {};
  }

  for (final (row, name) in const [
    ('200 g färsk spenat', 'spenat'),
    ('2 dl grädde', 'grädde'),
    ('1 dl crème fraiche', 'crème fraiche'),
    ('1/2 kruka färsk koriander', 'koriander'),
    ('1 vitkålshuvud', 'vitkål'),
    ('2 kvistar färsk timjan', 'timjan'),
    ('2 dl crème fraiche, gärna lätt', 'crème fraiche'),
    ('250 g champinjoner', 'champinjon'),
  ]) {
    test('"$row" can be shared', () async {
      expect(await foodsOf([row]), {name});
    });
  }

  for (final row in const [
    '400 g kycklingfilé',
    '500 g nötfärs',
    '400 g laxfilé',
    '1 gul lök',
    '2 vitlöksklyftor',
    '3 dl syrad grädde',
    '2 dl lätt crème fraiche paprika & chili',
    'timjan',
    '1 dl majs',
    '4 potatisar',
    '3 morötter',
    '3 dl mjölk',
    '50 g smör',
    '4 ägg',
    '1 avokado',
    '1 tsk koriander',
    '400 g fryst spenat',
    '1 burk krossade tomater',
    'grädde eller crème fraiche',
  ]) {
    test('"$row" is no food to share', () async {
      expect(await foodsOf([row]), isEmpty);
    });
  }

  test(
    'a lookup that failed is tried again, and costs no other dish',
    () async {
      final tagger = await buildTagger();
      final lookup = _MockLookup();
      var hasFailed = false;
      when(() => lookup.lookupFromRaw(any())).thenAnswer((call) {
        if (hasFailed) {
          return tagger.lookup.lookupFromRaw(
            call.positionalArguments.first as List<String>,
          );
        }
        hasFailed = true;
        throw StateError('no registry');
      });
      final flaky = IngredientMatchService(
        lookupService: lookup,
        ingredientRepository: tagger.repository,
      );
      final recipes = [
        _recipe('A', ['200 g spenat']),
        _recipe('B', ['1 kruka persilja']),
      ];
      expect((await flaky.freshFoodsOf(recipes)).keys, ['B']);
      expect((await flaky.freshFoodsOf(recipes)).keys, ['A', 'B']);
    },
  );

  test('fresh and plain parsley are the same bunch', () async {
    final foods = await service.freshFoodsOf([
      _recipe('A', ['1 dl hackad färsk persilja']),
      _recipe('B', ['1 kruka persilja']),
    ]);
    expect(foods['A']!.keys, foods['B']!.keys);
  });

  group('what is said', () {
    final linssoppa = _recipe('Linssoppa', const []);
    final paj = _recipe('Spenatpaj', const []);
    final tacos = _recipe('Tacos', const []);
    const foods = {
      'Linssoppa': {'spenat': 'spenat'},
      'Spenatpaj': {'gradde': 'grädde', 'spenat': 'spenat'},
      'Tacos': {'koriander': 'koriander'},
    };

    test('one food and the other dish', () {
      expect(
        SharedFreshFoods.sharedBy(paj, [paj, linssoppa, tacos], foods),
        const SharedFood(food: 'spenat', dishTitle: 'Linssoppa'),
      );
    });

    test('nothing once that dish is gone, and never the dish itself', () {
      expect(SharedFreshFoods.sharedBy(paj, [paj, tacos], foods), isNull);
      expect(SharedFreshFoods.sharedBy(tacos, [paj, linssoppa], foods), isNull);
    });
  });

  test('a dish is the second with a food, never the third', () {
    const both = {'spenat': 'spenat', 'gradde': 'grädde'};
    bool pair(Map<String, int> counts) =>
        SharedFreshFoods.makesAPair(both, counts);
    expect(pair(const {}), isFalse);
    expect(pair(const {'spenat': 1}), isTrue);
    expect(pair(const {'spenat': 2}), isFalse);
    expect(pair(const {'spenat': 1, 'gradde': 2}), isFalse);
    expect(SharedFreshFoods.makesAPair(null, const {'spenat': 1}), isFalse);
  });
}
