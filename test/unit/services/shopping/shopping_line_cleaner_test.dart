/// BUT-2630: one product is one row on the shopping list, whatever the
/// imported recipe called it, and two products an allergic person must tell
/// apart are never one row.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/pantry/cooked_pantry_plan.dart';
import 'package:butlery/services/shopping/english_ingredient_names.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/services/shopping/shopping_line_cleaner.dart';
import 'package:butlery/services/shopping/whole_piece_amount.dart';

Recipe _recipe(List<String> lines) => Recipe(
  core: RecipeCore(
    id: 'r',
    title: 'Test',
    description: '',
    ingredients: lines,
    structuredIngredients: [
      for (final line in lines) RecipeIngredient.rawOnly(line),
    ],
    instructions: const ['x'],
    mealType: 'Middag',
    portions: 4,
  ),
  type: RecipeType.personal,
);

PantryItem _pantry(
  String name,
  double? quantity,
  String unit, {
  int daysAgo = 1,
}) => PantryItem(
  id: 'p_$name',
  ingredientName: name,
  quantity: quantity,
  unit: unit,
  location: PantryLocation.pantry,
  // Bought yesterday, so fresh food still counts (BUT-2491).
  addedAt: clock.now().subtract(Duration(days: daysAgo)),
);

List<AggregatedShoppingItem> _rows(List<String> lines, {double factor = 1}) =>
    MenuShoppingAggregator.aggregateForMerge([
      (recipe: _recipe(lines), factor: factor),
    ]).items;

String _clean(String name) => ShoppingLineCleaner.clean(name).name;

void main() {
  group('garlic cloves', () {
    for (final line in [
      '2 vitlöksklyftor',
      '2 st vitlöksklyftor',
      '2 stora vitlöksklyftor',
      '2 vitlöksklyftor, pressade',
      '2 krossade vitlöksklyftor',
      '2 vitlöksklyftor (finhackade)',
      '2 klyftor vitlök',
      '2 cloves garlic',
      '2 garlic cloves',
    ]) {
      test('"$line" is two cloves of vitlök', () {
        final row = _rows([line]).single;
        expect((row.name, row.amount, row.unit), ('vitlök', 2, 'klyfta'));
        expect(row.category, ShoppingCategory.veg);
      });
    }

    test('one clove and three cloves sum', () {
      final row = _rows(['1 vitlöksklyfta', '3 vitlöksklyftor']).single;
      expect((row.amount, row.unit), (4, 'klyfta'));
    });

    test('cloves and a whole bulb share a row and are never one number', () {
      final row = _rows(['1 vitlök', '2 vitlöksklyftor']).single;
      expect((row.name, row.amount, row.unit), ('vitlök', 1, ''));
      expect(row.extraAmounts, [(amount: 2.0, unit: 'klyfta')]);
    });

    test('a line with no amount states none', () {
      final row = _rows(['vitlöksklyftor']).single;
      expect((row.name, row.amount, row.unit), ('vitlök', null, ''));
    });

    test('another garlic product is left alone', () {
      expect(_clean('vitlökspulver'), 'vitlökspulver');
      expect(_clean('torkade vitlöksklyftor'), 'torkade vitlöksklyftor');
      expect(_clean('vitlöksklyftor och lök'), 'vitlöksklyftor och lök');
    });
  });

  group('how the food is cut', () {
    for (final (name, expected) in [
      ('medelstora morötter, skalade och skurna i skivor', 'morötter'),
      // As saved before the row was read whole.
      ('medelstora morötter, och skurna i skivor', 'morötter'),
      ('gul lök, skalad och skuren i tunna klyftor', 'gul lök'),
      ('medelstor gul lök', 'gul lök'),
      // What names another product survives.
      (
        'ost, laktosfri och skuren i bitar',
        'ost, laktosfri och skuren i bitar',
      ),
      ('lax, rökt och skuren i skivor', 'lax, rökt och skuren i skivor'),
      ('kyckling, skuren i bitar med ben', 'kyckling, skuren i bitar med ben'),
    ]) {
      test('"$name" reads "$expected"', () => expect(_clean(name), expected));
    }
  });

  group('English metric units', () {
    test('milliliters sum with ml under the Swedish name', () {
      final row = _rows([
        '500 milliliters vegetable stock',
        '250 ml vegetable stock',
      ]).single;
      expect(
        (row.name, row.amount, row.unit),
        ('grönsaksbuljong', 7.5, 'dl'),
      );
    });

    test('the amount in cups goes, the food and its footnote stay', () {
      final row = _rows([
        '400-500 milliliters ( about 1 and 2/3 cup) vegetable stock *if thick',
      ]).single;
      expect(
        (row.name, row.amount, row.unit),
        ('vegetable stock *if thick', 5, 'dl'),
      );
      expect(_clean('(about and cup) vegetable stock'), 'grönsaksbuljong');
    });

    test('a size after the name still says which tin to buy', () {
      expect(_clean('krossade tomater (400 g)'), 'krossade tomater (400 g)');
    });
  });

  group('brand and origin', () {
    test('the measured butter line is butter', () {
      final row = _rows(['50 g smör', '20 g Svenskt Smör från Arla®']).single;
      expect((row.name, row.amount, row.unit), ('smör', 70, 'g'));
    });

    for (final (name, expected) in [
      ('Svenska äpplen', 'äpplen'),
      ('Svensk nötfärs', 'nötfärs'),
      ('mjölk från Arla', 'mjölk'),
      ('ketchup från Felix™', 'ketchup'),
      // Not a brand the app knows, or a place.
      ('ost från Västerbotten', 'ost från Västerbotten'),
      // The word names the product.
      ('Svensk senap', 'Svensk senap'),
      ('Svenska köttbullar', 'Svenska köttbullar'),
      ('Svensk kaviar', 'Svensk kaviar'),
      // Nothing, or half a phrase, would remain.
      ('Svenskt', 'Svenskt'),
      ('svensk eller dansk ost', 'svensk eller dansk ost'),
      ('från Arla', 'från Arla'),
      // What names another product survives.
      ('Svensk laktosfri mjölk från Arla®', 'laktosfri mjölk'),
      ('Svensk havredryck', 'havredryck'),
      ('glutenfri pasta från Barilla', 'glutenfri pasta'),
    ]) {
      test('"$name" reads "$expected"', () => expect(_clean(name), expected));
    }
  });

  group('preparation after a comma', () {
    test('a chopped onion joins the plain one', () {
      final row = _rows(['1 gul lök', '2 gul lök, hackad']).single;
      expect((row.name, row.amount, row.unit), ('gul lök', 3, ''));
    });

    for (final (name, expected) in [
      ('gul lök, skalad och finhackad', 'gul lök'),
      ('morötter, skalade, skivade', 'morötter'),
      ('purjolök,strimlad', 'purjolök'),
      ('Svenskt smör från Arla®, kallt', 'smör'),
      ('mjölk 1,5%, ljummen', 'mjölk 1,5%'),
      ('gul lök,', 'gul lök'),
      ('gul lök.', 'gul lök'),
      ('persilja m.m.', 'persilja m.m.'),
      // Another product, or not only preparation.
      ('lax, rökt', 'lax, rökt'),
      ('tomater, torkade', 'tomater, torkade'),
      ('tomater, krossade', 'tomater, krossade'),
      ('tomater, krossade och skalade', 'tomater, krossade och skalade'),
      ('mjölk, laktosfri', 'mjölk, laktosfri'),
      ('mjölk, laktosfri, ljummen', 'mjölk, laktosfri, ljummen'),
      ('smör, växtbaserat', 'smör, växtbaserat'),
      ('pasta, glutenfri', 'pasta, glutenfri'),
      ('paprika, röd', 'paprika, röd'),
      ('spenat, fryst', 'spenat, fryst'),
      ('grädde, eller havregrädde', 'grädde, eller havregrädde'),
      // BUT-2639: room-warm butter is butter, and the peel comes on a lemon.
      ('smör, rumsvarmt', 'smör'),
      ('rumsvarmt smör', 'smör'),
      ('ägg, rumsvarma', 'ägg'),
      ('citron, finrivet skal', 'citron'),
      ('citroner, rivet skal och saft', 'citroner'),
      ('lime, skalet', 'lime'),
      ('smör, rumsvarmt och laktosfritt', 'smör, rumsvarmt och laktosfritt'),
      ('rumsvarmt laktosfritt smör', 'laktosfritt smör'),
      ('potatis, skal', 'potatis, skal'),
      ('citron, finrivet skal av', 'citron, finrivet skal av'),
      ('torkad citron, skal', 'torkad citron'),
    ]) {
      test('"$name" reads "$expected"', () => expect(_clean(name), expected));
    }

    test('peel and room-warm butter join the plain rows (BUT-2639)', () {
      final rows = _rows([
        '1 citron',
        '1 citron, finrivet skal',
        '50 g smör',
        '100 g smör, rumsvarmt',
      ]);
      expect(
        rows.map((r) => (r.name, r.amount, r.unit)),
        unorderedEquals([('citron', 2, ''), ('smör', 150, 'g')]),
      );
    });

    test('milk and lactose-free milk stay two rows', () {
      expect(
        _rows(['2 dl mjölk, kall', '2 dl mjölk, laktosfri']),
        hasLength(2),
      );
    });
  });

  group('what an amount left in the name (BUT-2744)', () {
    for (final (name, expected) in [
      ('(g) shredded mozzarella', 'shredded mozzarella'),
      ('(ml) heavy cream', 'vispgrädde'),
      ('chicken breasts () sliced', 'chicken breasts sliced'),
      ('mozzarella italiensk (ca g)', 'mozzarella italiensk'),
      ('of Butter', 'smör'),
      ('of Baking Soda', 'bikarbonat'),
      ('med stora räkor', 'stora räkor'),
      ('frp saffran', 'saffran'),
      ('förp. bacon', 'bacon'),
      // How it is sold, or half a phrase, stays.
      ('tomater (burk)', 'tomater (burk)'),
      ('med eller utan skal', 'med eller utan skal'),
      ('()', '()'),
      ('medwurst', 'medwurst'),
      ('ofiltrerad äppelmust', 'ofiltrerad äppelmust'),
      // What names another product survives.
      ('(ml) laktosfri mjölk', 'laktosfri mjölk'),
      ('grädde (L)', 'grädde (L)'),
      ('sojasås (G)', 'sojasås (G)'),
      ('() grädde (L)', 'grädde (L)'),
      // BUT-2760: the row parser writes "(L)" in lower case, so a "(g)" left
      // of an amount stays too.
      ('grädde (l)', 'grädde (l)'),
      ('mjöl (g)', 'mjöl (g)'),
      ('mjölk 1 (l)', 'mjölk 1'),
      ('(l) mjölk', 'mjölk'),
      ('pasta (mg)', 'pasta (mg)'),
      ('grädde (ML)', 'grädde'),
      ('mjölk () (laktosfri)', 'mjölk (laktosfri)'),
      ('med laktosfri grädde', 'laktosfri grädde'),
      ('of almond flour', 'almond flour'),
      ('frp havregrädde', 'havregrädde'),
      ('(g) glutenfri pasta', 'glutenfri pasta'),
      ('frp yoghurt från Alpro', 'yoghurt från Alpro'),
    ]) {
      test('"$name" reads "$expected"', () => expect(_clean(name), expected));
    }

    test('a letter after the unit is no rest of the amount', () {
      for (final (row, name) in [
        ('2 dl (L) mjölk', 'mjölk (l)'),
        ('400 g (G) pasta', 'pasta (g)'),
        ('2 dl (L.) grädde', 'grädde (l.)'),
        ('2 dl (l)mjölk', 'mjölk (l)'),
        ('3 st (L) tortillabröd', 'tortillabröd (l)'),
        ('3 (L) tortillabröd', 'tortillabröd (l)'),
        ('1 cup (L) mjölk', 'mjölk (l)'),
        ('1 cup (g) pasta (L)', 'pasta (l)'),
        // A converted amount, and a bare number with lowercase unit, left theirs behind.
        ('1 cup (g) mjöl', 'mjöl'),
        ('8 oz (g) mozzarella', 'mozzarella'),
        ('200 (g) mozzarella', 'mozzarella'),
        ('2 (l) mjölk', 'mjölk'),
      ]) {
        expect(_rows([row]).single.name, name, reason: row);
      }
    });

    test('a cleaned name joins the plain row', () {
      final row = _rows(['1 cup of butter', '50 g smör']).single;
      expect(row.name, 'smör');
      expect(row.unit, 'dl');
      expect(row.amount, closeTo(2.37, 1e-9));
      expect(row.extraAmounts, [(amount: 50.0, unit: 'g')]);
    });

    test('a pack is counted as a pack, also at home', () {
      final row = _rows(['1 frp tomater', '3 tomater']).single;
      expect((row.name, row.amount, row.unit), ('tomater', 1, 'förp'));
      expect(row.extraAmounts, [(amount: 3.0, unit: '')]);
      final toBuy = RecipePantryCheck.check(
        _recipe(['1 frp saffran']),
        portions: 4,
        pantry: [_pantry('frp saffran', 1, 'st')],
      ).toBuy;
      expect(toBuy, isEmpty);
    });

    test('sweet chili is sweet chilisås, and not another chilisås', () {
      final rows = _rows([
        '1 dl sweet chili',
        '1 dl sweet chilisås',
        '1 dl het chilisås',
        '1 dl chilisås',
      ]);
      expect(rows.map((r) => (r.name, r.amount)), [
        ('chilisås', 1),
        ('het chilisås', 1),
        ('sweet chilisås', 2),
      ]);
    });
  });

  group('aisles on the list (BUT-2744)', () {
    for (final (line, aisle) in [
      // Were "Övrigt".
      ('500 g blandfärs', ShoppingCategory.meat),
      ('600 g oxfilé', ShoppingCategory.meat),
      ('500 g strömming', ShoppingCategory.fish),
      ('200 g halloumi', ShoppingCategory.dairy),
      ('1 kruka persilja', ShoppingCategory.veg),
      ('1 röd chili', ShoppingCategory.veg),
      ('300 g tofu', ShoppingCategory.veg),
      ('2 tsk bakpulver', ShoppingCategory.dryGoods),
      ('1 dl kakao', ShoppingCategory.dryGoods),
      ('400 g tagliatelle', ShoppingCategory.dryGoods),
      // Were in the wrong aisle.
      ('2 msk jordnötssmör', ShoppingCategory.pantry),
      ('4 dl kokosgrädde', ShoppingCategory.canned),
      ('250 g äggnudlar', ShoppingCategory.dryGoods),
      ('2 köttbuljongtärningar', ShoppingCategory.pantry),
      ('200 g gröna vindruvor', ShoppingCategory.fruit),
      ('1 dl hackade nötter', ShoppingCategory.snacks),
      ('3 morötter', ShoppingCategory.veg),
    ]) {
      test(
        '"$line" is $aisle',
        () => expect(_rows([line]).single.category, aisle),
      );
    }

    test('a page row that is no food stays in other', () {
      expect(
        _rows(['besvarade frågor']).single.category,
        ShoppingCategory.other,
      );
    });
  });

  group('English names', () {
    test('only a whole name is translated', () {
      expect(_clean('Olive Oil'), 'olivolja');
      expect(_clean('almond milk'), 'mandelmjölk');
      for (final name in [
        'oat milk',
        'soy milk',
        'lactose-free milk',
        'vegan butter',
        'peanut butter',
        'gluten-free flour',
        'almond flour',
        'gluten-free soy sauce',
        'olive oil spray',
        'paprika',
      ]) {
        expect(_clean(name), name);
      }
    });

    test('a translated line joins the Swedish one', () {
      final row = _rows(['2 msk olivolja', '1 tbsp olive oil']).single;
      expect((row.name, row.amount, row.unit), ('olivolja', 3, 'msk'));
    });

    test('salmon or trout claims neither fish', () {
      final rows = _rows(['400 g salmon or trout fillets', '300 g laxfilé']);
      expect(rows.map((r) => r.name), ['lax- eller öringfilé', 'laxfilé']);
      expect(rows.map((r) => r.category).toSet(), {ShoppingCategory.fish});
    });

    test('every translation has an aisle except plain tap water', () {
      for (final MapEntry(:key, :value) in englishIngredientNames.entries) {
        expect(key, key.toLowerCase());
        if (key == 'water') {
          expect(value, 'vatten');
          expect(_rows([key]), isEmpty);
          continue;
        }
        expect(
          _rows([key]).single.category,
          isNot(ShoppingCategory.other),
          reason: '$key: $value',
        );
      }
    });

    for (final (name, category) in [
      ('olive oil', ShoppingCategory.dryGoods),
      ('honey', ShoppingCategory.pantry),
      ('soy sauce', ShoppingCategory.pantry),
      ('white vinegar', ShoppingCategory.pantry),
      ('white wine vinegar', ShoppingCategory.pantry),
      ('apple cider vinegar', ShoppingCategory.pantry),
      ('vegetable broth', ShoppingCategory.pantry),
      ('sesame seeds', ShoppingCategory.dryGoods),
      ('black pepper', ShoppingCategory.spices),
      ('black beans', ShoppingCategory.canned),
      ('coconut milk', ShoppingCategory.canned),
      ('ground beef', ShoppingCategory.meat),
      ('butter', ShoppingCategory.dairy),
      ('onion', ShoppingCategory.veg),
      ('lemon juice', ShoppingCategory.fruit),
    ]) {
      test('"$name" lands in $category', () {
        expect(_rows([name]).single.category, category);
      });
    }

    test('a cup converts to dl and merges with dl (BUT-2786)', () {
      final row = _rows(['1 cup flour', '2 dl vetemjöl']).single;
      expect(row.unit, 'dl');
      expect(row.amount, closeTo(4.37, 1e-9));
      expect(row.extraAmounts, isEmpty);
    });
  });

  group('products an allergic person must tell apart stay apart', () {
    for (final lines in [
      ['2 dl mjölk', '2 dl mandelmjölk', '2 dl laktosfri mjölk'],
      ['2 dl milk', '2 dl almond milk', '2 dl lactose-free milk'],
      ['50 g smör', '50 g margarin', '50 g växtbaserat smör'],
      [
        '50 g Svenskt Smör från Arla®',
        '50 g Svenskt laktosfritt smör från Arla®',
        '50 g vegan butter',
      ],
      // BUT-2639
      [
        '50 g smör, rumsvarmt',
        '50 g laktosfritt smör, rumsvarmt',
        '50 g växtbaserat smör, rumsvarmt',
        '50 g smör (glutenfritt), rumsvarmt',
      ],
      ['2 dl grädde', '2 dl havregrädde', '2 dl sojagrädde'],
      ['100 g pasta', '100 g glutenfri pasta'],
      ['2 dl yoghurt', '2 dl yoghurt från Alpro'],
      ['2 dl yoghurt', '2 dl Alpro® yoghurt'],
      ['2 dl mjölk', '2 dl mjölk från Oatly'],
      ['2 dl mjölk', '2 dl mjölk från Valio'],
      ['2 dl mjölk', '2 dl Svensk mjölk (laktosfri)'],
      ['2 dl mjölk', '2 dl mjölk (laktosfri) från Arla'],
      ['2 dl mjölk', '2 dl mjölk (laktosfri), kall'],
      ['2 dl mjölk', '2 dl mjölk® (laktosfri)'],
      ['2 dl vetemjöl', '2 dl glutenfritt vetemjöl', '2 dl almond flour'],
      // BUT-2744
      [
        '1 cup of butter',
        '1 cup of vegan butter',
        '1 cup of lactose-free butter',
        '1 cup of peanut butter',
      ],
      ['1 frp grädde', '1 frp laktosfri grädde', '1 frp havregrädde'],
    ]) {
      test(lines.join(' / '), () {
        final rows = _rows(lines);
        expect(rows, hasLength(lines.length));
        expect(rows.every((r) => r.sourceCount == 1), isTrue);
      });
    }
  });

  group('pieces with and without "st" (BUT-2639)', () {
    for (final lines in [
      ['3 ägg', '2 st ägg'],
      ['2 st ägg', '3 ägg'],
      ['ägg', '3 ägg', '2 st ägg'],
    ]) {
      test(lines.join(' + '), () {
        final row = _rows(lines).single;
        expect((row.name, row.amount, row.unit), ('ägg', 5, 'st'));
        expect(row.extraAmounts, isEmpty);
        expect(row.origins.single.amount, 5);
      });
    }

    test('pieces and grams stay two amounts', () {
      final row = _rows(['3 morötter', '2 st morötter', '200 g morötter']);
      expect((row.single.amount, row.single.unit), (5, 'st'));
      expect(row.single.extraAmounts, [(amount: 200.0, unit: 'g')]);
    });
  });

  group('whole pieces', () {
    for (final (amount, unit, expected) in <(double?, String, double?)>[
      (1.25, '', 2),
      (0.5, 'st', 1),
      (1.5, 'klyfta', 2),
      (2, '', 2),
      (2.0000000001, '', 2),
      (1.9999999999, 'st', 2),
      (0.0000000001, '', 1),
      (0, '', 0),
      (null, '', null),
      (1.25, 'dl', 1.25),
      (0.3, 'kg', 0.3),
      (0.5, 'burk', 0.5),
    ]) {
      test('$amount "$unit" is $expected', () {
        expect(wholePieceAmount(amount, unit), expected);
      });
    }

    test('the row is rounded and the dish keeps what it uses', () {
      final item = RecipePantryCheck.check(
        _recipe(['1 gul lök', '100 g gul lök', '1 rödbeta', '3 dl mjölk']),
        portions: 5,
      ).toBuy;
      final onion = item.singleWhere((i) => i.name == 'gul lök');
      expect(onion.amount, 2);
      expect(onion.origins!.entries.first.amount, 1.25);
      expect(onion.origins!.extraAmounts, [(amount: 125.0, unit: 'g')]);
      expect(item.singleWhere((i) => i.name == 'mjölk').amount, 3.75);
    });

    test('dishes are summed before the row is rounded', () {
      final rows = MenuShoppingAggregator.aggregateForMerge([
        (recipe: _recipe(['1 gul lök']), factor: 0.5),
        (recipe: _recipe(['1 gul lök']), factor: 0.5),
      ]).items;
      final pass = MenuShoppingMergePlanner.againstPantry(rows, const []);
      expect(pass.lines.single.amount, 1);
    });

    test('a separate amount in cloves is rounded too', () {
      final item = RecipePantryCheck.check(
        _recipe(['1 vitlök', '1 vitlöksklyfta']),
        portions: 5,
      ).toBuy.single;
      expect(item.amount, 2);
      expect(item.origins!.extraAmounts, [(amount: 2.0, unit: 'klyfta')]);
    });
  });

  group('the pantry', () {
    RecipePantryResult against(String line, int portions, PantryItem item) =>
        RecipePantryCheck.check(
          _recipe([line]),
          portions: portions,
          pantry: [item],
        );

    test('covers by the exact need, not by the rounded one', () {
      final covered = against('1 gul lök', 5, _pantry('gul lök', 1.25, 'st'));
      expect(covered.toBuy, isEmpty);
      expect(covered.coveredAtHome, ['gul lök']);
    });

    test('what is missing is rounded, after the deduction', () {
      final left = against('1 gul lök', 9, _pantry('gul lök', 1, 'st'));
      expect(left.toBuy.single.amount, 2);
    });

    test('a float remainder buys nothing', () {
      final rows = MenuShoppingAggregator.aggregateForMerge([
        for (var i = 0; i < 3; i++) (recipe: _recipe(['1 lime']), factor: 0.1),
      ]).items;
      expect(rows.single.amount, greaterThan(0.3), reason: '0.1 * 3 drifts');
      final pass = MenuShoppingMergePlanner.againstPantry(rows, [
        _pantry('lime', 0.3, 'st'),
      ]);
      expect(pass.lines, isEmpty);
    });

    test('a pantry row named by its cloves still covers cloves', () {
      final row = _pantry('Vitlöksklyftor', 5, 'st');
      expect(against('2 vitlöksklyftor', 4, row).toBuy, isEmpty);
    });

    test('a pantry row in English spoons counts as Swedish ones', () {
      final oil = _pantry('Olive oil', 2, 'tbsp');
      expect(against('2 msk olivolja', 4, oil).toBuy, isEmpty);
      expect(against('3 msk olivolja', 4, oil).toBuy.single.amount, 1);
      final salt = _pantry('salt', 3, 'tsp');
      expect(against('1 msk salt', 4, salt).toBuy, isEmpty);
      final take = CookedPantryPlan.of(
        _recipe(['1 msk olivolja']),
        portions: 4,
        pantry: [oil],
      ).single;
      expect((take.amount, take.left), (1, 1));
    });

    test('a bulb at home is not counted as one clove', () {
      final item = against(
        '2 vitlöksklyftor',
        4,
        _pantry('vitlök', 3, 'st', daysAgo: 6),
      ).toBuy.single;
      expect(item.amount, 2);
      expect(item.pantryMark, isNull);
    });

    test('cooking takes the exact amount, unrounded', () {
      final takes = CookedPantryPlan.of(
        _recipe(['1 gul lök', '2 vitlöksklyftor']),
        portions: 5,
        pantry: [
          _pantry('gul lök', 4, 'st'),
          _pantry('vitlöksklyftor', 10, 'st'),
        ],
      );
      expect(
        {for (final t in takes) t.item.ingredientName: t.amount},
        {'gul lök': 1.25, 'vitlöksklyftor': 2.5},
      );
    });
  });

  test('an amount written as a word is kept', () {
    for (final (line, name, amount) in [
      ('en purjolök', 'purjolök', 1),
      ('En stor purjolök', 'stor purjolök', 1),
      ('1/2 vitkål', 'vitkål', 0.5),
      ('en halv vitkål', 'vitkål', 0.5),
      ('ett halvt vitkålshuvud', 'vitkålshuvud', 0.5),
      ('en och en halv vitkål', 'vitkål', 1.5),
    ]) {
      final row = _rows([line]).single;
      expect((row.name, row.amount), (name, amount), reason: line);
    }
  });
}
