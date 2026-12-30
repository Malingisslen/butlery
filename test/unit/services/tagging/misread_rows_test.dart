/// BUT-2692: rows that were read as another food, or left unknown without
/// need. Run over the committed registry snapshot, the real lookup and the
/// real tagger.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _NoUserIngredients extends Mock implements UserIngredientRepository {}

void main() {
  late IngredientLookupService lookup;
  late List<Map<String, dynamic>> registry;
  late FirebaseIngredientRepository repo;

  setUpAll(() async {
    final firestore = FakeFirebaseFirestore();
    registry =
        (jsonDecode(
                  File(
                    'scripts/crf/data/firebase_ingredients.json',
                  ).readAsStringSync(),
                )
                as List)
            .cast<Map<String, dynamic>>();
    for (final row in registry) {
      await firestore
          .collection(FirestoreCollections.ingredients)
          .doc(row['id'] as String)
          .set(row);
    }
    repo = FirebaseIngredientRepository(firestore: firestore);
    await repo.initialize();
    lookup = IngredientLookupService(
      ingredientRepository: repo,
      userIngredientRepository: _NoUserIngredients(),
    );
  });

  Future<(IngredientLookupResult, TagResult)> read(String row) async {
    final result = await lookup.lookupFromRaw([row]);
    final tags = TagGenerator(firebaseConfig: null).generate(
      ingredients: result,
      recipe: Recipe.personal(
        title: 'Rätt',
        description: '',
        ingredients: [row],
        instructions: const ['Blanda.'],
        mealType: 'middag',
        portions: 4,
        timeMinutes: 10,
      ),
    );
    return (result, tags);
  }

  Iterable<String> containedIn(TagResult tags) => tags.allergenStatus.entries
      .where((e) => e.value == TriState.contains)
      .map((e) => e.key);

  group('vegetables are neither stock nor sake', () {
    for (final row in [
      '400 g grönsaker',
      '400 g frysta grönsaker',
      'grönsaker efter smak',
      'övriga grönsaker',
    ]) {
      test(row, () async {
        final (result, tags) = await read(row);
        expect(result.matched.map((i) => i.id), ['gronsaksblandning']);
        expect(containedIn(tags), isEmpty);
        expect(tags.allergenStatus['selleri'], isNot(TriState.free));
      });
    }
  });

  test('a food name that ends a longer one is not read', () async {
    // "bröst" ends in "ost".
    final (result, _) = await read('100 g mormors andbröst');
    expect(result.matched.map((i) => i.id), ['duck-breast']);
  });

  group('a compound written as two words is the food itself', () {
    for (final (split, joined) in [
      ('1 msk kebab krydda', '1 msk kebabkrydda'),
      ('1 msk grill krydda', '1 msk grillkrydda'),
      ('1 msk pizza krydda', '1 msk pizzakrydda'),
      ('1 msk citron peppar', '1 msk citronpeppar'),
      ('1 msk vitlöks sås', '1 msk vitlökssås'),
      ('500 g kyckling färs', '500 g kycklingfärs'),
      ('100 g hassel nötter', '100 g hasselnötter'),
      ('1 vatten melon', '1 vattenmelon'),
    ]) {
      test(split, () async {
        final (apartFound, apart) = await read(split);
        final (found, together) = await read(joined);
        expect(found.matched, isNotEmpty);
        expect(
          apartFound.matched.map((i) => i.id),
          found.matched.map((i) => i.id),
        );
        expect(apart.allergenStatus, together.allergenStatus);
        expect(apart.dietaryStatus, together.dietaryStatus);
      });
    }

    test('"färsk ost" is fresh cheese in general, not färskost', () async {
      final (result, _) = await read('1 msk färsk ost');
      final (creamCheese, _) = await read('1 msk färskost');
      expect(creamCheese.matched, isNotEmpty);
      expect(
        result.matched
            .map((i) => i.id)
            .toSet()
            .intersection(
              creamCheese.matched.map((i) => i.id).toSet(),
            ),
        isEmpty,
      );
    });

    test('"räk ost" contains shellfish', () async {
      final (_, tags) = await read('200 g räk ost');
      expect(tags.allergenStatus['kräftdjur'], TriState.contains);
    });

    for (final (row, allergen) in [
      ('100 g pasta skålor', 'gluten'),
      ('100 g tunnbröds rulle', 'gluten'),
      ('2 dl mjölk 100 g tunnbröds rulle', 'gluten'),
      ('100 g lever wurst', 'nötkött'),
    ]) {
      test('$row keeps $allergen when no food has the joined name', () async {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus[allergen], TriState.contains);
      });
    }

    for (final row in ['100 g havre, mjölk', '100 g soja, mjölk']) {
      test('$row is two foods, not a plant milk', () async {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus['mjölk'], TriState.contains);
      });
    }

    test('"mandel mjölk" contains tree nuts', () async {
      final (_, tags) = await read('100 g mandel mjölk');
      expect(tags.allergenStatus['mjölk'], isNot(TriState.free));
      expect(tags.allergenStatus['trädnötter'], TriState.contains);
    });

    test('"jord nötter" contains peanuts', () async {
      final (_, tags) = await read('2 dl jord nötter');
      expect(tags.allergenStatus['jordnötter'], TriState.contains);
    });
  });

  test(
    'no registry compound written apart is free of what the compound is not',
    () async {
      final oneWord = RegExp(r'^[a-zåäöéèü]+$');
      final names = <String>{
        for (final row in registry)
          for (final name in [
            row['swedish'] as String,
            ...((row['aliasesSv'] as List?) ?? const []).cast<String>(),
          ])
            if (oneWord.hasMatch(name)) name,
      };
      var pairs = 0;
      final wrong = <String>[];
      for (final whole in names) {
        for (var i = 3; i <= whole.length - 3; i++) {
          final a = whole.substring(0, i);
          final b = whole.substring(i);
          if (!names.contains(a) || !names.contains(b)) continue;
          pairs++;
          final (_, apart) = await read('100 g $a $b');
          final (_, together) = await read('100 g $whole');
          final missed = [
            for (final e in apart.allergenStatus.entries)
              if (e.value == TriState.free &&
                  together.allergenStatus[e.key] != TriState.free)
                e.key,
          ];
          if (missed.isNotEmpty) wrong.add('$a $b: ${missed.join(', ')}');
        }
      }
      printOnFailure('${wrong.length} of $pairs\n${wrong.join('\n')}');
      // 521 when written.
      expect(pairs, greaterThan(450));
      expect(wrong, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  group('a meatless burger is not read by the letters inside its name', () {
    test('"vegetariska hamburgare" is no mushroom and is not vegan', () async {
      final (result, tags) = await read('2 vegetariska hamburgare');
      // "riska" is a mushroom.
      expect(result.matched.map((i) => i.swedish), isNot(contains('riska')));
      expect(containedIn(tags), isEmpty);
      expect(tags.dietaryStatus['vegansk'], isNot(TriState.free));
    });

    test('"vegetariskt gräddpulver" is not the dairy powder', () async {
      final (plain, _) = await read('100 g gräddpulver');
      final (result, _) = await read('100 g vegetariskt gräddpulver');
      expect(plain.matched.map((i) => i.id), ['cream-powder']);
      expect(result.matched, isEmpty);
    });

    test(
      '"veganska hamburgare" is vegetarian, not free of soy, gluten, milk or vegan (veggie-burger 2/8 dairy/egg)',
      () async {
        final (_, tags) = await read('4 veganska hamburgare');
        expect(tags.dietaryStatus['vegetarisk'], TriState.free);
        expect(tags.dietaryStatus['vegansk'], TriState.unknown);
        expect(tags.allergenStatus['soja'], isNot(TriState.free));
        expect(tags.allergenStatus['gluten'], isNot(TriState.free));
      },
    );
  });

  group('a denied animal does not name the meat', () {
    for (final row in [
      '4 hamburgare utan nöt',
      '4 hamburgare, ej nöt',
      '500 g kött, ej gris',
    ]) {
      test('$row may still be pork', () async {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus['fläsk'], isNot(TriState.free));
      });
    }

    for (final row in [
      '1 kg utan ben nacke',
      '500 g utan ben grytbitar',
      '500 g benfri utan ben stek',
    ]) {
      test('$row is a cut of an unnamed animal', () async {
        final (result, tags) = await read(row);
        expect(result.matched, isNotEmpty);
        expect(tags.allergenStatus['fläsk'], isNot(TriState.free));
      });
    }

    test('"hamburgare av nöt" is free of pork', () async {
      final (_, tags) = await read('4 hamburgare av nöt');
      expect(tags.allergenStatus['fläsk'], TriState.free);
    });
  });

  group('rows that are fully known', () {
    for (final (row, ids) in [
      ('2 msk olivolja (extra jungfru)', {'olive-oil'}),
      ('3 dl ris (okokt)', {'rice'}),
      ('500 g nötbog', {'beef-chuck'}),
      ('500 g portionsbitar kolja', {'haddock'}),
      ('500 g koljarygg', {'haddock'}),
      ('500 g laxrygg', {'salmon'}),
      ('500 g sejrygg', {'pollock'}),
      ('250 g renskav, fryst', {'ren', 'reindeer-dried'}),
      ('1 dl mango chutney', {'mangochutney'}),
      ('1 msk grovmalen svartpeppar', {'svartpeppar'}),
    ]) {
      test(row, () async {
        final (result, _) = await read(row);
        expect(result.matched.map((i) => i.id).toSet(), ids);
        expect(result.coverage, 1.0);
      });
    }

    test('ground black pepper is pepper, not a fish', () async {
      final (result, tags) = await read('1 msk grovmalen svartpeppar');
      expect(result.matched.map((i) => i.swedish), ['svartpeppar']);
      expect(tags.allergenStatus['fisk'], TriState.free);
    });
  });

  group('a short food name inside another word (BUT-2700)', () {
    for (final (row, key) in [
      ('1 tbsp malt', 'gluten'),
      ('2 msk malt', 'gluten'),
      ('1 msk rågmalt', 'gluten'),
      ('1 msk vetemalt', 'gluten'),
      ('1 msk ljus malt', 'gluten'),
      ('1 msk maltsirap', 'gluten'),
      ('1 msk kornmaltsextrakt', 'gluten'),
      ('100 g mältat korn', 'gluten'),
      ('1 msk maltmjöl', 'gluten'),
      ('1 tsp diastatic malt', 'gluten'),
      ('1 tbsp wheat malt', 'gluten'),
      ('1 tbsp rye malt', 'gluten'),
      ('1 tbsp malt extract', 'gluten'),
      ('1 tbsp barley malt syrup', 'gluten'),
      ('1 tbsp malt vinegar', 'gluten'),
      ('100 g malted barley', 'gluten'),
      ('100 g rye', 'gluten'),
      ('2 oz rye whiskey', 'alkohol'),
      ('4 cl rye whisky', 'alkohol'),
      ('4 cl malt whisky', 'alkohol'),
      ('2 msk malt whiskey', 'alkohol'),
      ('4 cl single malt', 'alkohol'),
      ('1 flaska stout', 'gluten'),
      ('5 dl porter', 'gluten'),
      ('75 g cornflakes', 'gluten'),
      ('33 cl julmust', 'gluten'),
      ('33 cl julale', 'gluten'),
      ('33 cl paleale', 'gluten'),
      ('33 cl maltöl', 'alkohol'),
      ('100 g krill', 'kräftdjur'),
      ('100 g gianduja', 'trädnötter'),
      ('100 g mal', 'fisk'),
      ('400 g malfilé', 'fisk'),
      ('400 g havsmal', 'fisk'),
      ('400 g hajmalfilé', 'fisk'),
      ('1 gås', 'kött'),
    ]) {
      test('$row contains $key', () async {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus[key], TriState.contains);
      });
    }

    for (final (row, key) in [
      ('2 smörgåsar med ost', 'gluten'),
      ('6 cl rye', 'alkohol'),
      ('5 dl påskmust', 'gluten'),
      ('3 tbsp malt powder', 'mjölk'),
      ('2 msk malted milk powder', 'mjölk'),
      ('2 msk malt vinegar', 'sulfiter'),
      ('2 dl malt chocolate', 'mjölk'),
      ('1 msk krillolja', 'kräftdjur'),
      ('2 dl rispuffar', 'gluten'),
      ('2 dl puffat ris', 'gluten'),
      ('2 dl maltdryck', 'gluten'),
      ('2 msk maltvinäger', 'gluten'),
      ('2 msk malted milk powder', 'gluten'),
      ('75 g glutenfria cornflakes', 'gluten'),
    ]) {
      test('$row is not free of $key', () async {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus[key], isNot(TriState.free));
      });
    }

    for (final row in [
      '2 msk malt',
      '1 msk maltsirap',
      '1 dl malna nötter',
      '1 mellanmål',
      '200 g gammal',
      '500 g maldkyckling',
    ]) {
      test('$row holds no fish', () async {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus['fisk'], isNot(TriState.contains));
      });
    }

    test('4 tamales holds no ale', () async {
      final (_, tags) = await read('4 tamales');
      expect(tags.allergenStatus['alkohol'], isNot(TriState.contains));
    });

    test('no registry name with a "t" added is still that food', () async {
      final names = {
        for (final r in registry) (r['swedish'] as String).toLowerCase(),
      };
      final short = names.where(
        (n) => RegExp(r'^[a-zåäö]{2,5}[bdfgklmnprsv]$').hasMatch(n),
      );
      expect(short.length, greaterThan(100));
      final wrong = <String>[];
      for (final name in short) {
        if (names.contains('${name}t')) continue;
        final found = await repo.findByName('${name}t');
        if (found?.swedish.toLowerCase() == name) wrong.add(name);
      }
      expect(wrong, isEmpty);
    });
  });

  group('the English "asparagus" is not the fish "asp" (BUT-2702)', () {
    for (final row in [
      'asparagus',
      '200 g asparagus',
      '1 bunch asparagus',
      '200 g asparagus, trimmed',
    ]) {
      test('$row is read as asparagus and free of fish', () async {
        final (result, tags) = await read(row);
        expect(result.matched.map((i) => i.id), ['sparris']);
        expect(tags.allergenStatus['fisk'], TriState.free);
      });
    }

    for (final row in [
      '8 asparagus spears',
      '200 g asparagus tips',
      '2 dl asparagussoppa',
    ]) {
      test('$row holds no fish', () async {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus['fisk'], isNot(TriState.contains));
      });
    }

    for (final row in [
      '300 g asp',
      '300 g aspfilé',
      '300 g asp med asparagus',
      '200 g asparagus and salmon',
      'salmon with asparagus',
    ]) {
      test('$row still contains fish', () async {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus['fisk'], TriState.contains);
      });
    }
  });

  group('no row is read as free of what it may hold (BUT-2719)', () {
    Future<void> neverFree(String row, List<String> keys) async {
      final (_, tags) = await read(row);
      for (final key in keys) {
        expect(
          tags.allergenStatus[key] ?? tags.dietaryStatus[key],
          isNot(TriState.free),
          reason: '$row: $key',
        );
      }
    }

    const mayHold = {
      '2 msk Indonesian soy': ['gluten'],
      '1 cup fermented cabbage': ['fisk', 'vegansk'],
      '2 cl cassis': ['alkohol'],
      '200 g strips': ['kött', 'vegetarisk'],
      '200 g tunga': ['kött', 'nötkött', 'pescetarian'],
      '1 cup shredded monterey jack': ['mjölk', 'laktos', 'vegansk'],
      '4 oz pepper jack, shredded': ['mjölk', 'laktos'],
      '1 cup crushed gingersnaps': ['gluten', 'ägg', 'mjölk'],
      '200 g breaded shrimp': ['gluten', 'ägg', 'mjölk'],
      '200 g battered cod': ['gluten', 'ägg'],
      '500 g breaded chicken': ['gluten', 'ägg'],
      '200 g coated peanuts': ['gluten', 'soja'],
      '200 g meatballs': ['gluten', 'fläsk', 'nötkött'],
      '4 burger patties': ['gluten', 'kött', 'nötkött', 'fläsk', 'pescetarian'],
      '4 fish patties': ['gluten', 'ägg', 'mjölk'],
      '1 cup bone broth': ['kött', 'nötkött', 'vegetarisk'],
      '100 g rom': ['fisk', 'vegansk', 'vegetarisk'],
      '300 g färsk pasta': ['ägg', 'vegansk'],
      '300 g pasta, färsk': ['ägg'],
      '200 g fresh spaghetti': ['ägg'],
      '250 g färsk fusilli': ['ägg', 'vegansk'],
      '250 g färsk ekologisk penne': ['ägg'],
      '250 g fresh farfalle': ['ägg'],
      '250 g fusilli, färsk': ['ägg'],
      '250 g färskpasta': ['ägg'],
      '300 g pasta, färsk eller torkad': ['ägg'],
      '300 g pasta, färsk (250 g)': ['ägg'],
      '400 g rigatoni färsk 2 paket': ['ägg'],
      '250 g linguine, färsk.': ['ägg'],
      '300 g spaghetti, fresh if possible': ['ägg'],
      '6 färska glutenfria lasagneplattor': ['ägg'],
      '500 g gnocchi': ['mjölk', 'laktos'],
      '250 g fusilli (färsk)': ['ägg'],
      '500 g färska makaroner': ['ägg'],
      '300 g färsk rigatoni': ['ägg'],
      '300 g färsk fullkornspasta': ['ägg'],
      '250 g färsk glutenfri pasta': ['ägg', 'vegansk'],
      '250 g glutenfri pasta, färsk': ['ägg'],
      '20 wonton wrappers': ['ägg'],
      '4 deviled eggs': ['senap', 'mjölk', 'fisk'],
      '1 deviled egg': ['senap'],
      '1 dl tartarsås': ['senap'],
      '4 burger patties with fish sauce': ['nötkött'],
      '1 tbsp bone broth powder': ['kött', 'nötkött'],
      '100 g rom, lök och brynt brun smör': ['fisk'],
      '200 g brunsås och färsk pasta': ['fläsk', 'nötkött', 'ägg'],
      'fresh pasta and brown gravy': ['fläsk', 'nötkött', 'ägg'],
      '4 speculoos': ['soja'],
      '1 dl cookie butter': ['soja'],
    };
    for (final MapEntry(key: row, value: keys) in mayHold.entries) {
      test(row, () => neverFree(row, keys));
    }

    test('what the row does say still stands', () async {
      for (final (row, key) in [
        ('4 burger patties', 'fisk'),
        ('1 cup bone broth', 'selleri'),
        ('200 g tunga', 'fisk'),
        ('100 g rom', 'alkohol'),
        ('200 g turkey meatballs', 'kött'),
      ]) {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus[key], TriState.contains, reason: row);
      }
    });

    test('rows that say which food is meant keep their answer', () async {
      for (final (row, key) in [
        ('4 cl rom', 'fisk'),
        ('2 msk mörk rom', 'fisk'),
        ('2 oz rum', 'fisk'),
        ('romaine lettuce', 'fisk'),
        ('300 g pasta', 'ägg'),
        ('300 g pasta med färsk basilika', 'ägg'),
        ('300 g fusilli', 'ägg'),
        ('500 g färsk gnocchi', 'ägg'),
        ('300 g torkad fusilli', 'ägg'),
        ('1 kruka färsk basilika och 300 g pasta', 'ägg'),
        ('300 g makaroner', 'ägg'),
        ('300 g penne med färska tomater', 'ägg'),
        ('300 g fullkornspasta', 'ägg'),
        ('300 g glutenfri pasta', 'ägg'),
        ('200 g slippery jack', 'mjölk'),
        ('4 cl gin', 'gluten'),
        ('200 g breaded fish', 'ägg'),
        ('200 g turkey meatballs', 'fläsk'),
        ('2 dl svarta vinbär', 'alkohol'),
        ('200 g surkål', 'fisk'),
        ('4 fish patties', 'nötkött'),
      ]) {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus[key], TriState.free, reason: row);
      }
    });
  });

  group('English foods that open as a Swedish one (BUT-2717)', () {
    for (final (row, id, key) in [
      ('1 msk ginger powder', 'mald-ingefara', 'alkohol'),
      ('1 inch ginger root', 'ginger', 'alkohol'),
      ('4 mackerel fillets', 'mackerel', 'gluten'),
      ('4 portobello mushrooms', 'mushroom-portobello', 'alkohol'),
      ('300 g ostrich steak', 'ostrich-steak', 'mjölk'),
      ('2 heads romaine lettuce', 'lettuce-romaine', 'alkohol'),
      ('1 roma tomato', 'tomato-roma', 'alkohol'),
      ('4 vine-ripened tomatoes', 'tomato-vine', 'alkohol'),
      ('2 dl mulled wine', 'glogg', 'fisk'),
      ('100 g aspen bolete', 'aspsopp', 'fisk'),
      ('300 g fillet steak', 'beef-tenderloin', 'mjölk'),
      ('1 dl filberts', 'hazelnuts', 'mjölk'),
      ('100 g glasswort', 'samphire', 'mjölk'),
      ('200 g glass noodles', 'glass-noodles', 'mjölk'),
      ('2 dl beluga lentils', 'lentils-beluga', 'fisk'),
      ('2 blood oranges', 'orange-blood', 'fläsk'),
      ('2 dl vital wheat gluten', 'vital-wheat-gluten', 'ägg'),
    ]) {
      test('$row is $id and free of $key', () async {
        final (result, tags) = await read(row);
        expect(result.matched.map((i) => i.id).toSet(), {id});
        expect(tags.allergenStatus[key], TriState.free);
      });
    }

    test('what the food does hold still warns', () async {
      for (final (row, key) in [
        ('4 mackerel fillets', 'fisk'),
        ('1 dl filberts', 'nötter'),
        ('2 dl mulled wine', 'alkohol'),
        ('300 g fillet steak', 'nötkött'),
        ('ginger and gin', 'alkohol'),
        ('mackerel with macaroni', 'gluten'),
        ('ostrich with cheese', 'mjölk'),
        ('300 g aspen', 'fisk'),
        ('1 tsp rennet', 'kött'),
        ('2 dl vital wheat gluten', 'gluten'),
      ]) {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus[key], TriState.contains, reason: row);
      }
    });

    test('gingerbread and a bare fillet prove nothing free', () async {
      for (final (row, key) in [
        ('200 g gingerbread', 'ägg'),
        ('200 g gingerbread', 'mjölk'),
        ('200 g gingerbread cookies', 'ägg'),
        ('1 fillet', 'kött'),
        ('1 fillet', 'nötkött'),
      ]) {
        final (_, tags) = await read(row);
        expect(
          tags.allergenStatus[key],
          isNot(TriState.free),
          reason: '$row: $key',
        );
      }
    });
  });

  group('the last false warnings on English names (BUT-2722)', () {
    for (final (row, id, held) in [
      ('1 blood orange', 'orange-blood', <String>{}),
      ('1 navel orange', 'orange', <String>{}),
      ('2 navel oranges', 'orange', <String>{}),
      ('100 g herring roe', 'fiskrom', {'fisk'}),
      ('1 yellowtail fillet', 'yellowtail', {'fisk'}),
      ('2 yellowtail fillets', 'yellowtail', {'fisk'}),
      ('1 roman cauliflower', 'romanesco-broccoli', <String>{}),
    ]) {
      test('$row is $id', () async {
        final (result, tags) = await read(row);
        expect(result.matched.map((i) => i.id).toSet(), {id});
        expect(containedIn(tags).toSet(), held);
        expect(tags.allergenStatus['kött'], TriState.free);
      });
    }

    test('blood orange juice is not checked', () async {
      final (_, tags) = await read('2 dl blood orange juice');
      expect(tags.allergenStatus['fläsk'], TriState.unknown);
    });

    test('blood, oxtail and rum still warn', () async {
      for (final (row, key) in [
        ('2 dl blood', 'fläsk'),
        ('2 dl blod', 'fläsk'),
        ('1 kg oxtail', 'nötkött'),
        ('4 cl rom', 'alkohol'),
      ]) {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus[key], TriState.contains, reason: row);
      }
    });
  });

  group('malt powder and sandwiches with shellfish (BUT-2702)', () {
    for (final row in [
      '2 msk maltpulver',
      '2 msk maltpulver, siktat',
      '1 msk malt eller maltpulver',
      '2 msk mältpulver',
      '3 tbsp malt powder',
      '1 tsk icke-diastatiskt maltpulver',
      '1 tsk icke diastatiskt maltpulver',
      '1 tsk ickediastatiskt maltpulver',
      '1 tsk maltpulver (ej diastatiskt)',
      '1 tsk maltpulver, inte diastatiskt',
      '1 tsk maltpulver utan diastatisk effekt',
      '1 tsp non-diastatic malt powder',
      '1 tsp nondiastatic malt powder',
      '1 tsp malt powder (not diastatic)',
      '1 tsk diastatiskt maltpulver eller 2 msk maltpulver',
    ]) {
      test('$row holds gluten and is never free of milk', () async {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus['gluten'], TriState.contains);
        for (final key in ['mjölk', 'laktos']) {
          expect(tags.allergenStatus[key], TriState.unknown, reason: key);
        }
        for (final diet in ['vegansk', 'mjölkfri', 'laktosfri']) {
          expect(tags.dietaryStatus[diet], isNot(TriState.free), reason: diet);
        }
      });
    }

    for (final row in [
      '2 msk malt',
      '1 dl maltmjöl',
      '1 msk maltsirap',
      '1 tsk diastatiskt maltpulver',
      '1 tsk maltpulver (diastatiskt)',
      '2 msk vetemaltpulver',
    ]) {
      test('$row is still free of milk', () async {
        final (_, tags) = await read(row);
        expect(tags.allergenStatus['mjölk'], TriState.free);
      });
    }

    for (final row in [
      '1 räksmörgås',
      '4 räksmörgåsar',
      '1 räk-smörgås',
      '1 räkmacka',
      '1 krabbsmörgås',
      '2 räksmörgåsar med ägg',
    ]) {
      test('$row contains shellfish and gluten, free of nothing', () async {
        final (_, tags) = await read(row);
        expect(containedIn(tags), containsAll(['kräftdjur', 'gluten']));
        expect(tags.allergenStatus.values, isNot(contains(TriState.free)));
      });
    }

    test('a sandwich that says what it is without warns for nothing', () async {
      for (final row in ['1 glutenfri räksmörgås', '1 vegansk räksmörgås']) {
        final (_, tags) = await read(row);
        expect(containedIn(tags), isEmpty, reason: row);
        expect(tags.allergenStatus.values, isNot(contains(TriState.free)));
      }
    });

    test('what is bought for a sandwich is not the sandwich', () async {
      final (_, tags) = await read('räkor till räksmörgåsen');
      expect(tags.allergenStatus['kräftdjur'], TriState.contains);
      expect(tags.allergenStatus['gluten'], isNot(TriState.contains));
    });
  });

  group('a bottle is not pork', () {
    for (final (row, food) in [
      ('rapsolja i sprayflaska', 'rapeseed-oil'),
      ('olivolja i sprayflaska', 'olive-oil'),
      ('rapsolja i pumpflaska', 'rapeseed-oil'),
    ]) {
      test('$row is not known to be free of anything', () async {
        final (result, tags) = await read(row);
        expect(result.matched.map((i) => i.id), [food]);
        expect(tags.tags, isNot(contains('fläskkött')));
        expect(tags.allergenStatus.values.toSet(), {TriState.unknown});
        expect(tags.dietaryStatus.values, isNot(contains(TriState.free)));
      });
    }

    test('nor a soft drink that is free of everything', () async {
      final (_, tags) = await read('ölflaska');
      expect(tags.allergenStatus['gluten'], TriState.unknown);
    });

    test('pork still warns, spelled with or without its dots', () async {
      for (final row in [
        '300 g fläsk',
        'fläsket',
        'rimmat flask',
        'sidflask',
        'flaskfile',
      ]) {
        final (_, tags) = await read(row);
        expect(
          tags.allergenStatus['fläsk'],
          TriState.contains,
          reason: row,
        );
      }
    });
  });

  test('English metric units give the verdict of the Swedish ones', () async {
    for (final (english, swedish) in [
      ('500 milliliters vegetable stock', '500 ml vegetable stock'),
      ('1 liters milk', '1 l milk'),
      ('200 grams almond milk', '200 g almond milk'),
    ]) {
      final (_, a) = await read(english);
      final (_, b) = await read(swedish);
      expect(a.allergenStatus, b.allergenStatus, reason: english);
      expect(a.dietaryStatus, b.dietaryStatus, reason: english);
    }
  });
}
