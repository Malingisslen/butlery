import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/ingredient_match_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import '../../import_gate/tag_gate.dart';

class _MockLookup extends Mock implements IngredientLookupService {}

class _MockAuthRepository extends Mock implements AuthRepository {}

Recipe _recipe(List<String> rows) => Recipe(
  core: RecipeCore(
    id: rows.join('|'),
    title: 'R',
    description: '',
    ingredients: rows,
    instructions: const ['step'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

/// BUT-2637: the match over the committed copy of the ingredient registry,
/// since a mocked lookup cannot show which entry a row really lands on.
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

  Future<Set<String>> keys(String row) => service.keysForNames([row]);

  group('a row saying it is not the ordinary product', () {
    for (final (special, ordinary) in const [
      ('2 dl mjölk (laktosfri)', '2 dl mjölk'),
      ('2 dl laktosfri mjölk', '2 dl mjölk'),
      ('Alpro yoghurt', 'yoghurt'),
      ('Planti yoghurt', 'yoghurt'),
      ('Naturli smör', 'smör'),
      ('Violife ost', 'ost'),
      ('laktosfritt smör', 'smör'),
      ('laktosreducerad mjölk', 'mjölk'),
      ('laktosfri kvarg', 'kvarg'),
      ('Valio grädde', 'grädde'),
      ('grädde (växtbaserad)', 'grädde'),
      ('400 g pasta (glutenfri)', '400 g pasta'),
      ('choklad (mjölkfri)', 'choklad'),
      ('majonnäs (vegansk)', 'majonnäs'),
      ('laktosfri mjölk och smör', 'smör'),
      ('veganmajonnäs', 'majonnäs'),
      ('vegomajonnäs', 'majonnäs'),
      ('vegokvarg', 'kvarg'),
      ('laktosfri-mjölk', 'mjölk'),
      ('lactosefree milk', 'mjölk'),
      ('glutenfripasta', 'pasta'),
      ('äggfri majonnäs', 'ägg'),
      ('ärtgrädde', 'grädde'),
      ('risgrädde', 'grädde'),
      ('quinoamjölk', 'mjölk'),
      ('mjölk (havre)', 'mjölk'),
      ('grädde (soja)', 'grädde'),
      ('mjölk (ev. laktosfri)', 'mjölk'),
      ('veganmajonnäs (glutenfri)', 'glutenfri majonnäs'),
      ('laktosfri vegokvarg', 'laktosfri kvarg'),
      ('vegokvarg (laktosfri)', 'laktosfri kvarg'),
      ('veganyoghurt (laktosfri)', 'laktosfri yoghurt'),
      ('vegokorv (glutenfri)', 'glutenfri korv'),
      ('Flora Plant (glutenfri)', 'glutenfritt smör'),
      ('laktosfri risgrädde', 'laktosfri grädde'),
      ('vetefrimjöl', 'vetemjöl'),
      ('vetefri-pasta', 'pasta'),
      ('eggfree mayonnaise', 'majonnäs'),
      ('lf-mjölk', 'mjölk'),
      ('gf-pasta', 'pasta'),
      ('Alpro-yoghurt', 'yoghurt'),
      ('låglaktosmjölk', 'mjölk'),
      ('glutenfritortilla', 'tortilla'),
      ('jordnötsfripesto', 'pesto'),
      ('Alpro yoghurt med mandel', 'yoghurt'),
      ('Alpro yoghurt kokos', 'yoghurt'),
      ('Alpro yoghurt mandelsmak', 'yoghurt'),
      ('gluten- och laktosfri pasta', 'laktosfri pasta'),
      ('gluten och laktosfri pasta', 'laktosfri pasta'),
      ('gluten/laktosfri pasta', 'laktosfri pasta'),
      ('laktos- och glutenfri yoghurt', 'glutenfri yoghurt'),
      ('laktos-, gluten- och äggfri yoghurt', 'gluten- och äggfri yoghurt'),
      ('mjölk- och äggfri majonnäs', 'äggfri majonnäs'),
      ('majonnäs fri från ägg och mjölk', 'äggfri majonnäs'),
      ('pasta utan gluten och ägg', 'glutenfri pasta'),
      ('gluten- and dairy-free pasta', 'glutenfri pasta'),
      ('bröd utan socker och gluten', 'bröd'),
      ('gluten- och sockerfri müsli', 'sockerfri müsli'),
      ('gluten och sockerfri müsli', 'sockerfri müsli'),
      ('mjölk- och sockerfri choklad', 'sockerfri choklad'),
      ('gluten- och jästfritt bröd', 'jästfritt bröd'),
      ('gluten, laktos och äggfri kaka', 'laktosfri äggfri kaka'),
      ('gluten, mjölk och äggfri kaka', 'gluten- och äggfri kaka'),
      ('gluten/mjölk/äggfri kaka', 'äggfri kaka'),
      ('ägg/mjölkfri majonnäs', 'mjölkfri majonnäs'),
      // BUT-2760
      ('2 dl Lgrädde', 'grädde'),
      ('2 dl Lgrädde', 'laktosfri grädde'),
      ('Lmjölk', 'mjölk'),
      ('laktosfri mjölk', '1 lmjölk'),
      ('Lyoghurt', 'yoghurt'),
      ('Lsmör', 'smör'),
      ('Lsmör', 'mandelsmör'),
      ('400 g Gpasta', 'pasta'),
      ('Gmajsmjöl', 'majsmjöl'),
      ('Gmajsmjöl', 'glutenfritt majsmjöl'),
      ('Grismjöl', 'rismjöl'),
      ('Grismjöl', 'glutenfritt rismjöl'),
      ('glass M ekologisk', 'glass'),
      ('400 g pasta (MG)', 'pasta'),
      ('mjölkfri glass', 'glass m ekologisk, mörk choklad'),
      ('mjölkfri glass', 'glass m ekologisk och mörk choklad'),
      ('mjölkfri yoghurt', 'yoghurt m svensk, flytande honung'),
      ('mjölkfri yoghurt', 'yoghurt m naturell, rostad müsli'),
      ('mjölkfri glass', 'glass m mörk choklad'),
      ('Lfri mjölk', 'mjölk'),
      ('Lfri mjölk', 'laktosfri mjölk'),
      ('LF mjölk', 'mjölk'),
      ('laktosfri mjölk', 'LF mjölk'),
      ('LF mjölk', 'laktosfri mjölk'),
      ('laktosfri grädde', '2 dl grädde (LF)'),
      ('laktosfri yoghurt', 'LF yoghurt'),
      ('yoghurt (NF)', 'yoghurt'),
      ('nötfri choklad', 'choklad (NF)'),
      ('N.F. choklad', 'choklad'),
      ('mjölkfri glass', 'glass (MF)'),
      ('grädde 35 % MF', 'grädde'),
      ('glutenfri pasta', 'pasta (ej GF)'),
      ('laktosfri mjölk', 'Lfri mjölk'),
      ('2 dl mjölk (Lfri)', 'mjölk'),
      ('laktosfritt smör', 'Lfritt smör'),
      ('Lfritt smör', 'smör'),
      ('Gfri pasta', 'pasta'),
      ('Mfri glass', 'glass'),
      ('400 g pasta MG', 'pasta'),
      ('400 g MG pasta', 'pasta'),
      ('glutenfri pasta', '400 g pasta MG'),
      ('2 dl M glass', 'glass'),
      ('laktosfri mjölk', 'mjölk (l)'),
      ('laktosfri grädde', '2 dl grädde (l)'),
      ('mjölk (l)', 'mjölk'),
      ('laktosfri mjölk', 'mjölk (L)'),
      ('laktosfri grädde', '2 dl grädde (L)'),
      ('mjölk (L)', 'mjölk'),
      ('laktosfri mjölk', 'mjölk l'),
      ('laktosfri grädde', '2 dl grädde l'),
      ('mjölk l', 'mjölk'),
      ('glutenfritt mjöl', '500 g mjöl (g)'),
      ('tamari', 'sojasås (g)'),
      ('sojasås (g)', 'sojasås'),
      ('glutenfritt mjöl', '500 g mjöl (G)'),
      ('tamari', 'sojasås (G)'),
      ('sojasås (G)', 'sojasås'),
      ('glutenfritt mjöl', '500 g mjöl g'),
      ('tamari', 'sojasås g'),
      ('sojasås g', 'sojasås'),
      ('mjölkfri glass', 'glass (m)'),
      ('glutenfri mjölkfri pasta', 'pasta (mg)'),
    ]) {
      test('"$special" shares no key with "$ordinary"', () async {
        final specialKeys = await keys(special);
        final ordinaryKeys = await keys(ordinary);

        expect(specialKeys, isNotEmpty);
        expect(ordinaryKeys, isNotEmpty);
        expect(specialKeys.intersection(ordinaryKeys), isEmpty);
      });
    }
  });

  test(
    'no spelling of one or two marks lands on a less marked product',
    () async {
      const marks = {
        'laktosfri': 'laktosfri',
        'glutenfri': 'glutenfri',
        'vego': 'vego',
        'vegan': 'vegan',
        'växt': 'växt',
        'mjölkfri': 'mjölkfri',
        'vetefri': 'vetefri',
        'gf-': 'gf',
        'alpro-': 'alpro',
      };
      const foods = {
        'mjölk': 'mjölk',
        'yoghurt': 'yoghurt',
        'ost': 'ost',
        'majonnäs': 'majonnäs',
        'pasta': 'pasta',
        'mjöl': 'vetemjöl',
        'korv': 'korv',
      };
      final wrong = <String>[];
      Future<void> check(String row, Set<String> lessMarked) async {
        final found = await keys(row);
        if (found.isEmpty || found.intersection(lessMarked).isNotEmpty) {
          wrong.add('$row: $found');
        }
      }

      for (final MapEntry(key: food, value: ordinary) in foods.entries) {
        final plain = await keys(ordinary);
        for (final MapEntry(key: prefix, value: mark) in marks.entries) {
          final one = await keys('$mark $food');
          for (final row in [
            '$prefix$food',
            '$mark $food',
            '$mark-$food',
            '$food ($mark)',
          ]) {
            await check(row, plain);
          }
          for (final second in marks.values) {
            if (second == mark ||
                {second, mark}.containsAll({'gf', 'glutenfri'})) {
              continue;
            }
            final other = await keys('$second $food');
            await check('$prefix$food ($second)', {...plain, ...one, ...other});
            await check('$second $prefix$food', {...plain, ...one, ...other});
          }
        }
      }

      expect(wrong, isEmpty);
    },
  );

  group('two ways to write the same special product share a key', () {
    for (final (a, b) in const [
      ('2 dl mjölk (laktosfri)', 'laktosfri mjölk'),
      ('pasta (glutenfri)', '400 g glutenfri pasta'),
      ('smör (laktosfritt)', 'laktosfritt smör'),
      ('havregryn (glutenfria)', '2 dl glutenfria havregryn'),
      ('grädde (växtbaserad)', 'växtbaserad grädde'),
    ]) {
      test('"$a" is "$b"', () async {
        expect(await keys(a), await keys(b));
      });
    }

    test('and a registry entry of its own is used', () async {
      expect(await keys('mjölk (laktosfri)'), {'milk-lactose-free'});
    });
  });

  test('ordinary words that begin like a mark keep their own key', () async {
    expect(await keys('potatisgratäng'), {'potato-gratin'});
    expect(await keys('risoni'), {'orzo'});
    expect(await keys('ris och mjölk'), {'rice', 'milk'});
    expect(await keys('växthustomater'), await keys('tomater'));
    expect(await keys('växthusodlade tomater'), await keys('tomater'));
  });

  test('two marks sharing an ending are one product with both', () async {
    final both = await keys('glutenfri laktosfri pasta');
    expect(both, hasLength(1));
    for (final row in [
      'gluten- och laktosfri pasta',
      'gluten- & laktosfri pasta',
      'pasta (gluten- och laktosfri)',
      'pasta utan gluten och laktos',
      'pasta fri från laktos, gluten',
      'gluten and lactose free pasta',
    ]) {
      expect(await keys(row), both, reason: row);
    }
  });

  test('a marked row of two foods keeps both', () async {
    expect(await keys('mjölk och smör (mjölkfria)'), hasLength(2));
    expect(await keys('ägg och majonnäs (äggfri)'), hasLength(2));
    expect(await keys('mjölk och äggfri majonnäs'), hasLength(2));
    expect(await keys('mjölk, ägg och glutenfri pasta'), hasLength(3));
  });

  test('a mark without a food is one clean key', () async {
    expect(await keys('laktosfritt'), {'laktosfri'});
  });

  test('a word about the cut leaves the ordinary key', () async {
    expect(
      await keys('400 g benfri kycklingfilé'),
      await keys('kycklingfilé'),
    );
    expect(await keys('vindruvor (kärnfria)'), await keys('vindruvor'));
  });

  test('rows without such a word keep the plain lookup\'s keys', () async {
    final lookup = (await buildTagger()).lookup;
    const rows = ['2 dl mjölk', '1 gul lök', '400 g kycklingfilé', 'salt'];

    expect(
      await service.keysForNames(rows),
      (await lookup.lookupFromRaw(rows)).matchKeys,
    );
  });

  test('ordinary milk at home does not cover a lactose-free recipe', () async {
    final results = await service.matchRecipes(
      selectedIngredientIds: {'milk'},
      recipes: [
        _recipe(['2 dl mjölk (laktosfri)']),
        _recipe(['2 dl mjölk']),
      ],
    );

    expect(results.single.recipe.core.ingredients, ['2 dl mjölk']);
  });

  test('a recipe with a special row and a plain one counts both', () async {
    final results = await service.matchRecipes(
      selectedIngredientIds: {'milk', 'rice'},
      recipes: [
        _recipe(['2 dl mjölk (laktosfri)', '2 dl ris']),
      ],
    );

    expect(results.single.matchPercent, closeTo(0.5, 1e-9));
  });

  group('the ingredient search', () {
    Future<bool> finds(String selectedName, String row) async {
      final selected = await keys(selectedName);
      expect(selected, isNotEmpty);
      final results = await service.matchRecipesWithNormalization(
        selectedIngredientIds: selected,
        recipes: [
          _recipe([row]),
        ],
      );
      return results.isNotEmpty;
    }

    for (final (selected, row) in const [
      ('mjölk', 'laktosfri mjölk'),
      ('smör', 'växtbaserat smör'),
      ('pasta', 'glutenfri pasta'),
      ('bröd', 'glutenfritt bröd'),
    ]) {
      test('"$selected" does not find "$row"', () async {
        expect(await finds(selected, row), isFalse);
        expect(await finds(row, row), isTrue);
      });
    }

    test('"kyckling" still finds "benfri kycklingfilé"', () async {
      expect(await finds('kyckling', '400 g benfri kycklingfilé'), isTrue);
    });
  });

  test('a missing special product is shown with its word', () async {
    final missing = await keys('laktosfritt smör');
    final names = await service.resolveIngredientNames(missing.toList());

    expect(names.values.single, contains('laktosfri'));
  });

  test('a letter written together is shown as the letter', () async {
    for (final (row, shown) in const [
      ('2 dl Lgrädde', 'grädde (L)'),
      ('Lsmör', 'smör (L)'),
      ('400 g Gpasta', 'pasta (G)'),
      ('ris (G)', 'ris (G)'),
      // "(G)" would say more than this row does.
      ('havregryn (g)', 'havregryn (g)'),
      ('grädde (ej L)', 'grädde (ej L)'),
      ('ris (ej g)', 'ris (ej g)'),
      ('2 dl Lfri mjölk', 'lfri mjölk'),
      ('400 g ris MG', 'ris (G, M)'),
      ('glass (inte M)', 'glass (ej M)'),
      ('mjölk (ej laktosfri)', 'ej laktosfri mjölk'),
    ]) {
      final names = await service.resolveIngredientNames(
        (await keys(row)).toList(),
      );
      expect(names.values.single, shown);
    }
  });

  test(
    'a plant word in brackets is shown with the food it is made for',
    () async {
      for (final (row, shown) in const [
        ('mjölk (havre)', 'havre mjölk'),
        ('mjölk (kokos)', 'kokos mjölk'),
        ('grädde (soja)', 'soja grädde'),
        ('veganmajonnäs', 'vegansk majonnäs'),
      ]) {
        final missing = await keys(row);
        final names = await service.resolveIngredientNames(missing.toList());
        expect(names.values, [shown], reason: row);
      }
    },
  );

  test('a food named beside the plant milk made from it is kept', () async {
    final oats = contains(contains('havregryn'));
    expect(await keys('mjölk (havre)'), isNot(oats));
    expect(await keys('mjölk (havre) och havregryn'), oats);
    expect(await keys('vegansk havre'), oats);
  });

  test('an alias a user taught does not make milk lactose-free', () async {
    final tagger = await buildTagger();
    final milk = (await tagger.lookup.lookupFromRaw(['mjölk'])).matched.single;
    final lookup = _MockLookup();
    when(() => lookup.lookupFromRaw(any())).thenAnswer(
      (_) async => IngredientLookupResult.fromLists(
        matched: [
          milk.copyWith(learnedAliasesSv: ['laktosfri mjölk']),
        ],
        unmatched: const [],
      ),
    );
    final taught = IngredientMatchService(
      lookupService: lookup,
      ingredientRepository: tagger.repository,
    );

    expect(
      await taught.keysForNames(['laktosfri mjölk']),
      isNot(contains('milk')),
    );
  });
}
