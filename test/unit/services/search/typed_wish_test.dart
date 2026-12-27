// What a free text about recipes demands and what it looks for, tried on the
// real recipes of the whole-app test where "utan nötter" offered the cashew
// dish and "något snabbt vegetariskt" the shrimp cocktail (BUT-2628).
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/services/search/typed_wish.dart';

import '../../../test_support/retest_recipes.dart';
import '../../../test_support/week_wish_fixtures.dart';

TypedWish _read(String text) =>
    TypedWish.read(text, CodeLexiconProvider.lexicon);

void main() {
  late List<Recipe> all;

  setUpAll(() => all = retestRecipes());

  // BUT-2674. The search box is unsure of a definite form and finds nothing;
  // the plain name is read, and finds the food in a compound.
  for (final (definite, plain, row) in const [
    ('peston', 'pesto', '1 burk pesto'),
    ('grädden', 'grädde', '2 dl vispgrädde'),
    ('tofun', null, '200 g tofu'),
  ]) {
    test('"utan $definite" lets no dish with "$row" through', () {
      final has = wishRecipe('has', ingredients: [row]);
      expect(_read('utan $definite').unclear, isNotNull);
      expect(_read('utan $definite').allows(has), isFalse);
      if (plain == null) return;
      expect(_read('utan $plain').unclear, isNull);
      expect(_read('utan $plain').allows(has), isFalse);
      expect(_read('utan $plain').allows(wishRecipe('plain')), isTrue);
    });
  }

  Set<String> allowed(String text) {
    final wish = _read(text);
    return {
      for (final r in all)
        if (wish.allows(r)) r.id,
    };
  }

  Set<String> found(String query) => {
    for (final r in RecipeSearchMatcher.filter(all, query)) r.id,
  };

  const withShrimps = {
    shrimpCocktail,
    shrimpCaesar,
    shrimpPopcorn,
    shrimpFishStew,
    shrimpSoup,
  };

  group('nuts', () {
    const wordings = [
      'utan nötter',
      'utan notter',
      'utan nötterna',
      'något utan nötter',
      'nagot gott utan nötter',
      'inga nötter',
      'inte nötter',
      'ej nötter',
      'slipp nötter',
      'skippa nötter',
      'allergisk mot nötter',
      'tål inte nötter',
      'fri från nötter',
      'nötter ska inte vara med',
      'mjölk och nötter får inte ingå',
      'utan-nötter',
      'utan "nötter"',
      'utan mandel/nötter',
      'utan ägg och nötter',
      'inga som helst nötter',
      'utan spår av nötter',
      'nötter nej tack',
    ];

    for (final text in wordings) {
      test('"$text" keeps every dish out that is not known to be nut-free', () {
        final nutFree = {
          for (final r in all)
            if (r.tagResult!.getAllergenStatus('nötter') == TriState.free &&
                r.tagResult!.coverage == 1.0)
              r.id,
        };
        expect(nutFree, contains(shrimpCocktail));

        for (final ids in [allowed(text), found(text)]) {
          expect(ids.difference(nutFree), isEmpty);
          expect(ids, isNot(contains(cashewWokId)));
        }
        expect(_read(text).words, isEmpty);
      });
    }

    test('"utan nötter" still offers the dishes known to be nut-free', () {
      expect(allowed('utan nötter'), contains(shrimpCocktail));
      expect(found('utan nötter'), contains(shrimpCocktail));
    });

    test('an allergy word without a no is a demand on an empty day', () {
      for (final text in ['nötfritt', 'nötallergi', 'nöt- och mjölkfritt']) {
        expect(allowed(text), isNot(contains(cashewWokId)), reason: text);
        expect(_read(text).words, isEmpty, reason: text);
      }
    });

    test(
      '"utan cashewnötter" is about the cashews, however they are written',
      () {
        final wok = wishRecipe('w', ingredients: const ['1 dl cashew']);
        expect(_read('utan cashewnötter').allows(wok), isFalse);
        expect(allowed('utan cashewnötter'), isNot(contains(cashewWokId)));
      },
    );
  });

  group('shrimps', () {
    for (final text in [
      'utan räkor',
      'utan rakor',
      'utan räka',
      'inga räkor',
      'något utan räkor',
      'vill inte ha räkor',
      'allergisk mot räkor',
      'utan lax och räkor',
      'räkor ska inte vara med',
      'räkor nej tack',
    ]) {
      test('"$text" keeps every shrimp dish out', () {
        expect(allowed(text).intersection(withShrimps), isEmpty);
        expect(found(text).intersection(withShrimps), isEmpty);
        expect(allowed(text), contains(veganAubergine));
        expect(found(text), contains(veganAubergine));
      });
    }

    test('"utan skaldjur" keeps them out by the verdict', () {
      expect(allowed('utan skaldjur').intersection(withShrimps), isEmpty);
      expect(allowed('utan skaldjur'), contains(veganAubergine));
    });

    test('a shrimp in a compound or only in the title counts', () {
      final jumbo = wishRecipe('j', ingredients: const ['10 jätteräkor']);
      final named = wishRecipe('n', title: 'Räkwok');
      final free = wishRecipe('f', title: 'Wok utan räkor');

      final wish = _read('utan räkor');
      expect(wish.allows(jumbo), isFalse);
      expect(wish.allows(named), isFalse);
      expect(wish.allows(free), isTrue);
    });

    test('"räkfritt" is not guessed at', () {
      expect(_read('räkfritt').unclear, 'räkfritt');
      expect(allowed('räkfritt'), isEmpty);
      expect(found('utan ägg, räkfritt'), isEmpty);
    });
  });

  // Every wording a review found that once offered a dish with the allergen.
  group('a dish known to have the allergen is never offered or found', () {
    const cases = {
      'mjölk': [
        'mjölk- samt äggfritt',
        'gluten, mjölk och äggfritt',
        'ägg- och mjölkallergi',
        'ägg, mjölk nej tack',
        'ägg eller mjölk går inte',
        'mjölk och ägg nej tack',
        'mindre mjölk',
        'utan kasein',
        'utan mejeri',
        'utan mejeriprodukter',
        'allergisk mot mjölkprotein',
        'allergisk mot komjölk',
        'utan mjlök',
        'utan mjökl',
        'mjölk är inte ok',
        'känslig för mjölk',
      ],
      'ägg': [
        'ägg- och nötallergi',
        'ägg- och mjölkallergi',
        'ägg och mjölkallergi',
        'nöt/äggfritt',
        'allergisk mot äggvita',
        'ägg och mjölk nej tack',
        'ägg nej tack och mjölk nej tack',
        'ägg mjölk nej tack',
        'ägg och mjölk ej ok',
        'vi är känsliga för ägg',
        'utan ägula',
        'ägg, mjölk nej tack',
        'ägg, mjölk är inte ok',
        'no eggs',
        'utan äggprodukter',
        'utan ägge',
        'utan egg',
        'ägg vill vi inte ha',
      ],
      'gluten': [
        'gluten och mjölkfritt',
        'gluten-, mjölk- och äggfritt',
        'allergisk mot vete',
        'utan vetemjöl',
        'utan glutne',
        'gluten-fri',
      ],
      'soja': ['utan sojasås', 'utan sojaprodukter'],
      'nötter': [
        'nöt och äggfritt',
        'nöt-fri',
        'no nuts',
        'without nuts',
        'alergisk mot nötter',
        'allegisk mot nötter',
        'allergsik mot nötter',
        'utam nötter',
        'utna nötter',
        'utann nötter',
        'ytan nötter',
        'utannötter',
        'nötalergi',
        'känslig mot nötter',
        'nötter överkänslig',
        'blir sjuk av nötter',
        'nötter går bort',
        'nötter och räkor nej tack',
        'räkor, nötter nej tack',
        'utan nötprodukter',
        'utan nöttre',
        'utan nötre',
        'utan nötterrr',
        'nötter är inte ok',
        'nötter får inte vara i',
        'nötter klarar inte sonen',
        'ingen pasta med nötter',
        'inget recept med nötter',
        'nötter och ägg är inte ok',
        'nej nötter',
        'nötter nej',
        'nej tack nötter',
        'nötter inte',
        'nötter ej',
        'nötter aldrig',
        'nötter vill vi inte ha',
        'exkl nötter',
        'som saknar nötter',
        'fri nötter',
        'utn nötter',
        'uta nötter',
        'utan no\u0308tter',
      ],
      'jordnötter': ['utan jordnötsprodukter', 'utan jordnötssmör'],
      'fisk': [
        'utan fiskar',
        'utan fiks',
        'fisk är inte ok',
        'något annat än fisk',
      ],
      'skaldjur': ['utan skaldjursprodukter', 'utan fisk skaldjur'],
      'kräftdjur': [
        'utan fisk räkor',
        'räkor är inte ok',
        'räkor inte',
        'räkor och nötter nej tack',
        'räkor, nötter nej tack',
        'räkor går bort',
        'ta bort allt med räkor',
        'inget med nötter eller räkor',
        'nej till nötter och räkor',
        'utan spår av nötter och räkor',
        'utan spår av musslor och räkor',
        'utan rester av musslor, räkor',
        'ta bort allt med musslor och räkor',
        'inget med nötter, med räkor',
        'räkor nej tack och nötter nej tack',
        'räkor går bort och nötter går bort',
        'räkor nötter nej tack',
        'räkor och nötter ej ok',
        'en är allergisk mot nötter och en mot räkor',
        'en är allergisk mot nötter, en mot räkor',
        'vi är känsliga för räkor',
        'överkänsliga för räkor',
        'räkor och nötallergi',
        'nötallergi och räkor',
        'räkor är inget för oss',
        'räkor, inte ok',
        'utan smak av räkor',
        'inte för mycket räkor',
        'vill inte att vi ska ha räkor',
        'med räkor och med nötter går inte',
        'räkor gör mig sjuk',
        'ingen soppa med räkor',
        'vi vill inte ha pasta med räkor',
        'inget recept med räkor',
        'inte kyckling med räkor',
        'undvik pasta med räkor',
        'skippa pasta med räkor',
        'något annat än pasta med räkor',
        'utan sås med räkor',
        'utan mat med nötter, med räkor',
        'ingen soppa med nötter, ingen med räkor',
        'räkor klarar inte magen',
        'räkor hatar sonen',
        'räkor ogillar min man',
        'räkor inte i maten',
        'räkor, inte för oss',
        'nötter och räkor fungerar inte för oss',
        'räkor undviker vi alltid',
        'räkor aldrig mer',
        'räkor hoppar vi över',
        'barnen vägrar räkor',
        'trött på räkor',
        'nog med räkor',
        'räkor vill ingen äta',
        'räkor äter ingen hemma',
        'räkor vägrar barnen äta',
        'räkor, inga alls',
        'räkor, inget sånt',
        'räkor är gott men ingen tål dem',
        'räkor har vi inga hemma',
        'räkor hoppar vi över den här gången',
        'tål inte lök, får utslag om hon äter räkor',
        'utan lök, helst räkor också bort',
        'utan lök men räkor också',
        'inga gurkor, helst inget med räkor',
        'nötter men inte räkor vill vi inte ha',
        'räkor är uteslutet',
        'sluta föreslå räkor',
        'byt ut räkor mot något annat',
        'allergisk mot nötter, vill ha räkor borta',
        'utan såna där räkor',
        'räkor? nej',
        'räkor fritt',
        'utan räjor',
        'utan rökor',
        'utan rester av räkor',
      ],
    };
    for (final MapEntry(key: allergen, value: texts) in cases.entries) {
      for (final text in texts) {
        test('"$text" ($allergen)', () {
          final has = {
            for (final r in all)
              if (r.tagResult!.getAllergenStatus(allergen) == TriState.contains)
                r.id,
          };
          expect(has, isNotEmpty);
          expect(found(text).intersection(has), isEmpty, reason: 'search');
          if (_read(text).unclear == null) {
            expect(allowed(text).intersection(has), isEmpty, reason: 'day');
          }
        });
      }
    }

    // The second food of a sentence is the one that gets lost.
    const foods = {
      'räkor': 'kräftdjur',
      'ägg': 'ägg',
      'nötter': 'nötter',
      'fisk': 'fisk',
      'mjölk': 'mjölk',
      'musslor': 'blötdjur',
      'mandel': 'trädnötter',
    };
    for (final sentence in [
      'utan A B',
      'utan A, B',
      'inget med A eller B',
      'inget med A och inget med B',
      'utan spår av A och B',
      'ta bort allt med A och B',
      'nej till A och B',
      'A nej tack och B nej tack',
      'A B nej tack',
      'A och B ej ok',
      'A, B går bort',
      'A och B är inget för oss',
      'A och B-allergi',
      'allergisk mot A men också B',
      'en är allergisk mot A och en mot B',
      'sonen är allergisk mot A, dottern mot B',
      'en tål inte A, den andra B',
      'kan inte äta A, inte heller B',
      'A gör mig sjuk och B också',
      'vi är känsliga för A och B',
      'A och B vill ingen äta',
      'A, B, inget sånt',
      'A och B, inga alls',
      'ingen soppa med A, ingen med B',
      'utan mat med A, med B',
      'B-allergi, A',
    ]) {
      test('both foods of "$sentence" are refused', () {
        for (final a in foods.keys) {
          for (final b in foods.keys.where((b) => b != a)) {
            final text = sentence.replaceAll('A', a).replaceAll('B', b);
            final has = {
              for (final r in all)
                if ([foods[a]!, foods[b]!].any(
                  (k) => r.tagResult!.getAllergenStatus(k) == TriState.contains,
                ))
                  r.id,
            };
            expect(found(text).intersection(has), isEmpty, reason: text);
            if (_read(text).unclear == null) {
              expect(allowed(text).intersection(has), isEmpty, reason: text);
            }
          }
        }
      });
    }

    // The food before the no is refused, and it may be one the app does not
    // know as a food, so the no is never read as being about what follows.
    for (final food in [
      'tofu',
      'edamame',
      'bullar',
      'ansjovis',
      'strömming',
      'majonnäs',
      'pesto',
      'lax',
      'räkor',
      'pasta med ansjovis',
    ]) {
      for (final no in [
        ' nej tack',
        ', nej tack',
        ' nej',
        '? nej tack',
        ' inte',
        ' ej',
        ' inga',
        ' inte ok',
        ' är inte ok',
        ' inte nu',
        ' nä tack',
        ' nej räkor',
        ' utan tack',
      ]) {
        test('"$food$no" is not read as a wish for it', () {
          final reading = _read('$food$no');
          expect(
            reading.unclear != null || reading.words.isEmpty,
            isTrue,
            reason: '${reading.words}',
          );
        });
      }
    }

    test('a no that may be about more than its own word asks', () {
      for (final text in [
        'utan nötter, gärna slippa musslor',
        'utan räkor, helst undvika mandel',
        'utan lök, gärna mindre räkor',
        'utan lök helst noll räkor',
        'utan lök, gärna uteslut räkor',
        'utan lök, hellre aldrig räkor',
        'inge räkor',
        'räkor, tofu, lök nej tack',
        'räkor, lök, tofu, tomat nej tack',
        'tofu, lök, tomat nej tack',
        'lök, tofu, tomat nej tack',
        'räkor; tofu; lök nej tack',
        'räkor, tofu, lök går bort',
        'räkor, sesam- och nötallergi',
        'ägg, sesam- och nötallergi',
        'räkor, tofu- och nötallergi',
        'räkor, tofu och nötallergi',
        'räkor-, tofu och nötallergi',
        'räkor, tofu samt nötallergi',
        'nä tack räkor',
      ]) {
        expect(_read(text).unclear, isNotNull, reason: text);
        expect(found(text), isEmpty, reason: text);
      }
    });

    test('a word that ends in "-känslig" or "-problem" asks', () {
      for (final text in [
        'nötöverkänslig',
        'jag är nötöverkänslig',
        'glutenöverkänslig',
        'mjölköverkänslighet',
        'pasta, glutenöverkänslig',
        'räkor, tofu och nötöverkänslighet',
        'laktosproblem',
        'nöthatare',
      ]) {
        expect(_read(text).unclear, isNotNull, reason: text);
        expect(found(text), isEmpty, reason: text);
      }
    });

    test('an allergen beside a no is no wish without "med"', () {
      for (final text in [
        'mjölk äggfritt',
        'soja nötfritt',
        'mjölk, nötallergi',
        'mjölk nötallergi',
        'nötter, äggallergi',
        'gluten, laktosintolerant',
        'mjölk, inte nötter',
        'nötter utan ägg',
        'gluten-, max 20 min, nötallergi',
        for (final named in [
          'mejeri',
          'mejeriprodukter',
          'mjölkprotein',
          'vete',
          'vetemjöl',
          'spannmål',
          'cashewnötter',
          'hasselnötter',
          'mandel',
          'nötterna',
        ]) ...['$named, äggallergi', '$named äggfritt'],
      ]) {
        expect(_read(text).unclear, isNotNull, reason: text);
      }
      expect(_read('räkor, tofu, och nötfritt').unclear, 'räkor');
    });

    test('a list that ends in "-fritt" asks about the allergen in it', () {
      for (final text in [
        'räkor, tofu och nötfritt',
        'räkor, lök och nötfritt',
      ]) {
        expect(_read(text).unclear, 'räkor', reason: text);
      }
    });

    test('an accent does not cut the refused word short', () {
      final creme = wishRecipe('c', ingredients: const ['2 dl crème fraiche']);
      for (final text in ['utan crème fraiche', 'utan creme fraiche']) {
        expect(_read(text).allows(creme), isFalse);
        expect(_read(text).words, isEmpty);
      }
    });

    test('a no that is clear asks nothing and keeps the wish', () {
      const wishes = {
        'fisk men inte nötter': ['fisk'],
        'fisk utan nötter': ['fisk'],
        'räkor utan nötter': ['rakor'],
        'mandelkaka utan ägg': ['mandelkaka'],
        'vetebröd utan mjölk': ['vetebrod'],
        'sojafärs utan lök': ['sojafars'],
        'glutenfri sojawok': ['sojawok'],
        'pasta med nötter utan ägg': ['pasta', 'notter'],
        'kyckling, inga nötter, max 20 min': ['kyckling'],
        'gryta utan köttfärs': ['gryta'],
        'glutenfri fisk': ['fisk'],
        'glutenfria räkor': ['rakor'],
        'nötfri räkgryta': ['rakgryta'],
        'valfri fisk': ['fisk'],
        'glutenfri fisk utan nötter': ['fisk'],
        'utan nötter med fisk': ['fisk'],
        'inga nötter, gärna fisk': ['fisk'],
        'vi vill ha fisk, sonen är allergisk mot nötter': ['fisk'],
        'räkor är gott': ['rakor'],
        'fisk går bra': ['fisk', 'gar'],
        'utan nötter, med fisk': ['fisk'],
        'inte pasta, hellre fisk': ['fisk'],
        'vi ska ha fisk utan nötter': ['ska', 'fisk'],
        'paella utan musslor med räkor': ['paella', 'rakor'],
        'soppa utav fisk': ['soppa', 'utav', 'fisk'],
        'nötter': ['notter'],
        'lök är inte ok': <String>[],
        'barnen tål inte nötter': <String>[],
        'utan spenat': <String>[],
        'utan glass': <String>[],
        'nötter är inte ok': <String>[],
        'vegetariskt, lök nej tack': <String>[],
        'räkor-, ägg- och nötallergi': <String>[],
        'vegetariskt, ägg- och nötallergi': <String>[],
        'räkor, nötallergi': ['rakor'],
        'pasta och nötfritt': ['pasta'],
        'mjölk-, och äggfritt': <String>[],
        'mjölk- äggfritt': <String>[],
        'nötter, och mjölkfritt': <String>[],
        'räkor, tofu, inte lök': ['rakor', 'tofu'],
        'nötter och ägg nej tack': <String>[],
        'utan mejeri': <String>[],
        'utan räkor': <String>[],
        'utan koriander': <String>[],
      };
      wishes.forEach((text, words) {
        expect(_read(text).unclear, isNull, reason: text);
        expect(_read(text).words, words, reason: text);
      });
    });
  });

  group('diet and time', () {
    for (final text in ['något snabbt vegetariskt', 'nagot vegetariskt']) {
      test('"$text" offers no dish that is not known to be vegetarian', () {
        expect(allowed(text), isNot(contains(shrimpCocktail)));
        for (final r in all.where((r) => allowed(text).contains(r.id))) {
          expect(
            r.tagResult!.getDietaryStatus('vegetarisk'),
            TriState.free,
            reason: r.title,
          );
        }
        expect(_read(text).words, isEmpty);
      });
    }

    test('"vegetariskt" offers the vegetarian dish', () {
      expect(allowed('vegetariskt'), contains(veganAubergine));
    });

    test('a time is a demand, a slower or untimed dish is left out', () {
      final ids = allowed('max 20 minuter');
      expect(ids, isNotEmpty);
      for (final r in all.where((r) => ids.contains(r.id))) {
        expect(r.timeMinutes, lessThanOrEqualTo(20));
      }
      expect(_read('soppa under 30 minuter').words, ['soppa']);
    });
  });

  group('words to look for', () {
    test('only what is wished for is looked for', () {
      expect(_read('något snabbt med fisk utan nötter').words, ['fisk']);
      expect(_read('fisk men inga räkor').words, ['fisk']);
      expect(_read('något med').words, isEmpty);
      expect(_read('något med').hasDemands, isFalse);
      expect(_read('fisk soppa').hasDemands, isFalse);
    });

    test('an ingredient is left out in its other forms', () {
      bool allows(String text, String ingredient) => _read(
        text,
      ).allows(wishRecipe('r', ingredients: [ingredient]));

      expect(allows('utan mandlar', '50 g mandel'), isFalse);
      expect(allows('utan mandel', '10 mandlar'), isFalse);
      expect(allows('utan morötter', '1 morot'), isFalse);
      expect(allows('utan ål', '1 rökt ål'), isFalse);
      expect(allows('utan lökar', '1 gul lök'), isFalse);
      expect(allows('utan lökar', '1 vitlök'), isTrue);
    });
  });

  // BUT-2652. Beside a food people are allergic to, every word must be plain;
  // anything else is asked about. Each list holds more ways than the rule was
  // written from, so a rule for one word does not pass.
  group('a no without a word for no', () {
    void isKeptOut(String text, String food) {
      final wish = _read(text);
      expect(wish.words, isNot(contains(food)), reason: text);
      final dish = wishRecipe(
        'x',
        title: '$food i ugn',
        ingredients: ['200 g $food'],
        nuts: TriState.unknown,
      );
      expect(wish.allows(dish), isFalse, reason: text);
      expect(
        RecipeSearchMatcher.filter([dish], text),
        isEmpty,
        reason: 'search: $text',
      );
      expect(
        wish.unclear != null || wish.hasDemands,
        isTrue,
        reason: 'neither asked about nor refused: $text',
      );
    }

    test('what the food does or is keeps it out or is asked about', () {
      for (final said in [
        'ger utslag',
        'utgår',
        'ska bort',
        'funkar inte',
        'kliar',
        'ger klåda',
        'ger magknip',
        'får sonen att må dåligt',
        'är livsfarligt',
        'är bannlysta',
        'bortvalda',
        'hoppas över',
        'går fetbort',
        'blä',
        ', usch',
        'orkar min kropp aldrig',
        'bränner i munnen',
        'tackar vi för oss',
        'kan döda mig',
        'får du själv äta',
        'låter vi bli',
        'ställer till det för magen',
        'är läskigt',
        'svimmar sonen av',
        '= sjukhus',
        'nehej',
      ]) {
        isKeptOut('räkor $said', 'rakor');
      }
      for (final said in [
        'strunta i',
        'usch',
        'låt bli',
        'håll dig borta från',
        'rata',
        'slopa',
        'jag dör av',
        'chock av',
        'epipen',
        'dottern avskyr',
        'byt ut',
        'hoppa',
      ]) {
        isKeptOut('$said räkor', 'rakor');
      }
    });

    test('the words round the food are a closed list, not a shape', () {
      for (final text in [
        // Words that end like a way of cooking or an adjective.
        'tröttnat på räkor',
        'lessnat på räkor',
        'slutat med räkor',
        'hatade räkor',
        'ratat räkor',
        'förkastade räkor',
        'bortglömda räkor',
        'hemska räkor',
        'otäcka räkor',
        'värdelöst räkor',
        // What is done to the food.
        'kasta räkorna',
        'släng räkorna',
        'räkor rensas bort',
        'räkor avvisas',
        'räkor spärras',
        'mormor ratar räkor',
        // Any word after a place word.
        'räkor på förbudslistan',
        'räkor på svartlistan',
        'räkor i soporna',
        'räkor till sjukhuset',
        'räkor för döden',
        // Swaps and comparisons.
        'det räcker med räkor',
        'istället för räkor',
        'lax istället för räkor',
        'byt räkor mot tofu',
        'byt räkorna',
        'räkor, byt',
        'hellre kyckling än räkor',
        'kyckling före räkor',
        // Beside a word that is a food or ends like one.
        'räkor magsyra',
        'räkor kris',
        'räkkris',
        // Too much, too often, none.
        'för mycket räkor',
        'räkor blir för mycket',
        'räkor bara om vi måste',
        'klar med räkor',
        'trött på räkor',
        '0 räkor',
        'räkor hm',
        'räkor åt gästerna',
        'räkor, nej',
        'räkor, nej, nej',
        'räkor, 👎',
        'räkor, usch',
        'räkor, aldrig',
        'se upp med räkor',
        // Plain words apart, a no together.
        'låta räkor',
        'räkor lat bli',
        'räkor stör',
        'hej då räkor',
        // Other forms of words that may say no.
        'göra sig av med räkorna',
        'bli av med räkorna',
        'räkor vi passar',
        'räkor spar vi',
        'spar räkor till gästerna',
        'sparar räkorna',
        'vi är mot räkor',
        'sjuk av räkor',
        'räkor kan du äta själv',
        // Signs.
        'räkor 👎',
        '🚫 räkor',
        'räkor :(',
      ]) {
        isKeptOut(text, 'rakor');
      }
      for (final text in ['tröttnat på fisk', 'hatad fisk', 'fisk i soporna']) {
        isKeptOut(text, 'fisk');
      }
      for (final text in ['nötkris', 'nötfara', 'nötter på förbudslistan']) {
        isKeptOut(text, 'notter');
      }
    });

    test('a swap, a move or a way of cooking is still a plain wish', () {
      for (final text in [
        'byt tisdag till räkor',
        'fisk på måndag, byt tisdag till pasta',
        'flytta fisken till torsdag',
        'fisk istället för kött',
        'handskalade räkor med aioli',
        'ugnsbakad lax med dillsås',
        'rökt lax med pepparrotskräm',
        'musslor i vitt vin',
        'räkor för barnen',
        'fiskpinnar åt barnen',
        'något som passar med räkor',
        'jag vill göra fiskgryta',
        'gräddsås',
        'graddsas',
      ]) {
        expect(_read(text).unclear, isNull, reason: text);
      }
    });

    test('a slip in the word beside the food is asked about', () {
      expect(_read('räkor med avokdo').unclear, 'avokdo');
    });

    test('a food outside the allergens too, for the ways that are known', () {
      for (final said in [
        'utgår',
        'ger utslag',
        'kliar',
        'strunta i',
        'usch',
      ]) {
        isKeptOut('tomat $said', 'tomat');
      }
    });

    test('an ending that turns the food down is asked about', () {
      for (final word in [
        'nötsjuka',
        'räksjuk',
        'räkfobiker',
        'nötfobisk',
        'räkreagerar',
        'mjölkfattig',
        'laktosfattig',
        'glutenfattigt',
        'laktosreducerad',
        'glutenreducerat',
        'mjölksnål',
        'nötlös',
        'nötskräck',
        'nötrestriktion',
        'nötavvisande',
        'räktrauma',
        'fiskhatarna',
        'mjölksensitiv',
        'nötdiet',
        'jordnötschock',
      ]) {
        expect(_read(word).unclear, isNotNull, reason: word);
        expect(found(word), isEmpty, reason: word);
      }
      expect(_read('köttfattig').unclear, isNotNull);
      for (final word in ['benlös fisk', 'fettsnål lax']) {
        expect(_read(word).unclear, isNull, reason: word);
      }
    });

    test('a food by another name is the allergen it is made of', () {
      const names = {
        'jordnötsproduktsallergi': 'jordnötter',
        'jordnötsprodukterfritt': 'jordnötter',
        'spannmålsproduktsfritt': 'gluten',
        'utan spannmålsprodukter': 'gluten',
        'mjölkpulverfritt': 'mjölk',
        'utan mjölkpulver': 'mjölk',
        'mjölkproteinallergi': 'mjölk',
        'peanutsallergi': 'jordnötter',
        'peanutfritt': 'jordnötter',
        'utan peanuts': 'jordnötter',
        'trädnötallergi': 'trädnötter',
        'utan trädnöt': 'trädnötter',
        'utan glutin': 'gluten',
        'utan mjölkk': 'mjölk',
        'soyfritt': 'soja',
        'soyallergi': 'soja',
        'utan soya': 'soja',
        'coeliaki': 'gluten',
        'svaveldioxidfritt': 'sulfiter',
      };
      names.forEach((text, allergen) {
        final wish = _read(text);
        expect(wish.unclear, isNull, reason: text);
        final unknown = wishRecipe('x', title: 'Gryta', nuts: TriState.unknown);
        expect(wish.allows(unknown), isFalse, reason: '$text, $allergen');
      });
    });

    test('what goes into a dish is asked about beside a no', () {
      for (final text in [
        'smör, nötallergi',
        'grädde, nötallergi',
        'ost, nötallergi',
        'sojasås, nötallergi',
        'smör, grädde, nötallergi',
        'yoghurt och ost, äggallergi',
        'fetaost, sojafritt',
        'bearnaisesås, nötallergi',
        'havregrädde, nötallergi',
        'hoisinsås, sesamallergi',
        'mjölkpulver, äggallergi',
        'peanuts, äggallergi',
        'ost, inte nötter',
      ]) {
        expect(_read(text).unclear, isNotNull, reason: text);
        expect(RecipeSearchMatcher.unclear(text), isNotNull, reason: text);
        expect(found(text), isEmpty, reason: text);
      }
      for (final text in [
        'pasta med ost utan nötter',
        'utan nötter, gärna med grädde',
        'utan nötter, med ost',
        'pasta med ost och grädde utan nötter',
        'pesto utan nötter',
        'äggfri majonnäs',
        'laktosfri grädde',
        'köttfärssås, nötallergi',
        'kycklingbröst, nötallergi',
      ]) {
        expect(_read(text).unclear, isNull, reason: text);
      }
    });

    test('a no with a slip in it is still a no', () {
      for (final no in [
        'nejtack',
        'aldri',
        'aldrg',
        'inkte',
        'innget',
        'ingaa',
        'intee',
        'uten',
        'udnvik',
        'undvikk',
        'inge',
      ]) {
        isKeptOut('$no räkor', 'rakor');
      }
      for (final no in ['nejtack', 'nejj', 'aldri', 'nää tack']) {
        isKeptOut('räkor $no', 'rakor');
      }
    });

    test('a plain no needs no question', () {
      expect(_read('fisk som inte är torr').words, ['fisk']);
      // A way of cooking can be checked for, so it is no mere opinion.
      expect(_read('fisk som inte är friterad').unclear, isNotNull);
      for (final text in [
        'inte fisk igen',
        'fisk vill vi inte ha',
        'fisk utgår',
      ]) {
        expect(_read(text).unclear, isNull, reason: text);
        expect(_read(text).words, isEmpty, reason: text);
      }
      // These may refuse the second food too, so they stay questions.
      for (final text in [
        'utan nötter med mandel',
        'utan nötter pasta och räkor',
        'utan nötter pasta, räkor',
        'utan nötter pasta med mandel',
        'utan nötter pasta med tofu',
        'utan nötter pasta med tahini',
        'utan nötter gryta till halloumi',
        'nötter passar alla vuxna',
        'räkor passar ikväll',
        'räkor passar idag',
        'utan mjölk gryta med kyckling',
        'utan nötter kyckling',
        'utan ägg bröd',
        'utan nötter pasta, på fredag',
        'utan nötter pasta med fredag',
        'utan nötter pasta och fredag',
        'utan nötter pasta på tahini',
        'utan nötter gryta på halloumi',
        'utan nötter tack pasta',
        'tål inte nötter pasta',
        'skippa nötter pasta',
        'räkor utan nötter pasta',
      ]) {
        expect(_read(text).unclear, isNotNull, reason: text);
      }
    });

    test('a dish right after "utan nötter" is the wish (BUT-2666)', () {
      const wishes = {
        'utan nötter pasta': ['pasta'],
        'utan ägg soppa': ['soppa'],
        'utan mjölk gryta på fredag': ['gryta', 'fredag'],
        'utan nötter middag': <String>[],
      };
      wishes.forEach((text, words) {
        final wish = _read(text);
        expect(wish.unclear, isNull, reason: text);
        expect(wish.words, words, reason: text);
        final unknown = wishRecipe('x', nuts: TriState.unknown);
        expect(wish.allows(unknown), isFalse, reason: text);
      });
      expect(
        allowed('utan nötter pasta'),
        isNot(contains(cashewWokId)),
      );
    });

    // BUT-2666: every word is plain, and together they say no.
    test('a food left to someone else is asked about', () {
      const texts = {
        'rakor': [
          'räkor bara för pappa',
          'räkor bara till sambon',
          'räkor, bara mamma',
          'bara pappa äter räkor',
          'bara jag kan äta räkor',
          'räkor äter bara mamma',
          'räkor är bara min grej',
          'räkor enbart till mamma',
          'räkor endast för de vuxna',
          'räkor är för pappa',
          'räkor kan du ta',
          'räkor äter han',
          'räkor tar pappa',
          'räkor vet ni hur det går',
          'allt men räkor',
          'vad som helst men räkor',
          'lite av varje men räkor',
          'räkor räcker det med',
          'räkor blir jag röd av',
          'räkor bara för',
          'räkor bara i gryta',
          'räkor bara till gryta',
          'räkor bara gäster',
          'räkor hon passar alla',
          'räkor passar',
          'räkor passar, tack',
        ],
        'fisk': ['det är bara mamma som äter fisk', 'fisk är till farsan'],
        'avokado': ['avokado bara för pappa'],
      };
      texts.forEach((food, all) {
        for (final text in all) {
          isKeptOut(text, food);
        }
      });
    });

    test('what someone gets from a food outside the allergens is asked', () {
      const texts = {
        'kiwi': [
          'kiwi svider',
          'kiwi sticker i munnen',
          'kiwi retar halsen',
          'kiwi kan svida',
          'kiwi mår jag konstigt av',
          'svider av kiwi',
          'kiwi passar jag',
        ],
        'tomat': [
          'tomat bränner',
          'jag blir röd av tomat',
          'tomat är läskigt',
          'blåsor av tomat',
          'tomat klias jag av',
          'tomat passar vi',
        ],
        'banan': ['banan ger blåsor', 'banan gör mig prickig'],
        'ananas': ['ananas får tungan att domna'],
      };
      texts.forEach((food, all) {
        for (final text in all) {
          isKeptOut(text, food);
        }
      });
    });

    // "Gasar" was read as another form of "gäst".
    test('a verb after a food is not taken for a plain word like it', () {
      const texts = {
        'broccoli': ['broccoli gasar', 'broccoli gasar i magen'],
        'rakor': ['räkor gasar'],
        'lok': ['lök gasar'],
      };
      texts.forEach((food, all) {
        for (final text in all) {
          isKeptOut(text, food);
        }
      });
    });

    test('a food that waits until someone is away is asked about', () {
      const texts = {
        'rakor': [
          'räkor när barnen är hos sin pappa',
          'räkor på fredag när barnen är hos farmor',
        ],
        'ost': ['ost om sonen är hos sin pappa'],
        'fisk': ['fisk när pappa är borta'],
      };
      texts.forEach((food, all) {
        for (final text in all) {
          isKeptOut(text, food);
        }
      });
    });

    test('a food for when someone is home or comes is plain', () {
      for (final text in [
        'fiskpinnar när barnen är hemma',
        'fisk när vi får gäster',
        'fisk när vi är hemma på fredag',
        'pannkakor när farfar äter hos oss',
        'kyckling kokar vi på tisdag',
        'lax steker vi på fredag',
      ]) {
        expect(_read(text).unclear, isNull, reason: text);
        expect(RecipeSearchMatcher.unclear(text), isNull, reason: text);
      }
    });

    test('praise, an amount and a day beside a food are plain', () {
      for (final text in [
        'ägg mums',
        'mums med lax',
        'lax är underbart',
        'jättegoda räkor',
        'lax passar på fredag',
        'lax passar oss på fredag',
        'ostpaj passar på torsdag',
        'bara räkor och aioli',
        'räkor bara på fredag',
        'bara en gång med fisk',
        'bara något enkelt med lax',
        'jag vill bara ha lax',
        'enbart räkor',
        'räkor äter mamma gärna',
        'lax kan du föreslå',
        // Foods outside the allergens, as they are searched for.
        'kyckling lår',
        'puré av palsternacka',
        'kyckling passar på fredag',
        'kyckling räcker till alla',
        'kyckling gör vi på tisdag',
        'det blir soppa av morot',
        'kyckling som ger mersmak',
        'hirs flingor',
        'körsbär sur',
        'räkor, bara hemma',
        'räkor doftar gott',
        'lax doftar underbart',
        'lax som passar på fredag',
        'fisk som passar barnen',
      ]) {
        expect(_read(text).unclear, isNull, reason: text);
        expect(RecipeSearchMatcher.unclear(text), isNull, reason: text);
      }
    });

    test('a plain wish with such a food is never asked about', () {
      for (final text in [
        'räkor',
        'stekt ägg på macka',
        'något fräscht med tonfisk',
        'krämig pasta med räkor och vitlök',
        'thailändsk röd curry med räkor',
        'marinerade räkor på spett',
        'grillad tonfisk med mangosalsa',
        'ugnsbakad torsk med äggsås',
        'varm smörgås med skinka och ost',
        'gnocchi med brynt smör och salvia',
        'lax med äppelsallad och pepparrot',
        'korv stroganoff med grädde',
        'caesarsallad med räkor',
        'räksallad till lunch',
        'lyxig hummersoppa på lördag',
        'barnens favorit med fisk',
        'vill ha fisk minst två gånger',
        'fisk som går snabbt att laga',
        'pesto med pinjenötter',
        'lax wellington',
        'räkor med avokado',
        'fisk eller kyckling',
        'kräftskiva',
        'fiskfärs',
        'äggwrap',
        'mandelkaka',
        'sushi',
      ]) {
        expect(_read(text).unclear, isNull, reason: text);
        expect(RecipeSearchMatcher.unclear(text), isNull, reason: text);
      }
    });

    test('a word the search skips does not turn a no into a search', () {
      for (final text in ['jag dör av jordnötter', 'räkor får du själv äta']) {
        expect(RecipeSearchMatcher.unclear(text), isNotNull, reason: text);
        expect(found(text), isEmpty, reason: text);
      }
    });
  });

  group('the search boxes', () {
    test('a title found by its name never breaks the demand in it', () {
      const title = 'Nötfri lax som ger mersmak';
      List<Recipe> search(TriState nuts) => RecipeSearchMatcher.filter([
        wishRecipe('x', title: title, ingredients: ['600 g lax'], nuts: nuts),
      ], title);
      expect(search(TriState.contains), isEmpty);
      expect(search(TriState.free), hasLength(1));
    });

    test('a dish or a name beside a food is an ordinary search', () {
      Recipe dish(String title, String row) =>
          wishRecipe(title, title: title, ingredients: [row]);
      final dishes = [
        dish('Pannkakor med sylt', '6 dl mjölk'),
        dish('Mammas ostkaka', '1 l mjölk'),
        dish('Kycklinggryta', '2 dl jordnötter'),
        dish('Lax som ger mersmak', '600 g lax'),
      ];
      const finds = {
        'pannkakor mjolk': 'Pannkakor med sylt',
        'pannkakor mjölk': 'Pannkakor med sylt',
        'mjölk pannkakor': 'Pannkakor med sylt',
        'mammas ostkaka': 'Mammas ostkaka',
        'kyckling jordnötter': 'Kycklinggryta',
        // "Ger" may say no to a food, but not in the name of a dish.
        'lax som ger mersmak': 'Lax som ger mersmak',
        'lax som ger': 'Lax som ger mersmak',
      };
      finds.forEach((text, title) {
        expect(
          RecipeSearchMatcher.filter(dishes, text).map((r) => r.title),
          [title],
          reason: text,
        );
      });
      for (final text in ['laktosfri mjölk', 'pannkakor mjölk']) {
        expect(RecipeSearchMatcher.unclear(text), isNull, reason: text);
      }
      for (final text in [
        'mjölk, nötallergi',
        'smör, nötfritt',
        'glutenfri, mjölk',
        'lax får du själv äta',
        'mjölk får du själv dricka',
      ]) {
        expect(
          RecipeSearchMatcher.filter(dishes, text),
          isEmpty,
          reason: text,
        );
        expect(RecipeSearchMatcher.unclear(text), isNotNull, reason: text);
      }
    });

    test('a no that is not read finds a title by whole words (BUT-2666)', () {
      final peeled = wishRecipe('x', title: 'Räkor utan skal');
      List<Recipe> search(String text) =>
          RecipeSearchMatcher.filter([peeled], text);
      expect(search('räkor ut'), isEmpty);
      expect(RecipeSearchMatcher.unclear('räkor ut'), isNotNull);
      expect(search('räkor utan skal'), hasLength(1));
    });

    test('a title is matched by whole words, not by the start of one', () {
      final other = wishRecipe(
        'x',
        title: 'Räkor germanska',
        ingredients: ['200 g räkor'],
      );
      // "Ger" may say what the shrimps do to someone; here it only starts a word.
      expect(RecipeSearchMatcher.filter([other], 'räkor ger'), isEmpty);
    });

    test('the rest of the query is still looked for', () {
      expect(found('soppa utan räkor'), isNot(contains(shrimpSoup)));
      expect(found('soppa'), contains(shrimpSoup));
      expect(found('aubergin utan räkor'), {veganAubergine});
    });

    test('a query being typed neither empties the list nor shows nuts', () {
      expect(found('wok utan'), contains(cashewWokId));
      expect(found('wok utan n'), contains(cashewWokId));
      for (final text in [
        'utan nöt',
        'utan nött',
        'utan nötte',
        'utan nöter',
      ]) {
        expect(found('wok $text'), isNot(contains(cashewWokId)), reason: text);
        expect(found(text), isNot(contains(cashewWokId)), reason: text);
      }
    });

    test('a dish named after what it lacks is found unless it has it', () {
      final unknown = wishRecipe(
        'u',
        title: 'Bullar utan nötter',
        nuts: TriState.unknown,
      );
      final wrong = wishRecipe(
        'w',
        title: 'Bullar utan nötter',
        nuts: TriState.contains,
      );

      bool finds(Recipe r) =>
          RecipeSearchMatcher.matches(r, 'bullar utan nötter');
      expect(finds(unknown), isTrue);
      expect(finds(wrong), isFalse);
      expect(RecipeSearchMatcher.matches(unknown, 'utan nötter gott'), isFalse);
    });

    test('a no it cannot read finds nothing and says which words', () {
      for (final (query, phrase) in [
        ('räkor vill ingen äta', 'ingen äta'),
        ('nötter, inget sånt', 'inget sånt'),
        ('räkor men inte friterade', 'inte friterade'),
        ('tofu nej tack', 'tofu nej tack'),
        ('räkfritt', 'räkfritt'),
      ]) {
        expect(found(query), isEmpty, reason: query);
        expect(RecipeSearchMatcher.unclear(query), phrase);
      }
      expect(RecipeSearchMatcher.unclear('utan nötter'), isNull);
      expect(RecipeSearchMatcher.unclear('räkor'), isNull);
      expect(RecipeSearchMatcher.unclear('glutenfri kaka'), isNull);
    });

    test('"fisk men inte lax" looks for fish', () {
      expect(_read('fisk men inte lax').words, ['fisk']);
      expect(found('fisk men inte lax'), isNotEmpty);
    });

    test('the same query is read again for another list', () {
      expect(found('utan nötter'), isNotEmpty);
      expect(RecipeSearchMatcher.filter([cashewWok()], 'utan nötter'), isEmpty);
      expect(RecipeSearchMatcher.filter([cashewWok()], 'nötter'), hasLength(1));
    });
  });

  // BUT-2679: "utan rämor" showed the shrimp dishes.
  for (final (typed, meant) in const [
    ('utan rämor', 'utan räkor'),
    ('utan mande', 'utan mandel'),
    ('utan sja', 'utan soja'),
    ('inte risk', 'inte fisk'),
  ]) {
    test('"$typed" lets nothing through that "$meant" keeps out', () {
      expect(allowed(typed).difference(allowed(meant)), isEmpty);
      expect(allowed(meant), hasLength(lessThan(all.length)));
    });
  }

  for (final (typed, meant) in const [
    ('tan mandel', 'utan mandel'),
    ('ite fisk', 'inte fisk'),
    ('ing nötter', 'inga nötter'),
  ]) {
    test('"$typed" is read as "$meant"', () {
      expect(allowed(typed), allowed(meant));
      expect(allowed(typed), isNotEmpty);
    });
  }

  test(
    'a misspelled diet in a search still rules out what is not that diet',
    () {
      final meat = wishRecipe(
        'meat',
        title: 'Pasta',
        vegetarian: TriState.contains,
      );
      final green = wishRecipe('green', title: 'Pasta');
      expect(_read('vegetarsk pasta').allows(green), isTrue);
      expect(_read('vegetarsk pasta').allows(meat), isFalse);
    },
  );
}
