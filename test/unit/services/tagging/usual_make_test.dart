/// A food that is usually free of something reads as free, one that often is
/// not reads as unknown (Malin 2026-12-25). Run over the committed registry.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/config/package_check_ingredients.dart';
import 'package:butlery/services/tagging/food_allergens.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_allergen.dart';
import 'package:butlery/services/tagging/unknown_make.dart';
import 'package:butlery/services/tagging/unsaid_animal.dart';
import 'package:butlery/services/tagging/usual_make.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/helpers/registry_snapshot.dart';

void main() {
  final registry = [
    for (final row
        in (jsonDecode(
                  File(
                    'scripts/crf/data/firebase_ingredients.json',
                  ).readAsStringSync(),
                )
                as List)
            .cast<Map<String, dynamic>>())
      IngredientData(
        id: row['id'] as String,
        swedish: row['swedish'] as String,
        english: '',
        group: row['group'] as String,
        properties: {...(row['properties'] as List).cast<String>()},
      ),
  ];
  IngredientData row(String id) => registry.singleWhere((r) => r.id == id);

  test('every counted id is in the registry', () {
    expect(
      registry.map((r) => r.id.toLowerCase()),
      containsAll(UsualMake.countedIds),
    );
  });

  // Every food and property the counts move, so that none is freed unseen.
  test('exactly these are freed', () {
    expect(
      {
        for (final r in registry)
          if (UnknownMake.of(r).difference(UsualMake.openFor(r))
              case final freed when freed.isNotEmpty)
            r.id: freed,
      },
      {
        'ajvar': {'sulfites'},
        'aromat-spice': {'contains-gluten', 'mustard', 'soy'},
        'bbq-sauce': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'bearnaise': {'celery', 'contains-gluten', 'soy'},
        'blockchoklad': {'contains-gluten', 'soy'},
        'pork-blood-sausage': {'celery', 'contains-lactose', 'dairy', 'soy'},
        'cauliflower-soup': {'egg', 'mustard', 'soy'},
        'cucumber-relish': {'sulfites'},
        'buljong': {'contains-gluten', 'contains-lactose', 'dairy', 'soy'},
        'bouillon-powder': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'bouillon-cube-vegetable': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'bouillon-cube-chicken': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'bouillon-cube-beef': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'chili-sauce-mild': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'choklad': {'contains-gluten'},
        'chokladdryck': {'contains-gluten'},
        'chokladglass': {'contains-gluten', 'egg'},
        'chocolate-milk': {'contains-gluten'},
        'chokladsas': {'celery', 'contains-gluten', 'soy'},
        'coleslaw-ready': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'curry-powder': {'celery', 'mustard'},
        'dressing': {'celery', 'contains-gluten', 'sesame', 'soy', 'sulfites'},
        'enchilada-sauce': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'fajita-seasoning': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'mustard',
          'soy',
        },
        'falafel': {'celery', 'sesame', 'soy'},
        'falafel-frozen': {'celery', 'sesame', 'soy'},
        'falafel-ready': {'celery', 'sesame', 'soy'},
        'falukorv': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'fiskbullare': {'contains-gluten', 'egg'},
        'fish-cake': {'contains-gluten', 'egg'},
        'fish-fingers': {
          'celery',
          'contains-lactose',
          'dairy',
          'egg',
          'mustard',
          'soy',
        },
        'fond': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
          'sulfites',
        },
        'frankfurter': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'ready-pasta-sauce': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'garam-masala': {'celery', 'mustard'},
        'pickled-ginger': {'sulfites'},
        'glass': {'contains-gluten', 'egg'},
        'gf-panko': {'contains-lactose', 'dairy', 'egg', 'soy'},
        'gluten-free-pasta': {'egg'},
        'gf-crackers': {'contains-lactose', 'dairy', 'egg', 'soy'},
        'gf-lasagna-sheets': {'egg'},
        'gluten-free-bread': {'contains-lactose', 'dairy', 'egg', 'soy'},
        'gochujang': {'sesame', 'sulfites'},
        'granola': {'contains-lactose', 'dairy', 'sesame'},
        'grilled-pork-sausage': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'bbq-rub': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'mustard',
          'soy',
        },
        'cream-sauce': {'celery'},
        'curry-paste-green': {'fish', 'soy'},
        'vegetable-broth': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'grönsaksfond': {'contains-gluten', 'contains-lactose', 'dairy', 'soy'},
        'vegetarisk-fond': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'vegetable-soup': {'egg', 'mustard', 'soy'},
        'curry-paste-yellow': {'fish', 'soy'},
        'goulash-soup': {'egg', 'mustard', 'soy'},
        'beef-burger-patty': {'contains-gluten', 'soy'},
        'hot-sauce': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'hoisin-sauce': {'celery', 'contains-lactose', 'dairy', 'sulfites'},
        'hollandaise-sauce': {'celery', 'contains-gluten', 'soy'},
        'mustard-dill-sauce': {'celery', 'contains-gluten', 'soy'},
        'pickled-cucumber': {'sulfites'},
        'beetroot-pickled': {'sulfites'},
        'herring-pickled': {'sulfites'},
        'pork-italian-sausage': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'artichoke-soup': {'egg', 'mustard', 'soy'},
        'kalvfond': {'contains-gluten', 'contains-lactose', 'dairy', 'soy'},
        'veal-stock-concentrate': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'kimchi': {'contains-gluten', 'soy', 'sulfites'},
        'chicken-broth': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'chicken-stock-concentrate': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'chicken-sausage': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'chicken-nuggets': {
          'celery',
          'contains-lactose',
          'dairy',
          'egg',
          'mustard',
          'soy',
        },
        'chicken-soup': {'egg', 'mustard', 'soy'},
        'köttbuljong': {'contains-gluten', 'contains-lactose', 'dairy', 'soy'},
        'köttfärssås': {'celery', 'contains-lactose', 'dairy', 'soy'},
        'lasagneplatta': {'egg'},
        'liver-pate': {'celery', 'contains-gluten', 'egg', 'mustard', 'soy'},
        'light-margarine': {'contains-gluten', 'soy'},
        'margarine': {'contains-gluten', 'contains-lactose', 'dairy', 'soy'},
        'massaman-curry-paste': {'fish', 'soy'},
        'shortening': {'contains-lactose', 'dairy', 'soy'},
        'milk-chocolate': {'contains-gluten'},
        'muesli': {'contains-lactose', 'dairy', 'sesame'},
        'dark-chocolate': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'beef-broth': {'contains-gluten', 'contains-lactose', 'dairy', 'soy'},
        'oyster-sauce': {'celery', 'contains-lactose', 'dairy'},
        'cheese-sauce': {'celery', 'soy'},
        'panko': {'contains-lactose', 'dairy'},
        'pepper-sauce': {'celery', 'contains-gluten', 'soy'},
        'picklad-gurka': {'sulfites'},
        'pizza-dough-ready': {'contains-lactose', 'dairy', 'soy'},
        'potato-gratin': {'contains-gluten'},
        'potato-croquettes-frozen': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'egg',
        },
        'potato-salad-prepared': {'celery', 'contains-gluten', 'soy'},
        'cocktail-sausages': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'quorn': {'soy'},
        'remoulade': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'curry-paste-red': {'fish', 'soy'},
        'beetroot-salad': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'pickled-cucumber-swedish': {'sulfites'},
        'breadcrumbs': {'contains-lactose', 'dairy'},
        'svampbuljong': {'contains-gluten', 'contains-lactose', 'dairy', 'soy'},
        'svampfond': {'contains-gluten', 'contains-lactose', 'dairy', 'soy'},
        'sweet-chili-sauce': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'taco-spice': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'mustard',
          'soy',
        },
        'taco-seasoning': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'mustard',
          'soy',
        },
        'tandoori-masala': {'celery', 'mustard'},
        'tapenade': {'sulfites'},
        'tartar-sauce': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'teriyaki-sauce': {'celery', 'contains-lactose', 'dairy'},
        'tomato-sauce': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'ice-cream-vanilla': {'contains-gluten', 'egg'},
        'vanilla-sauce': {'celery', 'contains-gluten', 'soy'},
        'pork-hot-dog': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'vegan-cheese-shredded': {'contains-gluten', 'soy'},
        'vegan-cheese-slices': {'contains-gluten', 'soy'},
        'veggie-burger': {'celery', 'mustard'},
        'vegetarisk-färs': {'contains-lactose', 'dairy', 'egg'},
        'veggie-sausage': {'celery', 'contains-gluten'},
        'veggie-schnitzel': {'contains-lactose', 'dairy', 'egg'},
        'veggie-balls': {'contains-lactose', 'dairy', 'egg'},
        'veggie-meatballs': {'contains-lactose', 'dairy', 'egg'},
        'vegofärs': {'contains-lactose', 'dairy', 'egg'},
        'viltfond': {'contains-gluten', 'contains-lactose', 'dairy', 'soy'},
        'white-chocolate': {'contains-gluten'},
        'garlic-sauce': {'celery', 'contains-gluten', 'soy'},
        'växtbaserad-färs': {'contains-lactose', 'dairy', 'egg'},
        'wiener-sausage': {
          'celery',
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'soy',
        },
        'stir-fry-vegetables': {
          'celery',
          'contains-gluten',
          'mustard',
          'sesame',
          'soy',
        },
        'worcestershire': {
          'celery',
          'contains-lactose',
          'dairy',
          'soy',
          'sulfites',
        },
        'pea-soup': {
          'contains-gluten',
          'contains-lactose',
          'dairy',
          'egg',
          'mustard',
          'soy',
        },
        'herb-salt': {'contains-gluten', 'mustard', 'soy'},
        'korv': {'celery', 'contains-gluten', 'mustard', 'soy'},
      },
    );
  });

  test('exactly these stop being free', () {
    expect(
      {
        for (final r in registry)
          if (UsualMake.openFor(r).difference(UnknownMake.of(r))
              case final often when often.isNotEmpty)
            r.id: often,
      },
      {
        'aioli': {'mustard'},
        'pork-bratwurst': {'contains-gluten', 'mustard'},
        'pork-chorizo': {'contains-lactose', 'dairy'},
        'phyllo-dough': {'soy'},
        'gluten-free-pasta': {'soy'},
        'hamburger-buns': {'contains-lactose', 'dairy', 'egg', 'sesame'},
        'pickled-cucumber': {'mustard'},
        'ketchup': {'celery'},
        'crackers-generic': {'sulfites'},
        'crispbread': {'sesame'},
        'picklad-gurka': {'mustard'},
        'pickled-cucumber-swedish': {'mustard'},
      },
    );
  });

  test('exactly one product in five is still usually free', () {
    expect(UsualMake.isUsual(found: 1, of: 5), isTrue);
    expect(UsualMake.isUsual(found: 2, of: 9), isFalse);
    expect(UsualMake.isUsual(found: 0, of: 1), isTrue);
  });

  test('a nut is never freed', () {
    for (final r in registry) {
      final nuts = UnknownMake.of(r).intersection({'peanut', 'tree-nut'});
      expect(UsualMake.openFor(r), containsAll(nuts), reason: r.id);
    }
  });

  test('home-made meatballs are left as they were', () {
    for (final id in [
      'swedish-meatballs', 'beef-meatballs', 'chicken-meatballs', //
    ]) {
      expect(UsualMake.openFor(row(id)), UnknownMake.of(row(id)), reason: id);
    }
  });

  test('advice still knows what a few makers add', () {
    final margarine = row('margarine');
    expect(UsualMake.openFor(margarine), isNot(contains('dairy')));
    expect(UsualMake.mayHold(margarine), containsAll(['dairy', 'soy']));
    expect(UsualMake.mayHold(row('pork-chorizo')), {
      'dairy',
      'contains-lactose',
    });
    final falukorv = row('falukorv');
    expect(kPackageCheckIngredients, isNot(contains(falukorv.id)));
    expect(UsualMake.openFor(falukorv), isEmpty);
    expect(FoodAllergens.readPackage(falukorv), isTrue);
    // One product in 33 has milk.
    expect(
      UsualMake.mayHold(row('crispbread')),
      containsAll(['sesame', 'dairy']),
    );
  });

  group('a recipe row', () {
    late IngredientLookupService lookup;
    setUpAll(() async {
      lookup = IngredientLookupService(
        ingredientRepository: await registrySnapshot(),
        userIngredientRepository: NoUserIngredients(),
      );
    });

    for (final (line, free, open) in [
      ('50 g margarin', ['mjölk', 'laktos', 'soja', 'gluten'], <String>[]),
      ('10 pepparkakor', ['soja'], ['mjölk', 'laktos']),
      (
        '2 msk massaman currypasta',
        ['fisk', 'soja'],
        [
          'jordnötter',
          'trädnötter',
          'nötter',
          'kräftdjur',
        ],
      ),
      ('1 msk taco krydda', ['gluten', 'mjölk', 'soja'], []),
      ('1 msk curry', ['selleri', 'senap'], []),
      ('2 msk chilisås', ['gluten', 'soja', 'selleri'], []),
      ('1 dl söt chilisås', ['gluten', 'soja', 'senap'], []),
      ('1 msk grillkrydda', ['gluten', 'mjölk', 'senap'], ['selleri']),
      ('1 msk aromat', ['gluten', 'soja'], ['mjölk', 'selleri']),
      ('1 tsk kryddsalt', ['gluten', 'soja'], ['mjölk', 'selleri']),
      ('2 msk miso', ['mjölk'], ['gluten']),
      ('2 msk röd currypasta', ['fisk', 'soja'], ['kräftdjur']),
      ('200 g kimchi', ['gluten', 'soja'], ['kräftdjur', 'blötdjur']),
      ('4 falafel', ['sesam', 'soja'], ['gluten']),
      ('300 g quorn', ['soja'], ['gluten', 'mjölk']),
      ('300 g vegetariska bitar', ['fisk'], ['gluten', 'mjölk', 'soja']),
      ('12 glutenfria lasagneplattor', ['gluten', 'ägg', 'soja'], []),
      ('400 g chorizo', ['gluten'], ['mjölk', 'laktos']),
      ('4 bratwurst', ['mjölk'], ['gluten', 'senap']),
      ('1 burk inlagd gurka', ['sulfiter'], ['senap']),
      ('400 g glutenfri pasta', ['gluten', 'ägg'], ['soja']),
      ('1 dl vegansk yoghurt', ['mjölk'], ['gluten', 'soja', 'trädnötter']),
      ('10 fiskpinnar', ['mjölk', 'ägg', 'soja'], []),
      ('4 skivor glutenfritt bröd', ['gluten', 'mjölk', 'ägg'], []),
      ('1 leverpastej', ['gluten', 'senap'], []),
      ('2 msk ketchup', ['gluten'], ['selleri']),
      ('2 knäckebröd', ['mjölk'], ['sesam']),
      ('4 hamburgerbröd', ['soja'], ['mjölk', 'ägg', 'sesam']),
      ('100 g mörk choklad', ['mjölk', 'laktos', 'soja', 'gluten'], []),
      ('200 g hackad mörk choklad (70%)', ['mjölk', 'soja'], []),
      ('100 g mörk choklad av god kvalitet', ['mjölk', 'soja'], []),
      ('1 pkt mörk choklad puffar', [], ['mjölk', 'gluten']),
      // One kind of a counted food is not the food that was counted.
      ('2 dl krämig tomatsås', [], ['mjölk', 'gluten']),
      ('2 msk äggfri dressing', [], ['gluten', 'soja']),
      ('100 g nougatchoklad', [], ['gluten', 'trädnötter']),
      ('4 veganska korvar', [], ['mjölk', 'soja']),
      ('1 l pistageglass', [], ['gluten', 'ägg']),
      ('10 fisknuggets', [], ['mjölk', 'ägg']),
    ]) {
      test('"$line" is free of $free and open for $open', () async {
        final status = Phase1AllergenCalculator.calculate(
          await lookup.lookupFromRaw([line]),
          null,
        ).status;
        for (final key in free) {
          expect(status[key], TriState.free, reason: key);
        }
        for (final key in open) {
          expect(status[key], TriState.unknown, reason: key);
        }
      });
    }

    test('margarine with little fat is lättmargarin', () async {
      for (final (line, milk) in [
        ('50 g margarin 40%', TriState.contains),
        ('50 g margarin (40 %)', TriState.contains),
        ('50 g 40% margarin', TriState.contains),
        ('50 g margarin, 59 procent', TriState.contains),
        ('50 g lätt margarin 40%', TriState.contains),
        ('50 g växtmargarin 40%', TriState.contains),
        ('50 g bakmargarin (40%)', TriState.contains),
        ('50 g 40-procentigt margarin', TriState.contains),
        ('50 g lättmargarin', TriState.contains),
        ('50 g margarin (lätt)', TriState.contains),
        ('50 g margarin (light)', TriState.contains),
        ('50 g margarin (low-fat)', TriState.contains),
        ('50 g margarin (lätt, laktosfri)', TriState.contains),
        ('50 g margarine (unsalted, low fat)', TriState.contains),
        ('50 g margarine, softened, low fat', TriState.contains),
        ('50 g lätt växtmargarin', TriState.contains),
        ('50 g margarin, lätt', TriState.contains),
        ('50 g margarin lätt', TriState.contains),
        ('50 g växtmargarin (lätt)', TriState.contains),
        ('50 g margarin (lätt) eller olja', TriState.contains),
        ('50 g margarin, lätt smält', TriState.free),
        ('50 g margarin (lätt rumstempererat)', TriState.free),
        ('50 g margarin (lättsaltat)', TriState.free),
        ('50 g margarin 60%', TriState.free),
        ('50 g margarin (80%)', TriState.free),
        ('50 g växtmargarin', TriState.free),
        ('500 g nötfärs, 10 % matfett', TriState.free),
        ('1 dl kokosmjölk (17 % matfett)', TriState.free),
      ]) {
        final status = Phase1AllergenCalculator.calculate(
          await lookup.lookupFromRaw([line]),
          null,
        ).status;
        expect(status['mjölk'], milk, reason: line);
      }
    });

    test('chocolate that is not said to be dark contains milk', () async {
      for (final line in [
        '100 g choklad',
        '100 g ljus choklad',
        '100 g vit eller mörk choklad',
        '100 g mörk eller ljus choklad',
        '100 g mörk/ljus choklad',
        '100 g mörk och vit choklad',
        '100 g mörk choklad (eller ljus)',
        '100 g mörk choklad och ljus',
        '100 g mörk choklad, vit choklad',
        '100 g mörk choklad/vit',
        '100 g mörk choklad eller ljus.',
        '100 g ljus- eller mörk choklad',
        '100 g vit- eller mörk choklad',
        '100 g mörk choklad (ljus går också bra)',
        '100 g mörk choklad (vit funkar även)',
        '100 g mörk choklad (gärna 70%, men ljus går bra)',
        '100 g choklad, mörk eller ljus',
        '100 g mörk mjölkchoklad',
        '2 dl mörk chokladsås',
        '100 g mörk choklad med mjölk',
      ]) {
        final status = Phase1AllergenCalculator.calculate(
          await lookup.lookupFromRaw([line]),
          null,
        ).status;
        expect(status['mjölk'], TriState.contains, reason: line);
      }
    });
  });

  test('how a row was written wins over a count of the food', () {
    final dried = row('gluten-free-pasta');
    expect(UsualMake.freeOf(dried), contains('egg'));
    expect(UsualMake.openFor(dried), isNot(contains('egg')));
    final fresh = UnsaidAnimal.mark('färsk glutenfri pasta', dried);
    expect(UsualMake.freeOf(fresh), isNot(contains('egg')));
    expect(UsualMake.openFor(fresh), contains('egg'));
  });
}
