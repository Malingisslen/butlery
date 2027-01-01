import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/unknown_make.dart';
import 'package:butlery/services/tagging/unsaid_animal.dart';

/// How many Swedish products of a food list each property as an ingredient.
/// Traces ("kan innehålla") are not counted.
class _Count {
  const _Count(this.of, this.ids, this.found);

  /// Products read.
  final int of;

  /// Registry ids the count speaks for.
  final Set<String> ids;

  /// Products that had the property, zero included. One that is missing here
  /// was not counted, and stays as [UnknownMake] has it.
  final Map<String, int> found;
}

/// Whether a food is usually free of something. A food that usually is reads
/// as free although some makers add it (Malin 2026-12-25), and one that often
/// is not reads as unknown although the registry calls it free.
abstract final class UsualMake {
  /// Usually free: at most one product in this many has it.
  static const oneIn = 5;

  /// Never freed by a count, however low.
  static const neverFreed = {'peanut', 'tree-nut'};

  /// Whether [found] products [of] the counted ones are few enough to call the
  /// food usually free: exactly one in [oneIn] is.
  @visibleForTesting
  static bool isUsual({required int found, required int of}) =>
      found * oneIn <= of;

  /// What no verdict may call [row] free of. A count is of the food as it is
  /// usually sold, so it says nothing against how the row was written: dried
  /// pasta without gluten was counted, not fresh.
  static Set<String> openFor(IngredientData row) {
    final (:free, :often, some: _) = _counted(row.id.toLowerCase());
    return {
      ...UnknownMake.of(row).difference(free),
      ...often,
      ...UnsaidAnimal.openFor(row),
    };
  }

  /// What [row] is usually free of although some makers add it.
  static Set<String> freeOf(IngredientData row) => _counted(
    row.id.toLowerCase(),
  ).free.difference(UnsaidAnimal.openFor(row));

  /// Everything makers are known to add to [row], usual or not: for advice to
  /// put it in a dish for someone who avoids it, or to read the package.
  static Set<String> mayHold(IngredientData row) => {
    ...UnknownMake.of(row),
    ..._counted(row.id.toLowerCase()).some,
  };

  static ({Set<String> free, Set<String> often, Set<String> some}) _counted(
    String id,
  ) {
    final free = <String>{};
    final often = <String>{};
    final some = <String>{};
    for (final count in _counts) {
      if (!count.ids.contains(id)) continue;
      for (final MapEntry(:key, :value) in count.found.entries) {
        final properties = key == 'dairy' ? _milk : {key};
        if (value > 0) some.addAll(properties);
        if (!isUsual(found: value, of: count.of)) {
          often.addAll(properties);
        } else if (!neverFreed.contains(key)) {
          free.addAll(properties);
        }
      }
    }
    return (free: free, often: often, some: some);
  }

  /// Every id a count speaks for.
  static Set<String> get countedIds => {
    for (final count in _counts) ...count.ids,
  };

  static const _milk = {'dairy', 'contains-lactose'};

  /// Read from Open Food Facts' Swedish products 2026-12-25 and sorted by hand.
  /// Meatballs are left out on purpose: home-made ones have breadcrumbs, egg
  /// and milk, and a recipe seldom says which it means.
  static const _counts = [
    _Count(
      20,
      {'margarine', 'shortening'},
      {'dairy': 1, 'soy': 2, 'contains-gluten': 0},
    ),
    _Count(
      15,
      {'light-margarine'},
      {'dairy': 9, 'soy': 0, 'contains-gluten': 0},
    ),
    _Count(
      33,
      {
        'buljong', 'bouillon-powder', 'bouillon-cube-vegetable', //
        'bouillon-cube-chicken', 'bouillon-cube-beef', 'chicken-broth',
        'beef-broth', 'vegetable-broth', 'köttbuljong', 'svampbuljong',
        'fond', 'kalvfond', 'veal-stock-concentrate',
        'chicken-stock-concentrate', 'grönsaksfond', 'vegetarisk-fond',
        'svampfond', 'viltfond',
      },
      {'contains-gluten': 2, 'dairy': 0, 'soy': 1, 'celery': 17},
    ),
    _Count(10, {'fond'}, {'sulfites': 0}),
    _Count(
      35,
      {
        'falukorv', 'pork-hot-dog', 'frankfurter', 'wiener-sausage', //
        'cocktail-sausages', 'grilled-pork-sausage', 'chicken-sausage',
      },
      {'contains-gluten': 0, 'dairy': 0, 'soy': 0, 'celery': 0},
    ),
    _Count(
      14,
      {'korv'},
      {'dairy': 3, 'contains-gluten': 0, 'soy': 0, 'celery': 0, 'mustard': 0},
    ),
    _Count(
      15,
      {'hot-sauce'},
      {'contains-gluten': 0, 'dairy': 0, 'soy': 1, 'celery': 0},
    ),
    _Count(
      16,
      {'tomato-sauce', 'ready-pasta-sauce'},
      {'contains-gluten': 0, 'dairy': 2, 'soy': 0, 'celery': 1},
    ),
    _Count(
      17,
      {'bbq-sauce'},
      {'contains-gluten': 1, 'dairy': 0, 'soy': 1, 'celery': 2, 'mustard': 11},
    ),
    _Count(
      21,
      {'bearnaise'},
      {'contains-gluten': 2, 'soy': 2, 'celery': 4},
    ),
    // Kebab sauce is an alias of garlic sauce in the registry.
    _Count(
      12,
      {'garlic-sauce'},
      {'contains-gluten': 0, 'soy': 0, 'celery': 1, 'mustard': 8},
    ),
    _Count(
      39,
      {'dressing'},
      {
        'contains-gluten': 2, 'dairy': 11, 'egg': 32, 'soy': 2, //
        'celery': 1, 'mustard': 29, 'sesame': 2, 'sulfites': 1,
      },
    ),
    // Dark, milk and white chocolate alike.
    _Count(53, {'choklad'}, {'contains-gluten': 1, 'soy': 20}),
    _Count(
      25,
      {'dark-chocolate'},
      {'contains-gluten': 0, 'dairy': 3, 'soy': 4},
    ),
    _Count(22, {'milk-chocolate'}, {'contains-gluten': 1, 'soy': 12}),
    _Count(10, {'chokladdryck', 'chocolate-milk'}, {'contains-gluten': 0}),
    // Gherkins and cornichons.
    _Count(
      10,
      {'pickled-cucumber', 'pickled-cucumber-swedish', 'picklad-gurka'},
      {'sulfites': 0, 'mustard': 5},
    ),
    _Count(1, {'cucumber-relish'}, {'sulfites': 0}),
    _Count(2, {'beetroot-pickled'}, {'sulfites': 0}),
    _Count(1, {'pickled-ginger'}, {'sulfites': 0}),
    _Count(
      36,
      {
        'vegetable-soup', 'cauliflower-soup', 'artichoke-soup', //
        'goulash-soup', 'chicken-soup',
      },
      {
        'contains-gluten': 14, 'dairy': 20, 'soy': 4, 'celery': 9, //
        'egg': 2, 'mustard': 3,
      },
    ),
    _Count(
      16,
      {'liver-pate'},
      {'contains-gluten': 1, 'egg': 0, 'soy': 0, 'celery': 0, 'mustard': 0},
    ),
    _Count(
      17,
      {'potato-salad-prepared'},
      {'contains-gluten': 2, 'dairy': 4, 'soy': 0, 'celery': 0, 'mustard': 13},
    ),
    _Count(12, {'beef-burger-patty'}, {'contains-gluten': 0, 'soy': 0}),
    // Fish fingers and breaded fish. Not nuggets.
    _Count(
      15,
      {'fish-fingers'},
      {'dairy': 0, 'egg': 0, 'soy': 0, 'celery': 0, 'mustard': 0},
    ),
    // Mince, balls and schnitzel. Not burgers, sausages or quorn, which more
    // often have milk or egg.
    _Count(
      20,
      {
        'vegetarisk-färs', 'växtbaserad-färs', 'vegofärs', 'veggie-balls', //
        'veggie-meatballs', 'veggie-schnitzel',
      },
      {'contains-gluten': 15, 'soy': 17, 'egg': 1, 'dairy': 0},
    ),
    _Count(
      11,
      {'glass', 'ice-cream-vanilla', 'chokladglass'},
      {'contains-gluten': 0, 'egg': 1, 'soy': 3},
    ),
    _Count(32, {'muesli'}, {'dairy': 0, 'sesame': 0}),
    _Count(39, {'granola'}, {'dairy': 2, 'sesame': 1}),
    _Count(11, {'potato-gratin'}, {'contains-gluten': 1, 'egg': 3}),
    _Count(13, {'gluten-free-bread'}, {'dairy': 1, 'soy': 1, 'egg': 0}),
    _Count(
      11,
      {'hamburger-buns'},
      {'dairy': 4, 'sesame': 4, 'egg': 3, 'soy': 2},
    ),
    _Count(33, {'crispbread'}, {'sesame': 7, 'dairy': 1, 'soy': 1}),
    _Count(33, {'ketchup'}, {'celery': 7}),
    // Few products, counted all the same: there are not many to meet (Malin
    // 2026-12-26).
    _Count(
      5,
      {'taco-seasoning', 'taco-spice'},
      {'contains-gluten': 0, 'dairy': 0, 'soy': 0, 'celery': 0, 'mustard': 0},
    ),
    _Count(
      1,
      {'fajita-seasoning'},
      {'contains-gluten': 0, 'dairy': 0, 'soy': 0, 'celery': 0, 'mustard': 0},
    ),
    _Count(2, {'tandoori-masala'}, {'celery': 0, 'mustard': 0}),
    _Count(2, {'curry-powder', 'garam-masala'}, {'celery': 0, 'mustard': 0}),
    _Count(
      2,
      {'bbq-rub'},
      {'contains-gluten': 0, 'dairy': 0, 'soy': 0, 'celery': 2, 'mustard': 0},
    ),
    // Milk is left out: "kryddsalt" is a name of aromat too, which has it.
    _Count(
      3,
      {'herb-salt'},
      {'contains-gluten': 0, 'soy': 0, 'celery': 1, 'mustard': 0},
    ),
    _Count(
      1,
      {'aromat-spice'},
      {'contains-gluten': 0, 'dairy': 1, 'soy': 0, 'celery': 1, 'mustard': 0},
    ),
    _Count(
      8,
      {'sweet-chili-sauce'},
      {'contains-gluten': 0, 'dairy': 0, 'soy': 0, 'celery': 0, 'mustard': 1},
    ),
    _Count(
      2,
      {'chili-sauce-mild'},
      {'contains-gluten': 0, 'dairy': 0, 'soy': 0, 'celery': 0},
    ),
    _Count(
      14,
      {'enchilada-sauce'},
      {'contains-gluten': 0, 'dairy': 0, 'soy': 0, 'celery': 0, 'mustard': 1},
    ),
    _Count(
      1,
      {'hoisin-sauce'},
      {'dairy': 0, 'celery': 0, 'sulfites': 0, 'sesame': 1},
    ),
    _Count(3, {'teriyaki-sauce'}, {'dairy': 0, 'celery': 0}),
    _Count(1, {'oyster-sauce'}, {'dairy': 0, 'celery': 0, 'soy': 1}),
    _Count(
      1,
      {'worcestershire'},
      {'dairy': 0, 'soy': 0, 'celery': 0, 'sulfites': 0},
    ),
    _Count(
      1,
      {'hollandaise-sauce'},
      {'contains-gluten': 0, 'soy': 0, 'celery': 0},
    ),
    _Count(2, {'cream-sauce'}, {'contains-gluten': 2, 'soy': 2, 'celery': 0}),
    _Count(1, {'pepper-sauce'}, {'contains-gluten': 0, 'soy': 0, 'celery': 0}),
    _Count(1, {'cheese-sauce'}, {'contains-gluten': 1, 'soy': 0, 'celery': 0}),
    _Count(5, {'vanilla-sauce'}, {'contains-gluten': 0, 'soy': 0, 'celery': 0}),
    _Count(1, {'chokladsas'}, {'contains-gluten': 0, 'soy': 0, 'celery': 0}),
    _Count(
      1,
      {'mustard-dill-sauce'},
      {'contains-gluten': 0, 'soy': 0, 'celery': 0},
    ),
    _Count(
      1,
      {'tartar-sauce'},
      {'contains-gluten': 0, 'dairy': 0, 'soy': 0, 'celery': 0},
    ),
    _Count(
      4,
      {'remoulade'},
      {'contains-gluten': 0, 'dairy': 0, 'soy': 0, 'celery': 0},
    ),
    _Count(6, {'aioli'}, {'dairy': 0, 'soy': 1, 'mustard': 2, 'sulfites': 1}),
    // The two with meat in them.
    _Count(
      2,
      {'köttfärssås'},
      {'contains-gluten': 2, 'dairy': 0, 'soy': 0, 'celery': 0},
    ),
    _Count(
      4,
      {'pork-italian-sausage'},
      {'contains-gluten': 0, 'dairy': 0, 'soy': 0, 'celery': 0},
    ),
    // Not the ones of chicken.
    _Count(6, {'pork-chorizo'}, {'dairy': 2, 'contains-gluten': 0, 'soy': 0}),
    _Count(3, {'pork-bratwurst'}, {'contains-gluten': 1, 'mustard': 1}),
    _Count(2, {'pork-blood-sausage'}, {'dairy': 0, 'soy': 0, 'celery': 0}),
    _Count(3, {'pizza-dough-ready'}, {'dairy': 0, 'soy': 0}),
    _Count(1, {'phyllo-dough'}, {'soy': 1}),
    _Count(10, {'crackers-generic'}, {'sulfites': 3}),
    _Count(4, {'breadcrumbs', 'panko'}, {'dairy': 0}),
    _Count(1, {'gf-panko'}, {'dairy': 0, 'egg': 0, 'soy': 0}),
    _Count(1, {'gf-crackers'}, {'dairy': 0, 'egg': 0, 'soy': 0}),
    _Count(4, {'gluten-free-pasta'}, {'egg': 0, 'soy': 1}),
    _Count(1, {'gf-lasagna-sheets'}, {'egg': 0, 'soy': 0}),
    _Count(2, {'lasagneplatta'}, {'egg': 0}),
    _Count(6, {'blockchoklad'}, {'contains-gluten': 0, 'dairy': 4, 'soy': 1}),
    _Count(6, {'white-chocolate'}, {'contains-gluten': 0, 'soy': 4}),
    // Plain pickled herring. The one in crayfish marinade is not that.
    _Count(4, {'herring-pickled'}, {'sulfites': 0}),
    _Count(
      2,
      {'fish-cake', 'fiskbullare'},
      {'contains-gluten': 0, 'dairy': 2, 'egg': 0},
    ),
    _Count(
      8,
      {'chicken-nuggets'},
      {'dairy': 0, 'egg': 0, 'soy': 0, 'celery': 1, 'mustard': 0},
    ),
    _Count(
      3,
      {'potato-croquettes-frozen'},
      {'contains-gluten': 0, 'dairy': 0, 'egg': 0},
    ),
    _Count(
      7,
      {'pea-soup'},
      {
        'contains-gluten': 0,
        'dairy': 0,
        'egg': 0,
        'soy': 0,
        'celery': 3,
        'mustard': 1,
      },
    ),
    _Count(
      1,
      {'coleslaw-ready'},
      {'contains-gluten': 0, 'dairy': 0, 'soy': 0, 'celery': 0, 'mustard': 1},
    ),
    _Count(
      4,
      {'beetroot-salad'},
      {
        'contains-gluten': 0,
        'dairy': 0,
        'soy': 0,
        'celery': 0,
        'egg': 3,
        'mustard': 2,
      },
    ),
    _Count(1, {'gochujang'}, {'sesame': 0, 'sulfites': 0}),
    _Count(
      4,
      {'kimchi'},
      {'contains-gluten': 0, 'soy': 0, 'sulfites': 0, 'crustacean': 1},
    ),
    // Mae Ploy's yellow and red ones were read at ica.se too. The red one has
    // shrimp paste, and its green one was not read, so crustacean is not
    // counted for the others.
    _Count(2, {'curry-paste-red'}, {'fish': 0, 'soy': 0, 'crustacean': 1}),
    _Count(
      3,
      {'curry-paste-green', 'curry-paste-yellow', 'massaman-curry-paste'},
      {'fish': 0, 'soy': 0},
    ),
    // Fish/anchovies is a registry property on tapenade (4/4 Swedish products).
    _Count(4, {'tapenade'}, {'sulfites': 0}),
    _Count(4, {'ajvar'}, {'sulfites': 0}),
    _Count(
      6,
      {'stir-fry-vegetables'},
      {'contains-gluten': 0, 'soy': 0, 'sesame': 0, 'celery': 0, 'mustard': 0},
    ),
    _Count(
      7,
      {'falafel', 'falafel-frozen', 'falafel-ready'},
      {'contains-gluten': 3, 'soy': 0, 'sesame': 0, 'celery': 0},
    ),
    // Not its pieces: the registry calls any vegetarian pieces that.
    _Count(2, {'quorn'}, {'contains-gluten': 1, 'dairy': 1, 'soy': 0}),
    _Count(
      8,
      {'veggie-burger'},
      {
        'contains-gluten': 4,
        'dairy': 2,
        'egg': 2,
        'soy': 3,
        'celery': 0,
        'mustard': 1,
      },
    ),
    _Count(8, {'veggie-sausage'}, {'contains-gluten': 1, 'celery': 0}),
    _Count(
      3,
      {'vegan-cheese-shredded', 'vegan-cheese-slices'},
      {'contains-gluten': 0, 'soy': 0},
    ),
  ];
}
