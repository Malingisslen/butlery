import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/config/package_check_ingredients.dart';
import 'package:butlery/services/tagging/dried_fruit.dart';
import 'package:butlery/services/tagging/uncommon_make.dart';
import 'package:butlery/services/tagging/unsaid_animal.dart';

/// What a food can hold that its registry row does not say, because every
/// maker has a recipe of their own.
abstract final class UnknownMake {
  /// A bought product whose recipe varies by brand (bouillon, sausage,
  /// sauce, chocolate, breadcrumbs, pickles) cannot prove these allergens absent, whatever its
  /// registry row says (BUT-2572, Malin 2026-12-07). A count can say that it is
  /// usually without one (`UsualMake`).
  static Set<String> of(IngredientData row) {
    final name = row.swedish.toLowerCase();
    final id = row.id.toLowerCase();
    const brothKeys = {
      'contains-gluten',
      'dairy',
      'contains-lactose',
      'soy',
      'celery',
    };
    final isBroth =
        name.contains('buljong') ||
        name.endsWith('fond') ||
        id.contains('broth') ||
        id.contains('bouillon') ||
        id.contains('stock');
    final isSausage = name.endsWith('korv') || id.contains('sausage');
    // Fruit purées (äppelmos, päronmos) carry "sauce" in their registry id.
    final isSauce =
        name == 'sås' ||
        name.endsWith('sås') ||
        (id.contains('sauce') && !name.endsWith('mos'));
    final isSingleKnownSauce =
        id.contains('soy-sauce') ||
        id == 'fish-sauce' ||
        name.startsWith('sojasås') ||
        name == 'fisksås';
    final isChocolate = name.contains('choklad') || id.contains('chocolate');
    final isMayonnaise =
        name.contains('majonn') ||
        name.contains('remoulad') ||
        id == 'mayonnaise' ||
        id == 'remoulade';
    final isBreadcrumbs =
        name.contains('ströbröd') ||
        name.contains('panko') ||
        id.contains('breadcrumb') ||
        id.contains('panko');
    final isPickled =
        name.contains('ättiks') ||
        name.startsWith('inlagd') ||
        name.startsWith('picklad') ||
        id.contains('pickle') ||
        id.contains('relish');

    // A row can belong to more than one family (remouladsås is a sauce and
    // a mayonnaise), so the families add up.
    return {
      if (isBroth || isSausage || (isSauce && !isSingleKnownSauce))
        ...brothKeys,
      if (isChocolate) ...{
        'contains-gluten',
        'dairy',
        'contains-lactose',
        'soy',
      },
      if (isMayonnaise) 'mustard',
      if (isBreadcrumbs) ...{'dairy', 'contains-lactose'},
      if (isPickled || DriedFruit.mayBeSulphured(row)) 'sulfites',
      ...UnsaidAnimal.openFor(row),
      ..._brandDecides(row),
    };
  }

  /// Mixed foods that every maker, and every kitchen, makes their own way:
  /// "räkröra" is prawns to the registry and mayonnaise to most.
  static final _readyDish = RegExp(
    r'(?:soppa|pat[eé]|patté|pastej|pastejer|terrin|rillette|gubbröra|räkost|'
    r'coleslaw|gazpacho|borsjtj|fiskbakelse|rödbetssallad|sillsallad|'
    r'caesarsallad|'
    r'nubbesallad|potatissallad färdig)$',
  );

  /// Celery and mustard are cheap fillers in a spice mix; the sweet ones and
  /// plain herbs have none.
  static final _spiceMix = RegExp(
    r'(?<!glögg|pepparkaks|pumpa|kinesisk fem|ört)krydda$|'
    r'(?:masala|currypulver|aromat|hanout|örtsalt|baharat|berbere|vadouvan|'
    r'taco spice)$',
  );

  /// Mixes sold ready to use, where makers add flour, milk powder or yeast
  /// extract (Malin 2026-12-24). Not curry, garam masala and the like, and not
  /// whole spices for baking or pickling.
  static const _readySeasoning = {
    'steak-seasoning',
    'cajun-seasoning',
    'cajunskrydda',
    'fajita-seasoning',
    'fish-seasoning',
    'bbq-rub',
    'jerk-seasoning',
    'kebab-spice',
    'chicken-seasoning',
    'pizza-seasoning',
    'shawarma-spice',
    'taco-seasoning',
    'taco-spice',
    'aromat-spice',
  };

  /// Not the noodles or the oil for one.
  static final _anyWok = RegExp('^wok(?!nudl|olj)');

  static final _anyVegetables = RegExp(
    r'^(?:wok|inlagd |blandade |frysta )?(?:grönsaker|grönsaksblandning.*)$',
  );

  static const _flourMilkSoy = {
    'contains-gluten',
    'dairy',
    'contains-lactose',
    'soy',
  };
  static const _meatballs = {..._flourMilkSoy, 'egg'};

  /// What binds bread baked without gluten.
  static const _glutenFreeBread = {'egg', 'dairy', 'contains-lactose', 'soy'};

  /// By registry id, what the usual recipe or many makers have in a food whose
  /// row does not say so.
  static const someMakersAdd = {
    'zaatar': {'sesame'},
    'dukkah': {'peanut'},
    'furikake': {'soy', 'contains-gluten'},
    'gochujang': {'sesame', 'sulfites'},
    'harissa': {'sulfites'},
    'ajvar': {'sulfites'},
    'worcestershire': {'sulfites'},
    'fond': {'sulfites'},
    'hoisin-sauce': {'sesame', 'sulfites'},
    'kimchi': {
      'crustacean', 'mollusc', 'soy', 'contains-gluten', 'sulfites', //
    },
    'dashi': {'soy', 'contains-gluten'},
    'ponzu': {'fish'},
    // Fish (anchovies) is a registry property on tapenade (4/4 Swedish jars).
    'tapenade': {'sulfites'},
    // Many makers include peanuts or tree nuts in massaman curry paste.
    'massaman-curry-paste': {'peanut', 'tree-nut'},
    // Many Swedish gingerbread cookies and home-baked recipes use butter.
    'pepparkakor': {'dairy', 'contains-lactose'},
    'nuts-generic': {'peanut'},
    'korv': {'mustard'},
    'bbq-sauce': {'mustard'},
    'chicken-cutlet': {'contains-gluten', 'egg'},
    'veggie-burger': {'celery', 'mustard'},
    'muesli': {'dairy', 'contains-lactose', 'peanut', 'sesame'},
    'granola': {
      'dairy', 'contains-lactose', 'peanut', 'sesame', 'tree-nut', //
    },
    'dressing': {'sesame', 'sulfites'},
    // "Kryddsalt" is a name of it.
    'herb-salt': _flourMilkSoy,
    'maggi-seasoning': {'dairy', 'contains-lactose', 'soy', 'celery'},
    // "Kebabsås" is a name of it.
    'garlic-sauce': {'mustard'},
    'chili-oil': {'peanut', 'sesame', 'soy'},
    'chiu-chow-oil': {'peanut', 'sesame'},
    'ganache': {'tree-nut', 'contains-gluten', 'soy'},
    'chocolate-ganache': {'tree-nut'},
    'ganachetryfflar': {'tree-nut', 'contains-gluten', 'soy'},
    'beef-burger-patty': {'contains-gluten', 'soy'},
    'swedish-meatballs': _meatballs,
    'beef-meatballs': _meatballs,
    'chicken-meatballs': _meatballs,
    'margarine': _flourMilkSoy,
    'light-margarine': _flourMilkSoy,
    'shortening': {'dairy', 'contains-lactose', 'soy'},
    // Many corn tortillas have wheat flour in them. One that says it is free
    // of gluten is a row of its own.
    'corn-tortilla': {'contains-gluten'},
    'tortillabrod-majs': {'contains-gluten'},
    'gluten-free-bread': _glutenFreeBread,
    'gf-crackers': _glutenFreeBread,
    'gf-panko': _glutenFreeBread,
    'gf-tortilla': _glutenFreeBread,
    // Well-known mixes have skimmed milk powder in them.
    'gf-flour-blend': {'dairy', 'contains-lactose'},
    'gluten-free-flour': {'dairy', 'contains-lactose'},
    // Tagliatelle and fresh pasta without gluten are made with egg.
    'gluten-free-pasta': {'egg'},
    // Fresh sheets are made with egg.
    'gf-lasagna-sheets': {'egg'},
    'lasagneplatta': {'egg'},
    // Rice Krispies have barley malt in them, plain puffed rice does not.
    'rice-krispies': {'contains-gluten'},
    // The same drink as julmust, which has malt in it.
    'paskmust': {'contains-gluten'},
    // "Rye" is the grain in a loaf and the whiskey in a drink.
    'rye-grain': {'contains-alcohol'},
    // Two of the three plain potato gnocchi read in Open Food Facts' Swedish
    // products 2026-12-26 had milk in them. None had egg.
    'gnocchi': {'dairy', 'contains-lactose'},
    // Often fried from a batter with flour, egg and milk.
    'fiskfrikadeller': {'contains-gluten', 'egg', 'dairy', 'contains-lactose'},
    // Fresh sheets are often made with egg.
    'wonton-wrappers': {'egg'},
    // A Christmas ham is often sold, or left over, with its crust of
    // breadcrumbs, egg and mustard on, and as often without.
    'christmas-ham': {'contains-gluten', 'egg', 'mustard'},
    // "Remoulade" is a name of it.
    'tartar-sauce': {'mustard'},
    // The yolk is stirred with mustard and cream, and topped with prawns or
    // roe as often as not.
    'agghalvor': {
      'mustard', 'dairy', 'contains-lactose', 'fish', 'crustacean', //
    },
    // The best known brand has soy flour in it.
    'speculaas': {'soy'},
    'cookie-butter': {'soy'},
    'croutons': {'dairy', 'contains-lactose', 'soy', 'sesame'},
    'cake-base-sponge': {'dairy', 'contains-lactose', 'soy'},
    'pizza-dough-ready': {'dairy', 'contains-lactose', 'soy'},
    'potato-croquettes-frozen': {
      'contains-gluten', 'dairy', 'contains-lactose', 'egg', //
    },
  };

  /// Ready-made foods whose registry row names the usual recipe while brands
  /// add or leave out these.
  static Set<String> _brandDecides(IngredientData row) {
    final name = row.swedish.toLowerCase();
    final id = row.id.toLowerCase();
    const milk = {'dairy', 'contains-lactose'};
    final isMeatless =
        (name.startsWith('vegetarisk') &&
            !name.endsWith('fond') &&
            !name.contains('buljong')) ||
        name.startsWith('vegofärs') ||
        name.startsWith('växtbaserad') ||
        name.startsWith('quorn');
    final isDressing = name.contains('dressing') || name == 'vinaigrette';
    return {
      if (_readyDish.hasMatch(name)) ...{
        'contains-gluten',
        'soy',
        'egg',
        'mustard',
        'celery',
        ...milk,
      },
      if (id == 'miso' || id.startsWith('miso-paste')) 'contains-gluten',
      if (name.startsWith('falafel')) ...{
        'contains-gluten',
        'sesame',
        'soy',
        'celery',
      },
      if (name.startsWith('grönsaksblandning')) 'soy',
      if (isMeatless) ...{'contains-gluten', 'soy', 'egg', ...milk},
      if (id.startsWith('vegan-') || id == 'plant-butter') ...{
        'contains-gluten',
        'soy',
        'tree-nut',
      },
      if (name.contains('nuggets') ||
          name.startsWith('panera') ||
          id == 'fish-fingers') ...{
        'egg',
        'soy',
        'celery',
        'mustard',
        ...milk,
      },
      // Frozen and mixed vegetables that do not say which.
      if (_anyVegetables.hasMatch(name)) 'celery',
      if (_anyWok.hasMatch(name)) ...{
        'contains-gluten',
        'soy',
        'sesame',
        'mustard',
      },
      if (row.group == 'spice/blend' && _spiceMix.hasMatch(name)) ...{
        'celery',
        'mustard',
      },
      if (_readySeasoning.contains(id)) ..._flourMilkSoy,
      ...?uncommonMakersAdd[id],
      ...?someMakersAdd[id]?.difference(
        row.hasProperty(kPackageCheckedProperty)
            ? kPackageCheckIngredients[id] ?? const {}
            : const {},
      ),
      if (id.contains('curry-paste')) ...{'crustacean', 'fish', 'soy'},
      if (isDressing) ...{
        'contains-gluten',
        'soy',
        'egg',
        'mustard',
        'celery',
        ...milk,
      },
      if (name.endsWith('glass')) ...{
        'contains-gluten',
        'soy',
        'egg',
        'tree-nut',
      },
      if (name.startsWith('fiskbull')) ...{'contains-gluten', 'egg', ...milk},
      if (name.startsWith('potatisgratäng') || id == 'lasagne-ready') ...{
        'contains-gluten',
        'egg',
      },
      if (id == 'skaldjursfond' || id == 'shellfish-broth') ...{
        'fish',
        'mollusc',
      },
      if (id == 'streusel' || name.startsWith('potatismos')) ...milk,
    };
  }
}
