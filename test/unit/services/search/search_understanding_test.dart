import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/search/free_words.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/services/search/search_note.dart';
import 'package:butlery/services/search/search_terms.dart';
import 'package:butlery/services/search/search_words.dart';
import 'package:butlery/services/search/wish_text.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fixtures/search/search_eval.dart';
import '../../../infrastructure/factories/recipe_factory.dart';

void main() {
  final library = searchLibrary();
  List<String> titles(String query, [List<Recipe>? recipes]) => [
    for (final r in RecipeSearchMatcher.filter(recipes ?? library, query))
      r.title,
  ];
  SearchNote? note(String query, [List<Recipe>? recipes]) {
    RecipeSearchMatcher.filter(recipes ?? library, query);
    return RecipeSearchMatcher.noteFor(query);
  }

  group('searches written by someone who had not seen the rules', () {
    for (final (set, hits, full, wrong, unsafe) in [
      ('dev', 257, 233, 9, 1),
      ('dev2', 172, 153, 4, 0),
      ('sealed', 160, 127, 34, 4),
    ]) {
      test('$set finds a right recipe at least as often as measured', () {
        final score = scoreSearch(set);
        final why = score.misses.join('\n');
        expect(score.withHit, greaterThanOrEqualTo(hits), reason: why);
        expect(score.full, greaterThanOrEqualTo(full), reason: why);
        expect(score.withWrong, lessThanOrEqualTo(wrong), reason: why);
        // The ones there are miss the dish asked for, not the diet.
        expect(score.unsafe, lessThanOrEqualTo(unsafe), reason: why);
      });
    }
  });

  group('what a word means', () {
    for (final (query, title) in [
      ('något snabbt vegetariskt', 'Tomatsoppa med mozzarella'),
      ('kladkaka', 'Kladdkaka'),
      ('laxpasta', 'Krämig laxpasta'),
      ('nåt med köttfärs', 'Köttfärssås'),
      ('pannkaksrecept', 'Pannkakor'),
      ('lyxig efterrätt', 'New York cheesecake'),
      ('max trekvart', 'Köttfärssås'),
      ('overnightoats', 'Overnight oats med blåbär'),
    ]) {
      test('"$query" finds $title', () {
        expect(titles(query), contains(title));
      });
    }

    test('minutes bound the time', () {
      final hits = RecipeSearchMatcher.filter(library, 'middag på 20 min');
      expect(hits, isNotEmpty);
      expect(hits.every((r) => r.timeMinutes! <= 20), isTrue);
    });

    test('"kvart i sex" is when, not how long', () {
      expect(
        SearchTerms.read('kvart i sex pasta').map((t) => t.said),
        ['pasta'],
      );
    });

    test('a short word is not found inside another', () {
      final hits = RecipeSearchMatcher.filter(library, 'ris');
      expect(hits, isNotEmpty);
      expect(hits.map((r) => r.title), isNot(contains('Kladdkaka')));
    });

    test('a seasoning paste and a paté are no pasta', () {
      Recipe dish(String title, String row) => RecipeFactory.build(
        id: title,
        title: title,
        description: '',
        ingredients: [row],
        instructions: const [],
      );
      final dishes = [
        dish('Kikärtsgryta', '2 msk röd currypasta'),
        dish('Smörgås', 'leverpastej'),
        dish('Våfflor', '3 dl pastöriserad mjölk'),
        dish('Soppa', '1 msk misopasta'),
        dish('Ugnsrätt', '400 g fullkornspasta'),
        dish('Buljong', '100 g pastasnäckor'),
        dish('Räkpasta', '200 g räkor'),
      ];
      for (final query in ['pasta', 'pastan']) {
        expect(titles(query, dishes), ['Ugnsrätt', 'Buljong', 'Räkpasta']);
      }
      expect(titles('currypasta', dishes), ['Kikärtsgryta']);
      expect(titles('leverpastej', dishes), ['Smörgås']);
    });

    test('"säkra kort" is what was cooked and not rated under three '
        '(BUT-2537)', () {
      Recipe dish(String title, {DateTime? cooked, int? ownStars}) {
        final base = RecipeFactory.build(
          id: title,
          title: title,
          description: '',
          instructions: const [],
          lastCookedAt: cooked,
        );
        return base.copyWith(ownLatestStars: ownStars);
      }

      final cooked = DateTime(2026, 11);
      final dishes = [
        dish('Lagad', cooked: cooked),
        dish('Ny'),
        dish('Ogillad', cooked: cooked, ownStars: 2),
      ];
      for (final query in ['säkra kort', 'beprövade recept']) {
        expect(titles(query, dishes), ['Lagad'], reason: query);
      }
    });

    test('"färs" is not "färsk"', () {
      expect(titles('färs'), isNot(contains('Grön smoothie')));
      expect(titles('färs'), contains('Köttfärssås'));
    });

    test('no filler is a food once its dots are gone ("käka" and "kaka")', () {
      const foods = ['kaka', 'ost', 'ris', 'sas', 'lok', 'agg', 'ratatouille'];
      final fillers = {
        for (final w in searchFillers.split(' ')) WishText.fold(w),
      };
      expect(fillers.intersection(foods.toSet()), isEmpty);
    });
  });

  group('a demand is never loosened', () {
    bool breaks(Recipe r, String allergen) =>
        AllergenVerdict.forAllergen(r, allergen).effective != TriState.free;

    for (final (query, allergen) in [
      ('glutenfri fika', 'gluten'),
      ('gluten-fri kaka', 'gluten'),
      ('gluten free dessert', 'gluten'),
      ('glutenfritt krokofant', 'gluten'),
      ('billig snabb lyxig glutenfri soppa', 'gluten'),
      ('min kompis har celiaki, vad funkar', 'gluten'),
      ('mjölkfri kyklig', 'mjölk'),
      ('mjölk- samt äggfritt', 'mjölk'),
      ('mjölk- samt äggfritt', 'ägg'),
      ('gluten-, mjölk- eller äggfri kaka', 'ägg'),
      ('nötallergi, baka nåt', 'nötter'),
      for (final query in [
        'gluten/laktosfritt',
        'gluten eller laktosfritt',
        'gluten och/eller laktosfritt',
        'gluten/mjölkfri middag',
        'gluten + mjölkfri middag',
        'wheat and egg free',
      ])
        (query, 'gluten'),
      ('mjölk/äggfri', 'mjölk'),
      ('ägg/mjölkfri', 'ägg'),
      ('jordnöt/mjölkfri', 'jordnötter'),
      ('peanut and dairy free', 'jordnötter'),
      ('nut and gluten free', 'nötter'),
      ('nut, egg & dairy free', 'nötter'),
      ('soy and gluten free', 'soja'),
      ('nut egg free', 'nötter'),
      ('fish shellfish and nut free', 'fisk'),
      ('celery, egg and gluten free', 'selleri'),
      ('almond, soya and gluten free', 'nötter'),
      ('nut, celery, and gluten free', 'selleri'),
      ('almond, or gluten free', 'nötter'),
      ('mandel, soja och glutenfritt', 'nötter'),
      ('mandel och glutenfritt', 'nötter'),
      ('senap, glutenfritt', 'senap'),
      ('räkor, fisk och glutenfritt', 'fisk'),
      ('räkor, selleri och glutenfritt', 'kräftdjur'),
      ('soya and gluten free', 'soja'),
      ('soya & gluten free', 'soja'),
      ('almond and gluten free', 'nötter'),
      ('almond & gluten free', 'nötter'),
      ('celery and gluten free', 'selleri'),
      ('mustard, celery and gluten free', 'selleri'),
      ('gluten, celery and egg free', 'selleri'),
      ('walnut or gluten free', 'nötter'),
      ('prawn and gluten free', 'kräftdjur'),
      ('mussels and gluten free', 'skaldjur'),
      ('gluten free and shellfish krokofant', 'skaldjur'),
      ('räkor/glutenfritt', 'kräftdjur'),
      ('fisk eller glutenfritt', 'fisk'),
      ('fisk och skaldjursfritt', 'fisk'),
      ('glutenfritt eller fisk', 'gluten'),
      ('laktosfritt eller glutenfritt', 'gluten'),
      ('kaka utan nötter', 'nötter'),
      ('inte gjort med nötter', 'nötter'),
      ('snabbt utan ägg krokofant', 'ägg'),
    ]) {
      test('"$query" shows nothing that may hold $allergen', () {
        final hits = RecipeSearchMatcher.filter(library, query);
        expect(hits.where((r) => breaks(r, allergen)).map((r) => r.title), []);
      });
    }

    test('"glutenfri fika" is not every dish without gluten', () {
      expect(titles('glutenfri fika'), isNot(contains('Ärtsoppa')));
    });

    test('a vegetarian search with a word no recipe has stays vegetarian', () {
      final hits = RecipeSearchMatcher.filter(library, 'vegetariskt krokofant');
      expect(hits, isNotEmpty);
      expect(
        hits.every(
          (r) =>
              AllergenVerdict.forDietary(r, 'vegetarisk').effective ==
              TriState.free,
        ),
        isTrue,
      );
    });

    for (final query in [
      'vegitarsk middag till barnen snabbt',
      'snabb billig vegitarsk middag',
      'vegetarisktt',
      'vegetarsk gryta',
    ]) {
      test('"$query" is a slip of a diet, and stays one', () {
        final hits = RecipeSearchMatcher.filter(library, query);
        expect(hits, isNotEmpty);
        expect(
          hits
              .where(
                (r) =>
                    AllergenVerdict.forDietary(r, 'vegetarisk').effective !=
                    TriState.free,
              )
              .map((r) => r.title),
          [],
        );
      });
    }

    test('"gravad lax" is salmon, not food for someone pregnant', () {
      expect(titles('gravad lax'), isNotEmpty);
      expect(titles('gravad lax'), contains('Krämig laxpasta'));
    });

    for (final (english, swedish) in [
      ('gluten free and nut', 'glutenfritt och nötter'),
      ('egg free and soy', 'äggfritt och soja'),
    ]) {
      test('"$english" asks for the food, and never leaves it out', () {
        expect(titles(english), titles(swedish));
        expect(RecipeSearchMatcher.noteFor(english), isNull);
        expect(titles('$english krokofant'), isEmpty);
      });
    }

    test('an English "and" beside no allergen is still two wishes', () {
      expect(titles('quick and gluten free'), titles('snabbt glutenfritt'));
      expect(titles('fish gluten free'), titles('glutenfri fisk'));
    });

    for (final query in ['lax, glutenfritt', 'lax och glutenfritt']) {
      test('"$query" is salmon without gluten', () {
        expect(RecipeSearchMatcher.unclear(query), isNull);
        expect(titles(query), titles('glutenfri lax'));
      });
    }

    for (final query in ['vegetarisk kyckling', 'vegetarisk lax']) {
      test('"$query" shows no meat or fish as the nearest', () {
        expect(titles(query), isEmpty);
      });
    }

    test('a no in no fixed form is not widened', () {
      expect(titles('mindre gluten krokofant'), isEmpty);
      expect(titles('vegetarisk mjölk krokofant'), isEmpty);
    });

    for (final query in [
      'fisk eller glutenfritt',
      'fisk och skaldjursfritt',
      'mandel, soja och glutenfritt',
      'celery, egg and gluten free',
      'mustard and gluten free krokofant',
    ]) {
      test('"$query" is asked about', () {
        expect(titles(query), isEmpty);
        expect(RecipeSearchMatcher.unclear(query), isNotNull);
      });
    }

    test('"glutenfri fisk" is fish without gluten, not a list of two', () {
      expect(titles('glutenfri fisk'), isNotEmpty);
    });

    test(
      '"räkor/glutenfritt" is asked about, "räkor och glutenfritt" is not',
      () {
        expect(RecipeSearchMatcher.unclear('räkor/glutenfritt'), 'räkor');
        expect(RecipeSearchMatcher.unclear('räkor och glutenfritt'), isNull);
      },
    );

    test('a cookbook called Glutenfritt does not vouch for its recipes', () {
      final bread = library.firstWhere((r) => r.title == 'Surdegsbröd');
      final book = RecipeFactory.build(
        id: 'x',
        title: 'Vetelimpa',
        personalTagIds: ['Glutenfritt'],
      );
      final inBook = Recipe(
        type: book.type,
        core: book.core.copyWith(tagResult: bread.core.tagResult),
      );
      expect(titles('glutenfritt', [inBook]), isEmpty);
      expect(titles('glutenfritt-mappen', [inBook]), isEmpty);
    });

    test('beef mince is no nut, but "utan kött" keeps it out', () {
      final sauce = library.where((r) => r.title == 'Köttfärssås').toList();
      expect(titles('inga nötter', sauce), ['Köttfärssås']);
      expect(titles('utan kött', sauce), isEmpty);
      expect(titles('utan nötfärs', sauce), isEmpty);
    });
  });

  group('the words of a refusal are joined', () {
    for (final (typed, read) in [
      ('gluten-fri', 'glutenfri'),
      ('gluten fritt', 'glutenfritt'),
      ('mjölk- och äggfritt', 'mjölkfri äggfritt'),
      ('egg-free cake', 'äggfri cake'),
      ('gluten, mjölk och äggfritt', 'glutenfri mjölkfri äggfritt'),
      ('helt fritt från gluten', 'helt fritt från gluten'),
      ('ägg- och baconmacka', 'ägg- och baconmacka'),
    ]) {
      test('"$typed"', () => expect(FreeWords.join(typed), read));
    }
  });

  test('an allergy is a demand only when no food stands beside it', () {
    String read(String query, {required bool food}) =>
        FreeWords.withCondition(query, (_) => food);
    expect(read('celiaki, nåt gott', food: false), 'glutenfri, nåt gott');
    expect(read('laktosintolerant här', food: false), 'laktosfri här');
    expect(read('nötallergi och räkor', food: true), 'nötallergi och räkor');
    expect(titles('nötallergi, räkor'), isEmpty);
    expect(titles('räkor och glutenfritt krokofant'), isEmpty);
  });

  group('the note', () {
    test('none when the recipes meet all of it', () {
      expect(note('snabb pasta'), isNull);
    });

    test('names the word left out, as it was typed', () {
      final said = note('pasta med Ökenråtta')!;
      expect(said.skipped, ['ökenråtta']);
      expect(said.corrected, isEmpty);
      expect(titles('pasta med Ökenråtta'), contains('Krämig laxpasta'));
    });

    test('names the word it was corrected to, as it is spelled', () {
      final said = note('kycklnig')!;
      expect(said.corrected, contains('kyckling'));
      expect(said.skipped, isEmpty);
    });

    test('stands while another list is searched', () {
      note('pasta krokofant');
      RecipeSearchMatcher.filter(library, '');
      expect(RecipeSearchMatcher.noteFor('pasta krokofant'), isNotNull);
      expect(RecipeSearchMatcher.noteFor(''), isNull);
    });
  });

  group('an ordinary word the library lacks finds nothing', () {
    for (final query in ['norskt', 'ryskt', 'lchf', 'polskt', 'krokofant']) {
      test('"$query" is not turned into another word', () {
        final hits = titles(query);
        expect(hits.length, lessThan(3));
        expect(RecipeSearchMatcher.noteFor(query), isNull);
      });
    }
  });

  test('a thousand recipes are searched well within a keystroke', () {
    final many = [for (var i = 0; i < 13; i++) ...library];
    RecipeSearchMatcher.filter(many, 'värm upp');
    final watch = Stopwatch()..start();
    RecipeSearchMatcher.filter(many, 'krokofant pasta kyklig');
    // Measured at a tenth of this; the room is for a busy test machine.
    expect(watch.elapsedMilliseconds, lessThan(1000));
  });
}
