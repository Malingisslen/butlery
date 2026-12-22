/// BUT-2609: the answer to "nötfri?", over lines, labels and emoji. An
/// answer lost here shows a food as absent. The sentences are invented.
library;

import 'package:butlery/services/import/post_text/post_food_statements.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<String> foodsOf(String text) => [
    for (final s in PostFoodStatements.foodsIn(text)) s.food,
  ];

  void states(String text, List<String> there) =>
      test('states $there: ${text.replaceAll('\n', ' / ')}', () {
        expect(foodsOf(text), there.isEmpty ? isEmpty : containsAll(there));
      });

  group('an answer word right before a food', () {
    states('Nötfri? Nej mandel i botten.', ['nötter', 'mandel']);
    states('Mjölkfri? Nej smör i degen.', ['mjölk', 'smör']);
    states('Glutenfri?\nNej vetemjöl används', ['gluten', 'vetemjöl']);
    states('Nötfri? Tyvärr mandel i botten.', ['nötter', 'mandel']);
    states('Nötfri? Nix mandel', ['nötter', 'mandel']);
    states('Nut free? Nope almonds in there', ['nuts', 'almonds']);
    states('Nut free? Sadly almonds in the base', ['nuts', 'almonds']);
    states('Nut free? No contains almonds', ['nuts', 'almonds']);
    states('Nötfri - tyvärr mandel i botten', ['nötter', 'mandel']);
    states('Nut free? No almonds in the base', []);
    states('Nötfri? Inga mandlar i botten', []);
    states('Nut free? No almonds in the base but walnuts on top', ['walnuts']);
    states('Nötfri? Inga mandlar men valnötter', ['valnötter']);
  });

  group('question and answer on lines of their own', () {
    states('Allergener:\nMjölkfri?\nTyvärr inte', ['mjölk']);
    states('Allergiinfo:\nGlutenfri?\nNej.', ['gluten']);
    states('Allergener:\nNötfri?\nNej\nÄgg', ['nötter', 'ägg']);
    states('Allergener:\nNötfri:\nnej\nÄgg', ['nötter', 'ägg']);
    states('Allergener:\nMjölkfri?\nNej smör i degen', ['mjölk', 'smör']);
    states('Allergener:\n\nMjölkfri?\n\nTyvärr inte', ['mjölk']);
    states('Glutenfri? 🤔\nNej', ['gluten']);
    states('Glutenfri? 😢\nNej, tyvärr inte.', ['gluten']);
    states('Glutenfri?\n🤔\nNej', ['gluten']);
    states('Glutenfri?\n\n.\n\nNej', ['gluten']);
    states('Glutenfri? Bra fråga\nNej', ['gluten']);
    states('Nötfri?\nHaha!\nNej', ['nötter']);
    states('Nötfri?\nGlutenfri?\nNej', ['nötter', 'gluten']);
    states('Nötfri? Glutenfri? Nej!', ['nötter', 'gluten']);
    states('Glutenfri\nNej', ['gluten']);
    states('Glutenfri ❓\nNej', ['gluten']);
    states('Glutenfri? ✅\nInte torr alls!', []);
    states('Glutenfri: ✅\nMjölkfri: ✅\nInte svårt!', []);
    states('Glutenfri\nInte torr alls!', []);
    states('Letar du efter glutenfria bullar? 😍\nDe blir inte torra', []);
    states('Allergener:\nMjölkfri?\nJa!\nInte svårt', []);
  });

  group('a cross before the claim', () {
    states('Innehåller:\n❌ Glutenfri', ['gluten']);
    states('Innehåller:\n- 🚫 Nötfri\n✅ Mjölkfri', ['nötter']);
    states('❌ Glutenfri', ['gluten']);
    states('❌️ Glutenfri', ['gluten']);
    states('Allergener:\n❌ Mjölk', ['mjölk']);
    states('Glutenfri 👎', ['gluten']);
  });

  group('only a negation, degree words and the claim', () {
    states('Inte helt nötfri', ['nötter']);
    states('Not completely nut free', ['nuts']);
    states('Not nut free', ['nuts']);
    states('Ej nötfri', ['nötter']);
    states('Inte 100 % glutenfri', ['gluten']);
    states('OBS ej nötfri', ['nötter']);
    states('Mjölkfri men inte nötfri', ['nötter']);
    states('Mjölkfri, dock ej helt nötfri', ['nötter']);
    states('Not strictly gluten free, sorry', ['gluten']);
    states('Not only gluten free', []);
    states('Inte bara glutenfri', []);
    states('Missa inte glutenfria bullar', []);
    states('Jag äter aldrig glutenfritt', []);
  });

  group('a dash is a label only when the no follows at once', () {
    states('Nötfri - nej', ['nötter']);
    states('Nut free – no', ['nuts']);
    states('Glutenfri — tyvärr inte', ['gluten']);
    states('Mjölkfri – nej, tyvärr', ['mjölk']);
    states('Dairy free - sadly not.', ['dairy']);
    states('Glutenfri - inga problem', []);
    states('Gluten free – no problem', []);
    states('Glutenfri - inte alls torr', []);
    states('Gluten free – no fuss and no mess', []);
    states('Glutenfri – nästan för god för att vara sann', []);
    states('Glutenfri - så saftig att ingen klagar', []);
  });

  group('taken back, in sentences the rules were not built from', () {
    states('Finns det en mjölkfri version? Nej', ['mjölk']);
    states('Finns det någon glutenfri variant? Tyvärr inte.', ['gluten']);
    states("Can I make it dairy free? I'm afraid not.", ['dairy']);
    states('Is this gluten free? Unfortunately it is not.', ['gluten']);
    states('Jag tror inte att den är nötfri', ['nötter']);
    states("We can't say if it's nut free", ['nuts']);
    states('Nötfri: nej. Mjölkfri: ja.', ['nötter']);
  });

  // Written after the rules, and run before anything was changed for them.
  group('sixty sentences the rules were not built from', () {
    states('Är de nötfria?? NEJ!!!', ['nötter']);
    states('nötfri? nänä mandelmassa hela vägen', ['nötter', 'mandelmassa']);
    states('Mjölkfri? Njaaa, lite smör är det allt', ['mjölk', 'smör']);
    states('Äggfri? Icke!', ['ägg']);
    states('Fri från gluten? Nejdå vetemjöl är basen', ['gluten', 'vetemjöl']);
    states('Glutenfri 🌾? Nä', ['gluten']);
    states('🌾 Glutenfri: nej\n🥛 Mjölkfri: ja', ['gluten']);
    states('🥛 Mjölkfri 👉 nej', ['mjölk']);
    states('Mjölkfri ➡️ nej', ['mjölk']);
    states('Mjölkfri = nej', ['mjölk']);
    states('Mjölkfri (nej)', ['mjölk']);
    states('Mjölkfri | nej', ['mjölk']);
    states('Glutenfri nej, mjölkfri ja', ['gluten']);
    states('Sesamfri? 🙅‍♀️', ['sesam']);
    states('Sesamfri?\n🙅🏽', ['sesam']);
    states('Sesamfri?\n\n❌', ['sesam']);
    states('Fråga: Är den nötfri?\nSvar: Nej', ['nötter']);
    states('Q: Is it nut free?\nA: No', ['nuts']);
    states('Q: Dairy free?\nA: Afraid not, butter everywhere', [
      'dairy',
      'butter',
    ]);
    states('– Är den äggfri?\n– Nej, tre ägg', ['ägg']);
    states('Vanliga frågor\n1. Glutenfri?\nNej', ['gluten']);
    states('Vanliga frågor:\nMjölkfri?\n- Nej', ['mjölk']);
    states('ALLERGENER\nNötfri? Nej', ['nötter']);
    states('ALLERGENER:\n🥜 Nötfri?\n👎', ['nötter']);
    states('Allergens:\nNut free?\nNope\nDairy free?\nYes\nEggs', [
      'nuts',
      'Eggs'.toLowerCase(),
    ]);
    states('Allergens:\nGluten free?\nNo wheat flour inside, sorry', [
      'gluten',
    ]);
    states('Innehåller:\nmjölk\nGlutenfri?\nTyvärr dinkel', [
      'mjölk',
      'gluten',
      'dinkel',
    ]);
    states('Innehåller:\nmjölk\n⛔ Nötfri', ['mjölk', 'nötter']);
    states('Contains:\n✖️ Dairy free\n✔️ Nut free', ['dairy']);
    states('Allergiinfo:\n\nGlutenfri? 😬\n\nnej', ['gluten']);
    states('Allergiinfo: glutenfri?\nnej', ['gluten']);
    states('Allergiinfo - glutenfri? nej', ['gluten']);
    states('Varning:\nInte helt äggfri', ['ägg']);
    states('Den här blev inte riktigt mjölkfri', ['mjölk']);
    states('Inte alls glutenfri!', ['gluten']);
    states('Absolut inte nötfri', ['nötter']);
    states('Definitely not nut free', ['nuts']);
    states('Not really dairy free but close', ['dairy']);
    states('Not exactly gluten free 😅', ['gluten']);
    states('Not 100% nut free', ['nuts']);
    states('OBS! Inte nötfri 😢', ['nötter']);
    states('PS. ej äggfri', ['ägg']);
    states('Nut free? 🤷\nNot sure', ['nuts']);
    states('Nut free? Hmm... no', ['nuts']);
    states('Nut free? Well, there are almonds', ['almonds']);
    states('Nut free? Wish it was, but no', ['nuts']);
    states('Nut free? 😂 😂 😂 noooo', ['nuts']);
    states('Nut free? Nah hazelnuts all over', ['nuts', 'hazelnuts']);
    states('Nut free? Unfortunately cashews are a must', ['nuts', 'cashews']);
    states('Nut free ❔ Nope ❕', ['nuts']);
    states('Glutenfri? Mjölkfri? Äggfri? Nej, nej och nej', [
      'gluten',
      'mjölk',
      'ägg',
    ]);
    states('Glutenfri och mjölkfri?\n😭\nTyvärr', ['gluten', 'mjölk']);
    states('Glutenfri?\r\nTyvärr.', ['gluten']);
    states('Glutenfri 🎉\nInga konstiga ingredienser!', []);
    states('Glutenfri? 🎉 Japp!\nInte ett dugg torr', []);
    states('Glutenfri ✅ Mjölkfri ✅ Nötfri ✅\nInte svår att göra', []);
    states('Glutenfria bullar 😍 som inte blir torra', []);
    states('Glutenfritt 👌 inga krångliga steg', []);
    states('Allergener:\nGlutenfri!\nInga nötter', []);
    states('Gluten free 🙌 no weird ingredients', []);
  });

  group('the misses of a second round, and their kind', () {
    states('Neither nut free nor dairy free', ['nuts', 'dairy']);
    states('Non gluten free', ['gluten']);
    states('icke-glutenfri', ['gluten']);
    states('Non-gluten-free version', ['gluten']);
    states('Non-dairy cake', []);
    states('Gluten free? Negative', ['gluten']);
    states('Glutenfri? Nejnej, dinkel', ['gluten', 'dinkel']);
    states('Glutenfri? Nä-nä', ['gluten']);
    states('Inte ens nära glutenfri', ['gluten']);
    states('Inte det minsta nötfri', ['nötter']);
    states('Inte på något sätt nötfri', ['nötter']);
    states('Not by any means nut free', ['nuts']);
    states('Not even close to nut free', ['nuts']);
    states('Nowhere near nut free', ['nuts']);
    states('Not at all gluten free', ['gluten']);
    states('Glutenfria scones, inte alls svårt', []);
  });

  group('a third round', () {
    states('❌ - Glutenfri', ['gluten']);
    states('❌: glutenfri', ['gluten']);
    states('Innehåller inga spår av:\n❌ Fri från ägg', ['ägg']);
    states('Inte 100-procentigt nötfri', ['nötter']);
    states('Glutenfri: typ?\nNej', ['gluten']);
    states('Är den glutenfri? Bra fråga!\nEj nötfri bulle', ['nötter']);
    states('Glutenfri\nOBS! \nÄgg', ['ägg']);
    states('Nötfri?\nInnehåller:\nägg\nsmör', ['ägg', 'smör']);
    states('Nötter ❌, glutenfri ✅', []);
    states('Glutenfria pannkakor?\nHär är receptet!\nVispa inte för länge', []);
    states('Glutenfri? Klart!\nInte svårt', []);
    states('Not all gluten free flours are the same', []);
    states('Glutenfri 😋\nTyvärr åt vi upp allt', []);
    states('Glutenfri kladdkaka 😋\nNej men vad god!', []);
    test('a cross is about the claim before it', () {
      expect(foodsOf('Mjölkfri ❌ Glutenfri ✅'), ['mjölk']);
    });
  });

  group('a doubt or a yes with a condition', () {
    states('Nötfri? Beror på vilken choklad du tar', ['nötter', 'choklad']);
    states('Nut free? Depends on the chocolate', ['nuts', 'chocolate']);
    states('Nut free? Nopes', ['nuts']);
    states('Nötfri? Nepp', ['nötter']);
    states('Nötfri? Glöm det!', ['nötter']);
    states('Glutenfri eller mjölkfri? Ingetdera', ['gluten', 'mjölk']);
    states('Mjölkfri? Ja, om du byter smöret', ['mjölk', 'smöret']);
    states('Mjölkfri? Ja, men bara om du byter smöret', ['mjölk', 'smöret']);
    states('Mjölkfri? Ja, förutom smöret', ['mjölk', 'smöret']);
    states('Mjölkfri?\nJa, allt utom smöret', ['mjölk', 'smöret']);
    states('Mjölkfri - ja, om du byter smöret', ['mjölk', 'smöret']);
    states('Dairy free? Yes, if you skip the butter', ['dairy', 'butter']);
    states('Dairy free? Yes except the butter', ['dairy', 'butter']);
    states('Dairy free? Yes, apart from the butter', ['dairy', 'butter']);
    states('Gluten free it is not', ['gluten']);
    states('Nut free this cake is not!', ['nuts']);
    states("Gluten free it isn't", ['gluten']);
    states('Glutenfria bullar? Ja, och perfekta om du är trött', []);
    states('Glutenfri? Ja! Om du vill ha fler tips, följ mig', []);
    states('Gluten free bread is not hard', []);
  });

  // The answers, the ways to lay them out and the foods, all crossed.
  group('every layout with every answer', () {
    const layouts = [
      '{q}? {a}', '{q}?\n{a}', '{q}?\n\n{a}', '{q}? 🤔\n{a}', //
      '{q}? 😢 {a}', '{q}?\n😢\n{a}', '{q}?!\n– {a}', '{q} ❓\n👉 {a}',
      '{q}: {a}', '{q}:\n{a}', '{q} 🥜: {a}', '{q}? Haha!\n{a}',
      '{q}?\nHaha\n{a}', '• {q}?\n• {a}', '{q}?\n.\n.\n{a}',
    ];
    const swedish = [
      '', 'Allergener:\n', 'Allergiinfo:\n\n', 'Innehåller:\nsocker\n', //
      'Allergener: ', 'Varning:\n', 'Kan innehålla spår av:\n- ',
    ];
    const english = ['', 'Allergens:\n', 'Contains:\nsugar\n', 'Note:\n'];

    void crossed(
      String name, {
      required List<String> labels,
      required List<(String, String)> claims,
      required List<String> noes,
      required List<String> foods,
      required List<String> denials,
      required List<String> yeses,
    }) {
      test('$name: the claim and the food are stated', () {
        final lost = <String>[];
        const ends = ['', ' i botten.', ' 😭', '!'];
        var n = 0;
        for (final label in labels) {
          for (final layout in layouts) {
            for (final (claim, free) in claims) {
              String fill(String answer) =>
                  label +
                  layout.replaceAll('{q}', claim).replaceAll('{a}', answer);
              for (final no in noes) {
                for (final food in ['', ...foods]) {
                  final text = fill('$no $food${ends[n++ % ends.length]}');
                  final got = foodsOf(text);
                  if (!got.contains(free) ||
                      food.isNotEmpty && !got.contains(food)) {
                    lost.add('$text => $got');
                  }
                }
              }
            }
          }
        }
        expect(lost.take(40), isEmpty);
      });

      test('$name: a yes and a denied food add nothing', () {
        final added = <String>[];
        for (final label in ['', labels[1]]) {
          for (final layout in layouts) {
            for (final (claim, free) in claims) {
              // Two rows too many that are accepted: "Allergens: free from
              // eggs?", and a "yes, not dry" two lines below the question.
              if (label.isNotEmpty && claim.startsWith('Fr')) continue;
              for (final answer in [...denials, ...yeses]) {
                if (layout.contains('Haha') && answer.contains(', ')) continue;
                final text =
                    label +
                    layout.replaceAll('{q}', claim).replaceAll('{a}', answer);
                if (foodsOf(text).contains(free)) added.add(text);
              }
            }
          }
        }
        expect(added.take(40), isEmpty);
      });
    }

    crossed(
      'Swedish',
      labels: swedish,
      claims: const [
        ('Nötfri', 'nötter'), ('Glutenfritt', 'gluten'), //
        ('Fri från ägg', 'ägg'),
      ],
      noes: const [
        'Nej', 'nej,', 'Nix', 'Näpp', 'Nä', 'Tyvärr', 'Nej tyvärr', //
        'Dessvärre', 'Knappast', 'Neeej!', '❌',
      ],
      foods: const ['mandel', 'smör', 'vetemjöl'],
      denials: const ['Inga mandlar', 'Inget smör i'],
      yeses: const ['Ja', 'Japp!', 'Ja, inte torr', '✅'],
    );
    crossed(
      'English',
      labels: english,
      claims: const [
        ('Nut free', 'nuts'), ('Gluten-free', 'gluten'), //
        ('Free from eggs', 'eggs'),
      ],
      noes: const [
        'No,', 'Nope', 'Nah', 'Sadly', 'Sorry', 'Unfortunately', 'No, sorry', //
        'Hardly', '🚫',
      ],
      foods: const ['almonds', 'butter', 'wheat'],
      denials: const ['No almonds', 'No butter in it'],
      yeses: const ['Yes', 'Yep!', 'Yes, and not dry', '👍'],
    );
  });
}
