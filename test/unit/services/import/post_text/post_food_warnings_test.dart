/// BUT-2609: allergy warnings, "not free" sentences and plain existence in a
/// post. A food stated in one of them and not found here is shown as absent
/// by the allergen check. The sentences are invented.
library;

import 'dart:math';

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

  group('the sentences of the review', () {
    states('Varning för dig med nötallergi!', ['nötter']);
    states('OBS! Ej för dig med jordnötsallergi.', ['jordnötter']);
    states('Inte lämplig för nötallergiker.', ['nötter']);
    states('Servera inte till någon med skaldjursallergi.', ['skaldjur']);
    states('Receptet kan inte garanteras nötfritt', ['nötter']);
    states('Receptet kan inte garanteras vara nötfritt', ['nötter']);
    states('Kan ej garanteras mjölkfri', ['mjölk']);
    states('Vi kan inte lova att den är nötfri', ['nötter']);
    states('Cannot be guaranteed nut free', ['nuts']);
    states('This is not guaranteed to be nut free', ['nuts']);
    states('Glutenfri? Tyvärr inte.', ['gluten']);
    states('Nötfri: tyvärr nej', ['nötter']);
    states('Nut free? Sadly not.', ['nuts']);
    states('Det finns cashewnötter i pestot.', ['cashewnötter']);
    states('Det finns sesam i oljan.', ['sesam']);
    states('There are peanuts in the sauce.', ['peanuts']);
    states('OBS! Nötter i degen.', ['nötter']);
    states('Passar dig med nötallergi', []);
    states('Safe for nut allergies', []);
  });

  // Written before the rules they test were built.
  group('thirty sentences the rules were not built from', () {
    states('Obs obs, maten är inget för den som har äggallergi', ['ägg']);
    states('Bjud aldrig en mjölkallergiker på den här!', ['mjölk']);
    states('Den som är allergisk mot selleri bör låta bli soppan', ['selleri']);
    states('Ät inte detta om du är glutenintolerant', ['gluten']);
    states('Akta dig om du har fisk- eller skaldjursallergi', [
      'fisk',
      'skaldjur',
    ]);
    states('Tyvärr vågar vi inte lova att kakorna är äggfria', ['ägg']);
    states('Är den mjölkfri? Nej, det är den inte.', ['mjölk']);
    states('Sojafri blir den aldrig', ['soja']);
    states('I botten finns det hackade hasselnötter', ['hasselnötter']);
    states('Varning! Sesam på toppen', ['sesam']);
    states('Keep this away from anyone with a sesame allergy', ['sesame']);
    states("If you're allergic to shellfish, skip this one", ['shellfish']);
    states('Do not serve to egg-allergic guests!', ['egg']);
    states('People with peanut allergies should stay away', ['peanut']);
    states("Sorry, this cake isn't egg free", ['egg']);
    states('We can never promise that it is completely dairy-free', ['dairy']);
    states('Dairy free? Nope, not this time', ['dairy']);
    states("There's mustard hidden in the dressing", ['mustard']);
    states('The glaze has soy in it', ['soy']);
    states('Heads up! Walnuts in the filling', ['walnuts']);
    states('Passar utmärkt för den med äggallergi', []);
    states('Det finns inga nötter i receptet', []);
    states('Funkar även för mjölkallergiker!', []);
    states('Hela receptet finns på bloggen', []);
    states('Kakan är både glutenfri och nötfri', []);
    states('Suitable for people with a peanut allergy', []);
    states('There are no eggs in this recipe', []);
    states('Completely nut free and dairy free!', []);
    states('There are more videos on my channel', []);
    states('Egg free? Yes!', []);
  });

  group('the same kinds in other words', () {
    states('Ej nöt-/mjölkallergiker', ['nötter', 'mjölk']);
    states('Ej mjölk- eller nötallergiker!', ['mjölk', 'nötter']);
    states('Inte, som många tror, lämplig för nötallergiker', ['nötter']);
    states('Passar inte dig med äggallergi', ['ägg']);
    states('Passar alla utan nötallergi', ['nötter']);
    states('Passar nötallergiker om du byter mandeln', ['nötter', 'mandeln']);
    states('Passar nötallergiker, men inte jordnötsallergiker', [
      'nötter',
      'jordnötter',
    ]);
    states('Passar nötallergiker, jordnötter ingår', ['jordnötter']);
    states('Är den säker för nötallergiker? Nej.', ['nötter']);
    states('Not safe for nut allergies', ['nuts']);
    states('Unsafe for people with nut allergies', ['nuts']);
    states('Safe for milk allergies, not for nut allergies', ['milk', 'nuts']);
    states('Contains peanuts, safe for milk allergies', ['peanuts']);
    states('Nötallergi? Undvik den här!', ['nötter']);
    states('Har du nötallergi? Då är det här inget för dig.', ['nötter']);
    states('Har du nötallergi? Använd inte det här receptet', ['nötter']);
    states('Har du nötallergi? Byt mandeln, annars är den inte säker', [
      'nötter',
    ]);
    states('Ej för dig som inte tål nötter', ['nötter']);
    states("If you can't tolerate eggs, skip it", ['eggs']);
    states('Not for coeliacs', ['gluten']);
    states('Ej för celiakiker', ['gluten']);
    states('Ej för laktosintoleranta', ['laktos']);
    states('Varning för nötter!', ['nötter']);
    states('Varning för dig som är allergisk mot:\n- nötter\n- ägg', [
      'nötter',
      'ägg',
    ]);
    states('OBS!\nNötter i degen', ['nötter', 'degen']);
    states('OBS: såsen har jordnötter', ['såsen', 'jordnötter']);
    states('⚠️ Nötter', ['nötter']);
    states('⚠️ Nuts and sesame', ['nuts', 'sesame']);
    states('Se upp för nötterna i botten', ['nötterna']);
    states('Beware of the peanuts', ['peanuts']);
    states('OBS! Inga nötter men massor av sesam', ['sesam']);
    states('This is not dairy or gluten free', ['dairy', 'gluten']);
    states('Not dairy, nut or gluten free', ['dairy', 'nut', 'gluten']);
    states('Inte nöt- eller mjölkfri', ['nötter', 'mjölk']);
    states('Kan inte, tyvärr, garanteras nötfri', ['nötter']);
    states('Ingen garanti för att den är nötfri', ['nötter']);
    states("No guarantee that it's nut free", ['nuts']);
    states('Nötfri är den tyvärr inte', ['nötter']);
    states('Nut free ❌', ['nuts']);
    states('Glutenfri?\nTyvärr inte.', ['gluten']);
    states('Glutenfri? Nja, inte helt', ['gluten']);
    states('Glutenfri? Absolut inte', ['gluten']);
    states('Nut free? Of course not!', ['nuts']);
    states('Nut-free: no', ['nuts']);
    states('Nötfri? Vet inte', ['nötter']);
    states('Kan ej garanteras fri från nötter', ['nötter']);
    states("We can't promise it's free from nuts", ['nuts']);
    states('Den har jordnötter i sig', ['jordnötter']);
    states('It has nuts in it', ['nuts']);
    states("It's got peanuts in it", ['peanuts']);
    states('Den har nötter i', ['nötter']);
    states('Cashewnötter finns i pestot', ['cashewnötter', 'pestot']);
    states('Det finns inga nötter i degen utan i toppingen', [
      'nötter',
      'degen',
    ]);
    states('There are no nuts in it, only on top', ['nuts']);
    states('Det finns, som vanligt, nötter i', ['nötter']);
    states('Det kan finnas nötter i chokladen', ['nötter', 'chokladen']);
    states("There isn't milk but there are eggs", ['eggs']);
    states('Det finns inte mjölk i men ägg', ['ägg']);
    states('Innehåller mjölkallergener', ['mjölk']);
    states('Trädnötsallergiker bör undvika', ['trädnötter']);
    states('Inte för dig med fisk-, skaldjurs- eller blötdjursallergi', [
      'fisk',
      'skaldjur',
      'blötdjur',
    ]);
    states('Contains crustaceans and molluscs', ['crustaceans', 'molluscs']);
    states('Nöt allergi? Undvik!', ['nötter']);
    states('Glutenfri? Nej men går att göra', ['gluten']);
    states('Inte nötallergivänlig', ['nötter']);
    states('Passar utmärkt för nötallergiker och glutenintoleranta', []);
    states('Safe for nut, egg and milk allergies!', []);
    states('Passar även dig som inte tål ägg', []);
    states('Perfekt för dig som är allergisk mot mjölk', []);
    states('Nut allergy friendly', []);
    states('Nötallergivänligt recept', []);
    states('Utan ägg så den är äggfri', []);
    states('Den har inga nötter i sig', []);
    states('It has no nuts in it', []);
    states("There's no dairy in this", []);
    states('Det finns inga nötter i den här rätten', []);
    states("There aren't any eggs in it", []);
    states('Det finns varken ägg eller mjölk i', []);
    states('Receptet på pasta finns på bloggen', []);
    states('OBS! Stek inte för länge', []);
    states('Note: preheat the oven', []);
    states('OBS! Nötfri', []);
    states('Contains no nuts, safe for nut allergies', []);
  });

  test('a food named only in open prose is not read (accepted deviation)', () {
    expect(
      PostFoodStatements.foodsIn('Jag har gömt jordnötter i såsen'),
      isEmpty,
    );
  });

  group('the sentences of the second review', () {
    states('Nötfri? Tyvärr, nej.', ['nötter']);
    states('Nut free? Sorry, no.', ['nuts']);
    states('Is it dairy free? Sadly, no.', ['dairy']);
    states('Nötfri? Tyvärr, den är inte det.', ['nötter']);
    states('Glutenfri är den verkligen inte', ['gluten']);
    states('Nötfri är kakan inte', ['nötter']);
    states('Mjölkfri version? Finns inte.', ['mjölk']);
    states('Nötfri version? Nej.', ['nötter']);
    states('Den är långt ifrån nötfri', ['nötter']);
    states('Nötfri? Nix.', ['nötter']);
    states('Warning! Chopped peanuts', ['peanuts']);
    states('Note: toasted sesame', ['sesame']);
    states('Varning! Starka nötter', ['nötter']);
    states('OBS! Gömda jordnötter', ['jordnötter']);
    states('Varning! Riven parmesan i', ['parmesan']);
    states('OBS! Här är det sesam i', ['sesam']);
    states('Viktigt: äkta parmesan', ['parmesan']);
    states('OBS: stora mängder jordnötter', ['jordnötter']);
    states('Det finns här jordnötter i såsen', ['jordnötter']);
    states('Det finns på toppen jordnötter', ['jordnötter']);
    states('There are, like, peanuts in it', ['peanuts']);
    states('There are on top some peanuts', ['peanuts']);
    states('Inte för dig som är nötkänslig', ['nötter']);
    states('Inte för laktoskänsliga', ['laktos']);
    states('Nötfri? Haha! Nej.', ['nötter']);
    states('Mjölkfri version?\nFinns inte.', ['mjölk']);
    states('Fri från nötter? Tyvärr nej.', ['nötter']);
    states('There is no dairy or gluten free option', ['dairy', 'gluten']);
    states('Mycket viktigt: äkta parmesan', ['parmesan']);
    states(
      'OBS! Oj! Här har jag lagt i ganska många hackade rostade jordnötter',
      ['rostade jordnötter'],
    );
    states('Det finns:\n- nötter\n- ägg', ['nötter', 'ägg']);
    states('Det finns jordnötter i receptet', ['jordnötter']);
    states('There are peanuts in this recipe', ['peanuts']);
  });

  group('extra rows that are accepted', () {
    states('There are many ways to cook rice', ['rice']);
    states('There is nothing better than chocolate', ['chocolate']);
  });

  group('free from it, with a negation about something else', () {
    for (final text in [
      'Inte bara nötfri utan också god',
      'Not only gluten free but also delicious',
      'Not only is it gluten free!',
      'Easy no fuss gluten free bread',
      'Glutenfri? Inga problem!',
      'Kakan är glutenfri, inte svårt alls',
      // Titles and sentences from no real video.
      'Glutenfria kanelbullar som inte blir torra',
      'Alla glutenfria mjölmixer suger inte lika mycket',
      'Gluten free bread that does not fall apart',
      "The best gluten free pizza you've never tried",
      "You won't believe these cookies are gluten free!",
      'Man märker inte att bullarna är glutenfria',
      "You can't tell it's dairy free",
      "It's not hard to make gluten free pancakes",
      'Det är inte svårt att baka glutenfritt',
      'Köp aldrig glutenfritt bröd igen',
      'Missa inte mina mjölkfria våfflor',
      'Glutenfritt är inte tråkigt',
      'Letar du efter glutenfria bullar? Då ska du inte missa de här!',
      'Looking for a dairy free dessert? No need to look further!',
      'Glutenfria muffins? Ja, och de blir inte torra!',
      'Mjölkfri glass utan glassmaskin, inga konstigheter',
      'Dairy free ice cream, no churn needed',
      "This isn't your average gluten free cake",
      'Inte svårt och helt glutenfritt',
      'Fluffiga, inte torra och de är glutenfria',
      "If you don't need it gluten free, use regular mix",
      'Glutenfri pizza: så blir botten inte seg',
      'Ingen gäst märkte att tårtan var glutenfri',
      'Tyvärr blev ljudet dåligt i den här videon om glutenfritt bröd',
      'Du behöver inte vara proffs för att baka glutenfritt',
      'Is gluten free baking hard? Not at all!',
    ]) {
      states(text, []);
    }
  });

  group('about a blog, recipe, video, book or link, and states nothing', () {
    states('Receptet på pasta finns på bloggen', []);
    states('Fler videor med choklad finns här', []);
    states('There are more chocolate recipes in my book', []);
    states('Det finns en länk till jordnötssmöret', []);
  });

  // No word between can lose the food: the rules must not know the words.
  group('with any words between', () {
    const filler = [
      'stark', 'krispiga', 'hemgjord', 'gyllene', 'finhackade', 'underbart', //
      'riktigt', 'massvis', 'ovanpå', 'inuti', 'längst', 'ner', 'botten',
      'runt',
      'kanten',
      'faktiskt',
      'alltså',
      'liksom',
      'typ',
      'oj,',
      'hoppsan!',
      'haha,', ',', 'chopped', 'crunchy', 'toasted', 'tiny', 'gorgeous',
      'hidden', 'inside', 'underneath', 'around', 'topping', 'basically',
      'honestly,', 'wow!', 'yikes,', 'somewhere', 'plenty', 'three', '(yum)',
      '–', '...', '🥜',
      'mormors', 'grovt', 'nyplockade', 'gott', 'om', 'ganska', 'under',
      'bredvid', 'av', 'burken', 'jösses,', 'japp,', 'nämligen', 'varje',
      'när', 'som', 'helst', 'och', 'men', 'homemade', 'leftover', 'beneath',
      'between', 'layers', 'you', 'know,', 'if', 'about', 'secret', 'gosh!',
      '&', '/', '(ps)', '12',
    ];
    String words(Random random) => [
      for (var n = random.nextInt(5); n > 0; n--)
        filler[random.nextInt(filler.length)],
    ].join(' ');
    void check(List<String> lost, String text, String food) {
      if (!foodsOf(text).any((f) => f.contains(food))) lost.add('$food: $text');
    }

    const swedish = ['jordnötter', 'nötter', 'sesam', 'ägg', 'parmesan'];
    const english = ['peanuts', 'walnuts', 'sesame', 'eggs', 'shrimp'];

    test('a food in a sentence with a trigger is stated', () {
      final random = Random(2609);
      final lost = <String>[];
      for (final (triggers, foods) in [
        (
          const [
            'Innehåller', 'Kan innehålla spår av', 'Allergener:', 'OBS!', //
            'OBS', 'OBS:', 'Varning!', 'Varning för', 'Viktigt:', 'Notera:',
            'Se upp för', '⚠️', 'Det finns', 'I såsen finns det', 'Den har',
            'Ej för dig som är allergisk mot', 'Inte för nötkänsliga,',
            'Ej för allergiker:', 'Den som inte tål',
          ],
          swedish,
        ),
        (
          const [
            'Contains', 'May contain', 'Allergens:', 'Warning!', 'Warning:', //
            'Note:', 'Important!', 'Heads up!', 'Beware of', 'There is',
            'There are', "There's", 'It has', 'Not for anyone allergic to',
            'Not for the lactose intolerant,', 'Nut allergy warning:',
          ],
          english,
        ),
      ]) {
        for (final trigger in triggers) {
          final end = switch (trigger) {
            'Den har' => ' i sig',
            'It has' => ' in it',
            _ => '',
          };
          for (final food in foods) {
            for (var n = 0; n < 60; n++) {
              check(
                lost,
                '$trigger ${words(random)} $food ${words(random)}$end',
                food,
              );
              // "Den har wow! Ägg i sig" is two sentences.
              if (end.isNotEmpty) continue;
              check(
                lost,
                '$trigger ${words(random)} ${food[0].toUpperCase()}'
                '${food.substring(1)} ${words(random)}',
                food,
              );
            }
          }
        }
      }
      expect(lost, isEmpty);
    });

    test('a claim that is taken back is stated', () {
      final random = Random(2609);
      final lost = <String>[];
      // These join another clause, and ", … ," is tried on its own.
      String inClause() => [
        for (final word in words(random).split(' '))
          if (!const {'men', 'som', 'och', '–', ',', 'japp,'}.contains(word))
            word.replaceAll(RegExp(r'[,!.()]'), ''),
      ].join(' ');
      for (final (claims, noes, before, forms) in [
        (
          const [
            ('nötfri', 'nötter'), ('mjölkfritt', 'mjölk'), //
            ('glutenfria', 'gluten'), ('fri från ägg', 'ägg'),
          ],
          const [
            'nej', 'inte', 'ej', 'nix', 'näpp', 'aldrig', 'knappast', //
            'tyvärr', 'finns inte', 'långt ifrån',
          ],
          const [
            'kan inte garanteras', 'kan ej garanteras vara', 'är inte', //
            'är den verkligen inte', 'är långt ifrån', 'är tyvärr knappast',
            'vi kan aldrig lova att den är', 'blir inte',
            'kan inte, tyvärr, garanteras',
          ],
          const [
            ('är kakan', 'inte'), ('är den', 'aldrig'), ('blir den', 'ej'), //
            ('är den, tyvärr,', 'inte'), ('var kakan', 'långt ifrån det'),
          ],
        ),
        (
          const [
            ('nut free', 'nuts'), ('dairy-free', 'dairy'), //
            ('gluten free', 'gluten'), ('free from eggs', 'eggs'),
          ],
          const [
            'no', 'not', 'nope', 'never', 'hardly', 'sadly', 'sorry', //
            'far from it', "it isn't",
          ],
          const [
            'cannot be guaranteed',
            "isn't",
            'is not',
            'is never',
            'is hardly', //
            'is far from', "we can't promise it is", 'is not guaranteed to be',
            "can't, sadly, be called",
          ],
          const [('is the cake', 'not'), ('is it', 'never')],
        ),
      ]) {
        for (final (claim, food) in claims) {
          for (var n = 0; n < 40; n++) {
            for (final no in noes) {
              // "Japp" is an answer of its own.
              final answer =
                  '${words(random).replaceAll('japp,', '')} $no '
                  '${words(random)}';
              final capital = '${no[0].toUpperCase()}${no.substring(1)}';
              for (final text in [
                '$claim? $answer',
                '$claim: $answer',
                '$claim ${inClause()}? $answer',
                '${words(random)} $claim? $answer',
                '$claim? ${inClause()} $capital.',
                '$claim ${inClause()}?\n$answer',
                '$claim? 🤔\n$answer',
                // "Inte mandel" is a denial of its own.
                if (!RegExp(
                  r"^(?:no|not|inte|ej|aldrig|never|finns inte|it isn't)$",
                ).hasMatch(no))
                  '$claim? 😢\n\n$capital mandel ${words(random)}',
                'Allergener:\n$claim?\n$answer',
                'Allergener:\n\n- $claim? 🤔\n- $answer',
              ]) {
                check(lost, text, food);
              }
            }
            for (final no in before) {
              check(lost, '${words(random)} $no ${inClause()} $claim', food);
              check(lost, '$no $claim ${words(random)}', food);
            }
            for (final (form, no) in forms) {
              check(lost, '$claim $form ${inClause()} $no ${inClause()}', food);
            }
          }
        }
      }
      expect(lost.take(40), isEmpty);
    });

    test('a plain denial and a plain claim still add nothing', () {
      final added = <String>[];
      void none(String text) {
        if (foodsOf(text).isNotEmpty) added.add('$text ${foodsOf(text)}');
      }

      for (final food in swedish) {
        for (final text in [
          'Innehåller inte $food', 'Innehåller inga spår av $food', //
          'Utan $food', 'Fri från $food', 'Det finns inga $food i',
          'OBS! Innehåller ej $food', 'Den har inga $food i sig',
          'Passar dig som är allergisk mot $food',
        ]) {
          none(text);
        }
      }
      for (final food in english) {
        for (final text in [
          'Contains no $food', 'Does not contain $food', 'Without $food', //
          'Free from $food', 'There are no $food in it', 'Note: no $food',
          'Safe for people allergic to $food',
        ]) {
          none(text);
        }
      }
      for (final claim in [
        'nötfri', 'mjölkfritt', 'glutenfria', 'nut free', 'dairy-free', //
        'Kakan är nötfri och äggfri', 'Nut free? Yes!', 'Glutenfri? Ja!',
        'Varning: nötfri!', 'Glutenfritt recept:', 'This is gluten free.',
      ]) {
        none(claim);
      }
      expect(added, isEmpty);
    });
  });
}
