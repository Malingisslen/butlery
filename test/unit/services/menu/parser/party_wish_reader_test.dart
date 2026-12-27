import 'dart:convert';
import 'dart:io';

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Lexicon lexicon;

  setUpAll(() async => lexicon = await const CodeLexiconProvider().load());

  ParsedMenuRequest read(String wish, {bool readsParties = true}) =>
      MenuConstraintParser.parse(wish, lexicon, readsParties: readsParties);

  String pinsOf(ParsedMenuRequest wish) => wish.eaterCounts
      .map((p) {
        final party = p.isParty ? ' party' : '';
        final beside = p.besideHousehold ? ' beside' : '';
        return '${p.weekdayIndex} ${p.mealType} ${p.count}$party$beside';
      })
      .join(', ');

  group('a party is read however it is said', () {
    const said = {
      'bjudning på lördag för 10': '6 middag 10 party',
      'på lördag har vi en stor bjudning för tio personer': '6 middag 10 party',
      'kalas på fredag, vi blir 12': '5 middag 12 party',
      'fredagsbjudning för elva': '5 middag 11 party',
      'bjudning på lördag': '6 middag null party',
      'bjudning på lördag, 8 gäster': '6 middag 8 party beside',
      'vi får gäster på fredag, 3 st': '5 middag 3 party beside',
      'vi får gäster på fredag, vi blir 5': '5 middag 5 party',
      'kalas på lördag, 3 vuxna och 2 barn': '6 middag 5 party',
      'vi har folk över på lördag, 5 gäster': '6 middag 5 party beside',
    };
    said.forEach((wish, pins) {
      test(wish, () => expect(pinsOf(read(wish)), pins));
    });
  });

  group('no party is read from', () {
    for (final wish in [
      'ingen bjudning på lördag',
      'vi hade bjudning i lördags',
      'vi är bortbjudna på kalas på lördag',
      'sonen är på kalas på lördag, 3 middagar till oss',
      'grannen har fest på fredag så vi vill bara ha tacos',
      'vi skulle haft bjudning på fredag men den är inställd',
      'kollegan har fest på torsdag och jag ska dit',
      'fest i magen! tacos på fredag',
      'inbjudning till bröllop på lördag',
      'bjudning någon gång i veckan',
      'fisk på fredag och en bjudning',
    ]) {
      test(wish, () => expect(pinsOf(read(wish)), isEmpty));
    }
  });

  test('a lunch is never read as an evening party', () {
    for (final wish in [
      'bjudning på söndag till lunch',
      'dotterns kalas är på söndag, lunch för 14',
      'lunchbjudning på söndag',
    ]) {
      expect(read(wish).eaterCounts.where((p) => p.isParty), isEmpty);
    }
    expect(pinsOf(read('vi är tio på lördag lunch')), '6 lunch 10');
    expect(pinsOf(read('på söndag är vi 8 till lunch')), '7 lunch 8');
  });

  test('a number of something else is not the guests', () {
    expect(
      pinsOf(read('vi är fyra, bjudning på lördag')),
      '6 middag null party',
    );
    expect(
      pinsOf(read('kalas på fredag för 8 och bjudning på lördag')),
      '5 middag 8 party, 6 middag null party',
    );
    expect(pinsOf(read('middag för 4, fisk på fredag')), isEmpty);
  });

  test('more guests than the app counts is a party without a number, and the '
      'number is said to be not understood', () {
    final wish = read('kalas på fredag för 25 personer');
    expect(pinsOf(wish), '5 middag null party');
    expect(wish.trace.notUnderstood.join(' '), contains('25'));
  });

  test('what else is said of the week stays', () {
    final wish = read('5 middagar utan nötter, bjudning på lördag för 10');
    expect(pinsOf(wish), '6 middag 10 party');
    expect(wish.globalAllergenAvoid, contains('nötter'));
    expect(wish.slotRequests.single.totalCount, 5);

    final same = read('bjudning på lördag för 10 utan nötter');
    expect(same.globalAllergenAvoid, contains('nötter'));
  });

  group('the guests are read when more follows the sentence (BUT-2767)', () {
    for (final end in ['. ', '! ', '? ', '... ', '\n', '.\n', ', ', '.']) {
      final shown = end.replaceAll('\n', r'\n');
      for (final next in ['soy free', 'tacos', 'Vi är fyra']) {
        test('bjudning på lördag för 8$shown$next', () {
          final wish = 'bjudning på lördag för 8$end$next';
          expect(pinsOf(read(wish)), '6 middag 8 party');
          // With a comma the two numbers were never told apart.
          if (end == ', ' && next == 'Vi är fyra') return;
          expect(pinsOf(read(wish, readsParties: false)), '6 middag 8');
        });
      }
      test('kalas på fredag, vi blir 12${shown}fisk på söndag', () {
        final wish = 'kalas på fredag, vi blir 12${end}fisk på söndag';
        expect(pinsOf(read(wish)), '5 middag 12 party');
      });
    }

    const said = {
      'bjudning på lördag för 8. fisk på fredag': '6 middag 8 party',
      'bjudning på lördag för 8 pers. tacos': '6 middag 8 party',
      'bjudning på lördag för ca. 8 personer. tacos': '6 middag 8 party',
      'bjudning på lördag. vi blir 8. tacos': '6 middag 8 party',
      'bjudning på lördag.\n8 personer\ntacos': '6 middag 8 party',
      'bjudning på\nlördag för\n8 personer': '6 middag 8 party',
      'två veckor\nbjudning på lördag för 8\ntacos': '6 middag 8 party',
      'vi är fyra. bjudning på lördag för 8': '6 middag 8 party',
      'vi är 4 personer. lördag är vi 10': '6 middag 10',
      'lördag. vi är 10. tacos': '6 middag 10',
      'lör. 8 pers. tacos': '6 middag 8',
      'vi blir 8. på lördag': '6 middag 8',
    };
    said.forEach((wish, pins) {
      test(wish.replaceAll('\n', r'\n'), () {
        final read = MenuConstraintParser.parse(
          wish,
          lexicon,
          readsParties: true,
          readsWeeks: true,
        );
        expect(pinsOf(read), pins);
      });
    });

    test('a no still holds over the full stop', () {
      for (final wish in [
        'vi skulle haft bjudning på lördag för 8. den är inställd',
        'ingen bjudning på lördag. tacos',
      ]) {
        expect(read(wish).eaterCounts.where((p) => p.isParty), isEmpty);
      }
    });
  });

  group('a number of something else is no guests', () {
    for (final wish in [
      'bjudning på lördag. 20 min. tacos',
      'bjudning på lördag. max 20 min. tacos',
      'bjudning på lördag vecka 8. tacos',
      'bjudning på lördag. vecka 8. tacos',
      'bjudning på lördag kl. 18. tacos',
      'bjudning på lördag för 200 kr. tacos',
      'bjudning på lördag för 3.5 personer',
      'bjudning på lördag för 3,5 personer',
      'bjudning på lördag för 8.5 timmar',
      'bjudning på lördag för 8,5 timmar',
    ]) {
      test(wish, () {
        expect(pinsOf(read(wish)), '6 middag null party');
        expect(pinsOf(read(wish, readsParties: false)), isEmpty);
      });
    }

    test('nor of dishes, when it is minutes', () {
      for (final wish in ['20 min', 'bjudning på lördag för 8. 20 min.']) {
        final asked = read(wish);
        expect(asked.slotRequests, isEmpty, reason: wish);
        expect(asked.weekMaxTimeMinutes, 20, reason: wish);
      }
    });
  });

  group('what follows the full stop is kept out or asked about', () {
    for (final parties in [true, false]) {
      for (final end in ['. ', '! ', '\n']) {
        String after(String said) => 'bjudning på lördag för 8$end$said';
        ParsedMenuRequest wish(String said) =>
            read(after(said), readsParties: parties);
        final name = '${end.replaceAll('\n', r'\n')}parties: $parties';

        test('allergies, $name', () {
          expect(wish('utan nötter').globalAllergenAvoid, {'nötter'});
          expect(wish('Glutenfritt').globalAllergenAvoid, {'gluten'});
          expect(wish('Tål inte ägg').globalAllergenAvoid, {'ägg'});
          expect(wish('Nötallergi').globalAllergenAvoid, {'nötter'});
        });

        test('a doubt is still asked, $name', () {
          final doubt = wish('soy free').trace.allergyDoubts.single;
          expect(doubt.suggestedAllergen, 'soja');
          expect(doubt.phrase, endsWith('soy free'));
        });

        test('a diet is of the whole week, not of that day, $name', () {
          expect(wish('Vegetariskt').globalDietaryRequire, {'vegetarisk'});
          expect(wish('Veganskt tack').globalDietaryRequire, {'vegansk'});
        });
      }
    }
  });

  group('a no broken off by a new line still keeps the food out, when the '
      'guests before it are read', () {
    const said = {
      'bjudning på lördag för 8 vi tål inte\nägg': 'ägg',
      'bjudning på lördag för 8 en är allergisk mot\nnötter': 'nötter',
      'bjudning på lördag för 8 undvik\njordnötter': 'jordnötter',
      'bjudning på lördag för 8 inga\nnötter': 'nötter',
    };
    said.forEach((wish, allergen) {
      test(wish.replaceAll('\n', r'\n'), () {
        expect(read(wish).globalAllergenAvoid, contains(allergen));
      });
    });
  });

  // What stands on either side of a break may be a no and its food, so every
  // place a sentence can end is tried.
  group('a sentence that ends anywhere takes no demand away', () {
    const guests = ['bjudning på lördag för 8', 'kalas på fredag, vi blir 12'];
    const demands = {
      'vi tål inte ägg': 'ägg',
      'en är allergisk mot nötter': 'nötter',
      'undvik jordnötter': 'jordnötter',
      'utan gluten och mjölk': 'mjölk',
      'allt ska vara glutenfritt': 'gluten',
      'bara vegetariskt': 'vegetarisk',
      'helt veganskt': 'vegansk',
    };
    demands.forEach((said, demand) {
      test(said, () {
        for (final guest in guests) {
          for (final wish in ['$guest $said', '$said. $guest']) {
            final words = wish.split(' ');
            for (var i = 1; i < words.length; i++) {
              for (final end in ['. ', '! ', '\n']) {
                final broken =
                    '${words.take(i).join(' ')}$end${words.skip(i).join(' ')}';
                for (final readsParties in [true, false]) {
                  final asked = read(broken, readsParties: readsParties);
                  expect(
                    {
                      ...asked.globalAllergenAvoid,
                      ...asked.globalDietaryRequire,
                      for (final slot in asked.slotRequests)
                        for (final dish in slot.subRequests) ...[
                          ...dish.allergenFree,
                          ...dish.dietaryFree,
                        ],
                    },
                    contains(demand),
                    reason: '$broken, parties: $readsParties',
                  );
                }
              }
            }
          }
        }
      });
    });

    test('an allergy question is still asked', () {
      final wish = read('allergisk mot\nbjudning på lördag för 8\nräkor');
      expect(
        wish.trace.allergyDoubts.map((d) => d.suggestedAllergen),
        contains('kräftdjur'),
      );
    });

    test('a food said no to is still left out', () {
      final wish = read('inga\nkalas på fredag, 3 vuxna och 2 barn\nbröd');
      expect(wish.globalExcludedTags, contains('bröd'));
    });

    test('and the guests are read beside a demand that was broken off', () {
      final wish = read(
        'vi tål inte.\nkalas på lördag, 3 vuxna och 2 barn.\nägg',
      );
      expect(wish.globalAllergenAvoid, {'ägg'});
      expect(pinsOf(wish), '6 middag 5 party');
    });
  });

  // Only who eats is read with the sentences apart. Everything else is what
  // the wish says when nobody broke it, wherever it was broken.
  group('a sentence end changes nothing but who eats', () {
    String allButEaters(ParsedMenuRequest wish) {
      String dish(RecipeConstraint c) => [
        c.count, c.dietaryFree, c.allergenFree, c.requiredTags, //
        c.excludedTags, c.requiredCuisines, c.maxTimeMinutes, c.isSoft,
        c.cheap,
        if (c.firm case final firm?) dish(firm),
      ].join(' ');
      return [
        for (final slot in wish.slotRequests)
          for (final sub in slot.subRequests) '${slot.mealType} ${dish(sub)}',
        for (final pin in wish.dayPins)
          '${pin.weekdayIndex} ${pin.mealType} ${dish(pin.constraint)}',
        wish.globalAllergenAvoid,
        wish.globalDietaryRequire,
        wish.globalExcludedTags,
        wish.dinnerDaysOff,
        wish.weekMaxTimeMinutes,
        wish.fillsWeek,
        wish.cheapWeek,
        wish.trace.notUnderstood,
        for (final d in wish.trace.allergyDoubts)
          '${d.phrase} ${d.suggestedAllergen} ${d.suggestedDiet}',
      ].join('\n');
    }

    const guests = [
      'bjudning på lördag för 8',
      'kalas på fredag, vi blir 12',
      'vi blir 8',
      'lördag är vi 10',
    ];
    const rest = [
      'kyckling 2 gånger',
      'tacos 2 ggr',
      '5 middagar och glutenfri middag på lördag',
      '3 italienska middagar, gärna billiga',
      'nötfri tårta på lördag',
      'utan gluten och mjölk',
      'vegetariskt',
      'soy free',
      'fisk på fredag',
    ];
    for (final said in rest) {
      test(said, () {
        for (final guest in guests) {
          for (final wish in ['$guest $said', '$said $guest']) {
            final words = wish.split(' ');
            for (var i = 1; i < words.length; i++) {
              for (final end in ['. ', '! ', '\n']) {
                final broken =
                    '${words.take(i).join(' ')}$end${words.skip(i).join(' ')}';
                for (final readsParties in [true, false]) {
                  expect(
                    allButEaters(read(broken, readsParties: readsParties)),
                    allButEaters(read(wish, readsParties: readsParties)),
                    reason: broken,
                  );
                }
              }
            }
          }
        }
      });
    }

    test('and the guests are read beside dishes that are counted', () {
      for (final (wish, count) in [
        ('bjudning på lördag för 8. kyckling 2 gånger', 8),
        ('bjudning på lördag för 8!\nkyckling 2 gånger', 8),
        ('bjudning på lördag, vi blir 12. tacos 2 ggr', 12),
      ]) {
        final asked = read(wish);
        final dishes = [
          for (final slot in asked.slotRequests) ...slot.subRequests,
        ];
        expect(dishes.single.count, 2, reason: wish);
        expect(dishes.single.requiredTags, isNotEmpty, reason: wish);
        expect(asked.eaterCounts.single.count, count, reason: wish);
      }
    });
  });

  // A demand of a dish needs a recipe known to be free. The week's own demand
  // lets one without tags through, so it does not make up for a lost one.
  group('as many dishes carry a demand as before the guests were read', () {
    int dishesFree(ParsedMenuRequest wish, String allergen) => [
      for (final slot in wish.slotRequests)
        for (final dish in slot.subRequests)
          if (dish.allergenFree.contains(allergen)) dish.count,
      for (final pin in wish.dayPins)
        if (pin.constraint.allergenFree.contains(allergen)) 1,
    ].fold(0, (a, b) => a + b);

    const said = {
      '5 middagar. Vi blir 8. glutenfri middag på lördag': ('gluten', 5),
      'Vi blir 8. 5 middagar. nötfri tårta på lördag': ('nötter', 5),
      '5 middagar.\nVi blir 8.\nglutenfri middag på lördag': ('gluten', 5),
      'Lördag är vi 10.2 glutenfria middagar': ('gluten', 2),
    };
    said.forEach((wish, demand) {
      final (allergen, dishes) = demand;
      test(wish.replaceAll('\n', r'\n'), () {
        for (final readsParties in [true, false]) {
          final asked = read(wish, readsParties: readsParties);
          expect(dishesFree(asked, allergen), greaterThanOrEqualTo(dishes));
          expect(asked.eaterCounts.single.count, wish.contains('8') ? 8 : 10);
        }
      });
    });
  });

  test('two numbers no sentence tells apart give no number', () {
    expect(pinsOf(read('på söndag, vi är 4, vi blir 12')), isEmpty);
    expect(
      pinsOf(read('kalas på fredag, vi är 4, vi blir 12')),
      '5 middag null party',
    );
  });

  test('a line broken inside the number changes nothing', () {
    expect(
      pinsOf(read('kalas på lördag, 3 vuxna\noch 2\nbarn')),
      '6 middag 5 party',
    );
    expect(pinsOf(read('bjudning på lördag för. 8')), '6 middag 8 party');
  });

  test('a broken line moves no lunch to the evening', () {
    expect(pinsOf(read('på söndag är vi 8\ntill lunch')), '7 lunch 8');
    expect(pinsOf(read('middag för 6\npå lördag')), '6 middag 6');
  });

  test('a number beside another day is not moved to that day', () {
    const wish = 'gäster på lördag, 4 st fisk på fredag';
    expect(pinsOf(read(wish, readsParties: false)), isEmpty);
    expect(
      pinsOf(read('gäster på lördag, 4 st. Fisk på fredag')),
      '6 middag 4 party beside',
    );
  });

  test('with parties switched off the words are read as before', () {
    final wish = read('bjudning på lördag för 10', readsParties: false);
    expect(wish.eaterCounts.where((p) => p.isParty), isEmpty);
  });

  // The rounds were written one after another without sight of the reader.
  // A miss is silent, and the count the user sees is the household's own.
  test('the answer key: at least 265 of 310 read, and nothing read as a party '
      'that is none', () {
    final key =
        jsonDecode(
              File(
                'test/fixtures/menu/party_wish_facit.json',
              ).readAsStringSync(),
            )
            as List<dynamic>;
    var right = 0;
    final wrong = <String>[];
    for (final row in key.cast<Map<String, dynamic>>()) {
      final text = row['text'] as String;
      final pins = read(text).eaterCounts;
      final day = row['day'] as int?;
      final count = row['count'] as int?;
      if (day == null) {
        pins.isEmpty ? right++ : wrong.add(text);
        continue;
      }
      final pin = pins.singleOrNull;
      final isRight =
          pin != null &&
          pin.weekdayIndex == day + 1 &&
          pin.mealType == row['meal'] &&
          pin.count == count &&
          pin.isParty == row['party'];
      if (isRight) right++;
      // A wrong day, meal or number is worse than none.
      if (pins.any(
        (p) =>
            p.weekdayIndex != day + 1 ||
            p.mealType != row['meal'] ||
            (p.count != count &&
                p.count != null &&
                !p.besideHousehold &&
                count != null &&
                count <= kMaxEaterCount) ||
            (p.isParty && row['party'] == false),
      )) {
        wrong.add(text);
      }
    }
    expect(wrong, isEmpty);
    // ignore: avoid_print
    print('Party answer key: $right of ${key.length}');
    expect(right, greaterThanOrEqualTo(265));
  });
}
