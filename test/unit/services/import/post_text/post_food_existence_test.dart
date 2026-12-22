/// BUT-2609: "det finns nötter i, länk i bio". A recipe, video, book, blog or
/// link that is only mentioned must not hide the food, and one that is the
/// thing that exists states none. The sentences are invented.
library;

import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/import/post_text/post_food_statements.dart';
import 'package:butlery/services/import/post_text/post_published_words.dart';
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
    states('Det finns jordnötter i såsen, länk till receptet i bio', [
      'jordnötter',
    ]);
    states('Det finns sesam i dressingen, länk i bio', ['sesam']);
    states('There are peanuts in the sauce, link below', ['peanuts']);
    states('There is sesame in it, watch the video', ['sesame']);
    states('Det finns nötter i, se videon', ['nötter']);
    states('Det finns cashew i pestot som jag visar i videon', ['cashew']);
    states('Det här receptet har jordnötter i sig', ['jordnötter']);
    states('Receptet har nötter i sig', ['nötter']);
    states('This recipe has nuts in it', ['nuts']);
    states('This recipe has nuts', ['nuts']);
    states('I receptet finns nötter', ['nötter']);
    states('I det här receptet finns nötter', ['nötter']);
    states('Receptet på pasta finns på bloggen', []);
    states('Fler recept med kyckling finns i boken', []);
    states('Det finns ett recept på pasta på bloggen', []);
    states('There is a video about bread', []);
    states('There are more recipes with chicken in my book', []);
    states('There are more chocolate recipes in my book', []);
  });

  group('sentences the rules were not built from', () {
    states('Obs för länken: i kakan finns mandel', ['mandel']);
    states('Som jag säger i videon finns det räkor i wokröran', ['räkor']);
    states('Videon visar att nötter finns i botten', ['nötter']);
    states('Kolla videon och valnötter finns i fyllningen', ['valnötter']);
    states('Där i slutet av videon finns hasselnötter ovanpå', [
      'hasselnötter',
    ]);
    states('Receptet finns det massor av ägg i', ['ägg']);
    states('Det finns, vilket videon visar, ägg i smeten', ['ägg']);
    states('Receptet finns i bio, det finns även sesam i brödet', ['sesam']);
    states('Det finns en video på bloggen och jordnötter i såsen', [
      'jordnötter',
    ]);
    states('Enligt boken finns det senap i majonnäsen', ['senap']);
    states('Det finns ägg enligt receptet', ['ägg']);
    states('Finns det mjölk i? Ja, se receptet', ['mjölk']);
    states("There's shrimp paste in the curry (recipe in my book)", [
      'shrimp',
    ]);
    states('There are almonds link in bio', ['almonds']);
    states('As the video says there are walnuts inside', ['walnuts']);
    states('In this recipe there is hidden mustard', ['mustard']);
    states('There are eggs in every recipe of mine', ['eggs']);
    states('There was fish sauce in the original recipe', ['fish']);
    states('My recipe has peanut butter, blog post below', ['peanut']);
    states('The cake has pistachios in it 👉 link', ['pistachios']);
    states('Mina bästa brödrecept finns samlade i en ny bok', []);
    states('Det finns massor av recept på bröd på bloggen', []);
    states('På bloggen finns ett recept på pannkakor', []);
    states('I min bok finns fler recept med lax', []);
    states('Länk till pastan finns i bio', []);
    states('Var finns receptet på kladdkaka med mandel?', []);
    states('Videon om surdegsbröd finns på min kanal', []);
    states('Det finns glutenfria recept på pasta på bloggen', []);
    states('Det finns nu en ny video om ostkaka', []);
    states('Det finns också en länk till smörknivarna', []);
    states('Recept på bröd och pasta finns på bloggen', []);
    states('Boken med alla mina kycklingrecept finns i butik', []);
    states('There is a new blog about cheese', []);
    states("There's a link to the butter dish below", []);
    states('There are two videos on noodles this week', []);
    states('There are plenty of gluten free recipes with rice on my blog', []);
    states("There's a peanut butter cookie recipe on the blog", []);
    states('There will be more salmon recipes in the next video', []);
  });

  group('forty more, half of them stating nothing', () {
    states(
      'Det finns lite honung och cashew i dressingen (recept: länk i bio)',
      ['cashew'],
    );
    states('Boken säger annat men det finns faktiskt ägg i', ['ägg']);
    states('Nötterna som syns i videon finns i toppingen', ['nötterna']);
    states('I videons kaka finns det sesam', ['sesam']);
    states('Ni som sett videon vet att det finns räkor i', ['räkor']);
    states('Följ länken! Det finns mandel i botten', ['mandel']);
    states('Länken funkar inte, men det finns mandel i botten', ['mandel']);
    states('Det finns både nötter och recept i den här lådan', ['nötter']);
    states('Finns nötter i, se bloggen', ['nötter']);
    states('Det finns inte ägg i men senap, recept i bio', ['senap']);
    states('Till receptet hör pesto och där finns cashew', ['cashew']);
    states('Grundreceptet har både mjölk och ägg i sig', ['mjölk', 'ägg']);
    states('Det fanns tyvärr spår i brödet av sesam enligt länken', ['sesam']);
    states('The link is in my bio and there are cashews in the cream', [
      'cashews',
    ]);
    states('Before you watch the video: there is soy in the glaze', ['soy']);
    states('There are, see the video, three eggs in it', ['eggs']);
    states('Recipes vary but there is always egg in mine', ['egg']);
    states('The original recipe had shrimp in it', ['shrimp']);
    states("There's milk in the batter, full recipe on the blog", ['milk']);
    states('In my book version there are hazelnuts', ['hazelnuts']);
    states('Fler videor om bröd finns på kanalen', []);
    states('Nya boken om ost finns ute nu', []);
    states('Det finns en hel bok om choklad', []);
    states('Det finns snart fler videor med fisk', []);
    states('Receptet på min morotskaka med färskost finns i länken', []);
    states('Finns receptet på såsen någonstans?', []);
    states('Länken till mandelmjölet finns i min bio', []);
    states('Alla mina recept utan ägg finns på bloggen', []);
    states('Det finns hur många pastarecept som helst på bloggen', []);
    states('På min blogg finns det också ett recept på nötkräm', []);
    states('Visst finns det recept på smördeg i boken', []);
    states('Det finns även länkar till mjölet jag använder', []);
    states('There is a whole book about cheese', []);
    states('There are links to the flour I use', []);
    states("There's a full video on how to make butter", []);
    states('There are lots of videos about shrimp tacos', []);
    states('There are egg recipes and cheese recipes on my blog', []);
    states('There is an almond cake recipe on the blog', []);
    states('There were so many recipes for bread in that book', []);
  });

  group('only the phrase of the recipe or link is left out', () {
    states('Det finns länk i bio och nötter i kakan', ['nötter']);
    states("There's a link below, peanuts in the sauce", ['peanuts']);
    states('Det finns recept på bloggen men nötter i', ['nötter']);
    states('There is a video version with almonds in it', ['almonds']);
    states('The recipe in my book has nuts', ['nuts']);
    states('Receptet i boken har nötter', ['nötter']);
    states('The recipe on my blog contains nuts', ['nuts']);
    states("There's bok choy, sesame oil and soy sauce", [
      'bok choy',
      'sesame',
      'soy',
    ]);
    states('There is bok choy and peanuts', ['peanuts']);
    states('Det finns korvlänkar med vetemjöl', ['vetemjöl']);
    states('There are breakfast links made with milk', ['milk']);
    states('There are pork links with milk in the pan, link in bio', ['milk']);
    states('Det finns recept på pasta och bröd på bloggen', []);
    states('There are recipes with chicken, rice and beans in my book', []);
    states('Det finns recept på lax i ugn på bloggen', []);
    states('Receptet på pasta har jag lagt på bloggen', []);
  });

  group('extra rows that are accepted', () {
    states('There is also my book about bread and butter', ['butter']);
    states('Is there a video with eggs? There is a link', ['eggs']);
    states("If you like tofu there's a recipe in my book", ['tofu']);
    // "Pålägg" and "pizza" are no known foods, so the lists end there.
    states('Recept på soppa, bröd och pålägg finns på bloggen', ['bröd']);
    states('There are recipes for pasta and pizza dough on my blog', ['pasta']);
  });

  group('thirty more', () {
    states('Länk finns i bio, vi har cashew i såsen', ['cashew']);
    states('Det finns en video som visar hur räkorna läggs i', ['räkorna']);
    states('Det finns en bok bredvid skålen med nötter', ['nötter']);
    states('Receptet finns här och kakan toppas med mandel', ['mandel']);
    states('Receptet finns här: 2 ägg, mjölk', ['ägg', 'mjölk']);
    states('Det finns recept i bio (obs mandel i botten)', ['mandel']);
    states('Det finns ett nytt recept på bloggen där jag har sesam', ['sesam']);
    states('Det finns länkar till allt, även tahinin i dressingen', [
      'tahinin',
    ]);
    states('Det finns recept på kakan med hasselnötter i smeten', [
      'hasselnötter',
    ]);
    states('Mitt recept från boken har både ägg och smör', ['ägg', 'smör']);
    states('Receptet, som är från bloggen, har jordnötter', ['jordnötter']);
    states('There is a recipe card and walnuts in the box', ['walnuts']);
    states("There's a video on my channel where I add shrimp", ['shrimp']);
    states('There are smoked links in the pan with mustard', ['mustard']);
    states('There is a book on the table next to the peanuts', ['peanuts']);
    states('There is a link and yes there is egg', ['egg']);
    states('My blog recipe has always had fish sauce', ['fish']);
    states('This recipe, like the video, has soy', ['soy']);
    states('Link is in bio! There is a hint of almond', ['almond']);
    states('There is a recipe below + hazelnuts on top', ['hazelnuts']);
    states('Det finns en video om ostbågar på bloggen', []);
    states('Fler recept med lax, räkor och musslor finns i boken', []);
    states('Det finns ett recept och en video om surdegsbröd', []);
    states('Det finns recept på fisk eller kyckling i min nya bok', []);
    states('There are videos about bread, cheese and butter on my blog', []);
    states('There is a new recipe for shrimp tacos', []);
    states('There is a link to the almond flour I use', []);
    states('Recept på glutenfri pasta finns i länken', []);
    states('Länkar till mjölet och smöret finns i bio', []);
  });

  group('the round after the phrase was drawn', () {
    states('Det finns en länk till skålen jag har nötter i', ['nötter']);
    states('Det finns länk i profilen / jordnötter i såsen', ['jordnötter']);
    states('Det finns recept i bion samt spritsad grädde med mandel', [
      'grädde',
    ]);
    states('Bloggen finns kvar! Det finns ägg i smeten', ['ägg']);
    states('Kokboken finns att köpa, i kakan ingår mandel', ['mandel']);
    states('Det finns videor varje vecka och idag blir det räkor', ['räkor']);
    states('Det finns en bok till dig som gillar nötter', ['nötter']);
    states('There is a link in the bio with milk in the batter', ['milk']);
    states('There is a video of me adding eggs to the batter', ['eggs']);
    states('There is a recipe on my blog but this one has cashews', [
      'cashews',
    ]);
    states('The recipe from the video had shrimp', ['shrimp']);
    states('There is bok choi with peanut sauce', ['peanut']);
    states('There is a video recipe and sesame seeds on the bun', ['sesame']);
    states('There are chicken links with cheese inside', ['cheese']);
    states('Det finns två recept på räkor', []);
    states('Det finns en ny video med pannkakor på kanalen', []);
    states('Länk till tahinin finns i bio', []);
    states('There is a blog about tofu', []);
  });

  test('no known food is a word for a recipe, video, book, blog or link', () {
    final read = [
      for (final name in KnownIngredients.all)
        for (final text in [name, '$name i bio', '$name to go'])
          if (text
              .split(' ')
              .indexed
              .any(
                (w) =>
                    w.$1 < name.split(' ').length &&
                    PostPublishedWords.isAt(
                      text.split(' '),
                      w.$1,
                      (_) => false,
                    ),
              ))
            name,
    ];
    expect(read, isEmpty);
  });

  test('no food after a phrase about a recipe or link is hidden', () {
    final lost = <String>[];
    for (final (phrases, joins, foods, ends) in [
      (
        [
          'Det finns länk i bio', 'Det finns ett recept på pasta', //
          'Receptet på pasta finns på bloggen', 'Det finns en video om bröd',
          'Länken till receptet finns i bio', 'I boken finns fler recept',
          'Det finns recept på bröd och pasta i boken', 'Videon finns nu',
          'Det finns recept på bloggen', 'Det finns en länk till mjölet',
        ],
        [', ', ' och ', ' men ', ' samt ', ' (', ' – ', ', och ', ' 👉 '],
        ['jordnötter', 'sesam', 'ägg', 'räkor'],
        [' i kakan', ' i', ' i den', ' ovanpå', ''],
      ),
      (
        [
          "There's a link below", 'There is a video about bread', //
          'There are recipes with chicken in my book', 'There is a link in bio',
          'There are more chocolate recipes on my blog',
          'There are links to the flour I use', 'There is a new video',
        ],
        [', ', ' and ', ' but ', ' plus ', ' (', ' - ', ', and '],
        ['peanuts', 'sesame', 'eggs', 'shrimp'],
        [' in the sauce', ' in it', ' on top', ''],
      ),
    ]) {
      for (final phrase in phrases) {
        for (final join in joins) {
          for (final food in foods) {
            for (final end in ends) {
              final text = '$phrase$join$food$end';
              if (!foodsOf(text).contains(food)) lost.add(text);
            }
          }
        }
      }
    }
    expect(lost.take(40), isEmpty);
  });

  test('no tail about a link, video, blog, recipe or book hides the food', () {
    const swedish = [
      'Det finns {f} i såsen', 'Det finns {f} i', 'I såsen finns det {f}', //
      '{f} finns i såsen', 'Den har {f} i sig', 'Receptet har {f} i sig',
      'Det finns massor av hackade {f}', 'I receptet finns {f}',
    ];
    const swedishTails = [
      'länk i bio', 'länk till receptet i bio', 'se videon', 'se bloggen', //
      'receptet finns på bloggen', 'recept i kommentaren', 'boken finns nu',
      'som jag visar i videon', 'enligt receptet', 'köp min bok',
      'det finns en video på bloggen', 'videor varje dag',
    ];
    const english = [
      'There are {f} in the sauce', 'There is some {f} in it', //
      "There's {f} on top", 'It has {f} in it', 'This recipe has {f} in it',
      'In the sauce there are {f}',
    ];
    const englishTails = [
      'link below', 'link in bio', 'watch the video', 'recipe on my blog', //
      'as in my book', 'as the video shows', 'more recipes in my book',
      'there is a video too', 'recipe linked', 'see the link for the recipe',
    ];
    final lost = <String>[];
    for (final (sentences, foods, tails) in [
      (swedish, ['jordnötter', 'sesam', 'ägg', 'räkor'], swedishTails),
      (english, ['peanuts', 'sesame', 'eggs', 'shrimp'], englishTails),
    ]) {
      for (final sentence in sentences) {
        for (final food in foods) {
          for (final tail in tails) {
            for (final join in [
              ', ',
              ' ',
              ' - ',
              '. ',
              ' 👉 ',
              ' (',
              ' och ',
            ]) {
              final text = '${sentence.replaceAll('{f}', food)}$join$tail';
              if (!foodsOf(text).contains(food)) lost.add(text);
            }
          }
        }
      }
    }
    expect(lost.take(40), isEmpty);
  });
}
