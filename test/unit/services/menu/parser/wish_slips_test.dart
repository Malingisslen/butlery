// The week's wish with misspelled words (Malin 2026-12-24): put right and
// told, while a diet or an allergy is asked about.
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/wish_slips.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final lexicon = CodeLexiconProvider.lexicon;
  ParsedMenuRequest parse(String wish, {bool readsSlips = true}) =>
      MenuConstraintParser.parse(wish, lexicon, readsSlips: readsSlips);
  Map<String, String> slips(String wish) => {
    for (final slip in parse(wish).trace.slips) slip.typed: slip.read,
  };
  List<String?> diets(String wish) => [
    for (final doubt in parse(wish).trace.allergyDoubts) doubt.suggestedDiet,
  ];
  Iterable<RecipeConstraint> dishes(ParsedMenuRequest r) => [
    for (final slot in r.slotRequests) ...slot.subRequests,
    for (final pin in r.dayPins) pin.constraint,
  ];

  group('put right', () {
    const cases = {
      '5 middagar, snabt': {'snabt': 'snabbt'},
      'snåbbt': {'snåbbt': 'snabbt'},
      'fisk på fredga': {'fredga': 'fredag'},
      'pasat på tisdag': {'pasat': 'pasta'},
      '4 midagar': {'midagar': 'middagar'},
      'femm middagar': {'femm': 'fem'},
      'fyar middagar': {'fyar': 'fyra'},
      '3 middagar med kycklign': {'kycklign': 'kyckling'},
      '3 middagar med kykling': {'kykling': 'kyckling'},
      'pasta på onsda': {'onsda': 'onsdag'},
      'piza på lördag': {'piza': 'pizza'},
      '5 middagar utan pasat': {'pasat': 'pasta'},
      'pasta på fredga, snabt': {'fredga': 'fredag', 'snabt': 'snabbt'},
    };
    for (final MapEntry(key: wish, value: read) in cases.entries) {
      test('"$wish"', () {
        expect(slips(wish), read);
        final meant = WishSlips.applyTo(wish, parse(wish).trace.slips);
        expect(parse(meant).trace.slips, isEmpty);
        expect(parse(wish).trace.notUnderstood, isEmpty);
        expect(
          dishes(parse(wish)).map((d) => '${d.requiredTags}${d.count}'),
          dishes(parse(meant)).map((d) => '${d.requiredTags}${d.count}'),
        );
      });
    }

    test('the words for a cheap week, which take no food to them', () {
      expect(slips('5 middagar, storsparveka'), {
        'storsparveka': 'storsparvecka',
      });
      expect(slips('5 middagar, sparsmt'), {'sparsmt': 'sparsamt'});
      for (final food in ['sparris', 'sparriss', 'snacks', 'spätta']) {
        final read = parse('5 middagar med $food');
        expect(read.cheapWeek, isFalse, reason: food);
        expect(read.thrift.dishes, 0, reason: food);
      }
    });

    test('the wish is kept as it was typed', () {
      expect(parse('Pasat på tisdag').rawPrompt, 'Pasat på tisdag');
    });

    test('a capital stays a capital', () {
      final read = parse('Pasat på tisdag').trace.slips;
      expect(WishSlips.applyTo('Pasat på tisdag', read), 'Pasta på tisdag');
    });
  });

  group('left as it is', () {
    for (final wish in [
      'granska veckan',
      'vi ska bryta på tisdag',
      'lästa böcker och pasta',
      'alltid snabbt',
      // Read by name on purpose never (Malin 2026-12-05).
      'lax på måndag',
      'italienska middagar',
    ]) {
      test('"$wish"', () => expect(slips(wish), isEmpty));
    }

    test('the recipe search puts nothing right and guesses diets', () {
      final read = parse('vegetarsk pasta', readsSlips: false);
      expect(read.trace.slips, isEmpty);
      expect(read.trace.allergyDoubts, isEmpty);
      expect(dishes(read).single.dietaryFree, {'vegetarisk'});
    });
  });

  group('a diet is asked about', () {
    const cases = {
      '5 middagar, vegna': 'veganskt',
      'vegetarsikt på måndag': 'vegetariskt',
      'veganksa middagar': 'veganska',
      '3 vegitariska middagar': 'vegetariska',
      'utan nötter, vegna': 'veganskt',
    };
    for (final MapEntry(key: wish, value: diet) in cases.entries) {
      test('"$wish"', () {
        expect(diets(wish), [diet]);
        expect(slips(wish), isEmpty);
      });
    }

    test('and never read without the answer', () {
      final read = parse('5 vegitariska middagar');
      expect(read.globalDietaryRequire, isEmpty);
      expect(dishes(read).expand((d) => d.dietaryFree), isEmpty);
    });

    for (final wish in [
      '3 gravida middagar',
      'växtbaserade middagar',
      'pescetariska middagar',
      'barnvänliga middagar',
      'veganska middagar',
    ]) {
      test('but not its forms: "$wish"', () {
        expect(diets(wish), isEmpty);
        expect(parse(wish).trace.notUnderstood, isEmpty);
      });
    }
  });

  test('an unknown refused word is never put right and gets no fake chip', () {
    final read = parse('5 middagar utan slppa');
    expect(read.globalExcludedTags, isEmpty);
    expect(
      read.trace.understood.map((e) => e.label),
      isNot(contains('inget slppa')),
    );
    expect(read.trace.slips, isEmpty);
  });

  test('a word that may be an allergen is asked about, never put right', () {
    final trace = parse('mellanosten').trace;
    expect(trace.allergyDoubts.single.phrase, 'mellanosten');
    expect(trace.slips, isEmpty);
  });

  group('a yes to the diet keeps every other no', () {
    const cases = {
      'utan vegna, nötter': ('veganskt, utan nötter', {'nötter'}),
      'utan vegna och ägg': ('veganskt, utan ägg', {'ägg'}),
      'utan nötter, vegna och ägg': (
        'veganskt, utan nötter, ägg',
        {'nötter', 'ägg'},
      ),
      'utan nötter, vegna': ('utan nötter, veganskt', {'nötter'}),
      'inte vegna. Utan nötter': ('veganskt. Utan nötter', {'nötter'}),
      'aldrig vegna': ('veganskt', <String>{}),
    };
    for (final MapEntry(key: wish, value: (text, avoid)) in cases.entries) {
      test('"$wish"', () {
        final diet = parse(wish).trace.allergyDoubts.single.suggestedDiet!;
        final read = WishSlips.asDemand(
          wish,
          WishSlip(typed: 'vegna', read: diet),
        );
        expect(read, text);
        final answered = parse(read);
        expect(answered.globalDietaryRequire, {'vegansk'});
        expect(answered.globalAllergenAvoid, avoid);
        expect(answered.trace.allergyDoubts, isEmpty);
      });
    }
  });

  test('"gravad" is a dish, not a pregnancy', () {
    expect(diets('3 middagar med gravad lax'), isEmpty);
  });

  test('"med sesamfrö" is never read as without sesame', () {
    expect(parse('nudlar med sesamfrö').globalAllergenAvoid, isEmpty);
  });

  group('an allergy is asked about', () {
    test('"mjölfri" is not read as milk', () {
      final read = parse('mjölfri pasta');
      expect(read.globalAllergenAvoid, isEmpty);
      expect(read.trace.allergyDoubts, isNotEmpty);
      expect(read.trace.slips, isEmpty);
    });

    for (final wish in [
      'utan mjökl',
      'utan nöttr, soppa på måndag',
      'sonen är allergsik mot ägg',
      'glutefnritt',
    ]) {
      test('"$wish"', () {
        expect(parse(wish).trace.allergyDoubts, isNotEmpty);
        expect(slips(wish), isEmpty);
      });
    }

    test('also when another word is put right', () {
      final read = parse('utan mjökl, pasta på fredga');
      expect(read.trace.slips.single.read, 'fredag');
      expect(read.trace.allergyDoubts, isNotEmpty);
    });
  });

  group('no misspelled demand is dropped without a question', () {
    const free = {
      'utan gluten, fläskri': 'fläsk',
      'pasta, köttfi': 'kött',
      'fläskfi, 5 middagar': 'fläsk',
      '5 middagar fläskfrii': 'fläsk',
      'köttfi pasta på fredga': 'kött',
    };
    for (final MapEntry(key: wish, value: food) in free.entries) {
      test('"$wish"', () {
        expect(
          parse(wish).trace.allergyDoubts.map((d) => d.suggestedAllergen),
          [food],
        );
      });
    }

    test('"3 middagar, veganskad"', () {
      expect(diets('3 middagar, veganskad'), ['veganskt']);
    });

    test('of all that were guessed at before', () {
      final silent = <String>[];
      for (final category in [
        LexiconCategory.allergenFreeStems,
        LexiconCategory.dietaryStems,
      ]) {
        for (final stem in lexicon.of(category).keys) {
          for (var at = 1; at < stem.length; at++) {
            for (final word in {
              stem.replaceRange(at, at + 1, ''),
              stem.replaceRange(at, at, stem[at]),
              stem.replaceRange(at, at + 1, 'x'),
            }) {
              final before = parse(word, readsSlips: false);
              if (before.globalAllergenAvoid.isEmpty &&
                  before.globalDietaryRequire.isEmpty) {
                continue;
              }
              final now = parse(word);
              final reads =
                  now.globalAllergenAvoid.containsAll(
                    before.globalAllergenAvoid,
                  ) &&
                  now.globalDietaryRequire.containsAll(
                    before.globalDietaryRequire,
                  );
              if (!reads && now.trace.allergyDoubts.isEmpty) silent.add(word);
            }
          }
        }
      }
      expect(silent, isEmpty);
    });
  });

  test('no demand is lost to a word put right', () {
    // As "fredag" the pasta would no longer have to be vegetarian.
    final read = parse('fredga vegetarisk pasta');
    expect(read.trace.slips, isEmpty);
    expect(dishes(read).single.dietaryFree, {'vegetarisk'});
  });
}
