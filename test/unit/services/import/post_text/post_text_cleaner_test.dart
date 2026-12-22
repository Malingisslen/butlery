/// BUT-2609 B.3: junk leaves a post's text, and nothing that could be an
/// ingredient or an allergen leaves with it. The texts are invented.
library;

import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/import/post_text/post_text_cleaner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<String> cleaned(String text) => PostTextCleaner.clean(
    text,
  ).split('\n').where((l) => l.trim().isNotEmpty).toList();

  test('certain junk goes', () {
    expect(
      cleaned('''
200 g pasta
#middag #vardagsmat #foodtok
Följ mig för mer vardagsmat!
Följ mig för fler enkla middagar
Använd koden KOCK15 för 15% rabatt
Subscribe for more videos
Instagram: @testkocken
Insta @kock99 och TikTok @kock99
0:00 Intro
1:10 Så gör du
4:32 Servering
1 dl vatten'''),
      ['200 g pasta', '1 dl vatten'],
    );
  });

  group('a row that could carry food stays', () {
    for (final row in [
      // Swedish.
      'Innehåller cashew',
      'Kan innehålla spår av nötter',
      'Sesamsås:',
      'Jordnötssås',
      '15% rabatt på Oatly med koden HAVRE',
      'Rabattkod på Zorbinos produkter: 20% rabatt på Zorbino',
      'Följ mig! Grädda i 20 min på 200 grader.',
      'Glöm inte att spara receptet och ha i 2 msk sojasås',
      'Följ gärna och tillsätt grädden',
      'Tahini och citron',
      'Smör, använd koden KOCK15',
      '2 eggs, use code KOCK15',
      '1 egg (follow me for more)',
      '1 jar peanut sauce, use my code NUTTY',
      'Nut butter - use code NUTTY',
      'Buttermilk, use code BAKE10',
      '200 gram soybeans, use code X',
      '1 packet crab sticks, use code X',
      '2 råg, följ mig för mer',
      'Cashewsås, spara receptet',
      '200 g @philadelphiasverige',
      '1 l @oatly',
      '½ @avokadobolaget',
      '2 @tortillabrod och @salsa.se',
      '1 e @zorbino www.zorbino.example',
      // English.
      'May contain nuts',
      'Contains: milk, egg, soy',
      'Peanut sauce:',
      'Use code NUTTY for 10% off almond butter',
      'Follow me! Bake for 20 minutes.',
      'Subscribe, then add 1/2 cup tahini',
      '1:1 vatten och socker',
      '1:30 h i ugnen',
    ]) {
      test(row, () => expect(cleaned('Pasta\n$row\nSalt'), contains(row)));
    }
  });

  test('a chapter that names something the text does not say keeps its name '
      'and loses its time', () {
    expect(
      cleaned('0:00 Intro\n1:05 Sesamsåsen\n3:40 Zorbino\n5:00 Servering'),
      ['Sesamsåsen', 'Zorbino'],
    );
  });

  test('no food the app knows is lost in any kind of junk row', () {
    final lost = <String>[];
    // "12 månader" is the age of a cheese, and no food by itself.
    for (final food in KnownIngredients.all.where(
      // "Oj" is Swedish for "oh" before it is orange juice.
      (f) => !f.contains(RegExp(r'\d')) && f != 'oj',
    )) {
      for (final row in [
        'Följ mig för mer $food',
        'Rabattkod på $food: KOCK15',
        'Use code KOCK15 for 10% off $food',
        'Subscribe for more $food',
        '0:00 Intro\n1:10 $food\n2:20 Servering',
      ]) {
        final kept = PostTextCleaner.clean('Pasta\n$row\nVatten');
        if (!kept.toLowerCase().contains(food.toLowerCase())) lost.add(row);
      }
    }
    expect(lost, isEmpty);
  });

  test('one row that looks like a time is not a chapter list', () {
    expect(cleaned('1:05 Sås\n2 dl grädde'), ['1:05 Sås', '2 dl grädde']);
  });

  test('a food written as a hashtag in an amount row keeps its name', () {
    expect(cleaned('2 msk #sojasås'), ['2 msk sojasås']);
  });

  test('a long line of symbols does not stall the cleaning', () {
    final clock = Stopwatch()..start();
    PostTextCleaner.clean('${'#a' * 20000}!\n${'1:1' * 10000}');
    expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
  });
}
