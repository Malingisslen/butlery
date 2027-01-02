/// A word of a step that is no food where it stands holds back no "free from",
/// and the same word as a food still does (BUT-2609). Through the app's own
/// tagger over the committed ingredient registry.
library;

import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/import/page_lines/left_out_food.dart';
import 'package:butlery/services/import/page_lines/words_as_no_food.dart';
import 'package:flutter_test/flutter_test.dart';

import 'registry_allergens.dart';

const _noFood = [
  'Koka tills köttet är mört.',
  'Låt puttra tills det är riktigt mört.',
  'Sjud tills köttet blivit mjukt och mört, ca 2 timmar.',
  'Skär i långa strimlor.',
  'Strimla kålen till långa remsor.',
  'Täck med en ren handduk.',
  'Torka av med en ren och torr trasa.',
  'Sätt in en ren ugnsplåt.',
  'Gräddas i 20 minuter.',
  'Låt svalna när den gräddats klart.',
  'Gräddningstiden beror på ugnen.',
  'Låt svalna på ett brödgaller.',
  'Rulla degbiten till en korv, ca 20 cm.',
  'Forma den till en lång korv.',
  'Rulla till små korvar.',
  'Rulla bollar stora som valnötter.',
  'Klicka ut smeten, i storlek som en hasselnöt.',
  'Forma valnötsstora bollar.',
  'Mal kryddorna i en mortel.',
  'Pour into hot glass jars.',
  'Use a glass baking dish.',
  'Mix with a dough hook.',
  'Line a bread tin.',
  'Roll into walnut-sized balls.',
  'Roll into balls the size of a walnut.',
  'Roll it into a long sausage shape.',
  'Roll out into a sausage.',
];

/// The same words as food, and other food beside one of the phrases.
const _food = [
  'Stekt mört med dill.',
  'Lägg i mört och potatis.',
  'Toppa med mört kokt i lag.',
  'Koka långa i lagen.',
  'Lägg i långa, strimlor av purjo och salt.',
  'Skär långa i strimlor.',
  'Stek ren och lök.',
  'Toppa med en bit ren.',
  'Lägg i mal och lök.',
  'Strö över valnötter.',
  'Forma bollar stora som valnötter och rulla i valnötter.',
  'Tillsätt en valnöt.',
  'Forma valnötsstora bollar av mandelmassa.',
  'Häll på grädde.',
  'Gräddas i 20 minuter. Toppa med vispad grädde.',
  'Toppa med glass.',
  'Serve in glass jars with cream.',
  'Add the walnuts.',
  'Roll into walnut-sized balls and coat in almonds.',
  'Roll the dough into a sausage roll.',
  'Top it with a sausage.',
  'Use a dough hook, then add milk.',
  'Serve on bread.',
  'Koka tills köttet är mört. Toppa med stekt mört.',
  'Rosta skivorna i brödrosten.',
  'Servera röran i brödformar.',
  'Häll i en smord brödform.',
  'Skiva och ät. Använd en brödkniv.',
  'Cut it with a bread knife.',
  // Could be food, so they are left alone.
  'Crumble in a beef stock pot.',
  'Smörj formen.',
];

void main() {
  late LeftOutFood food;

  /// Nothing that covers meat, unless the step speaks of the meat.
  List<String> rowsFor(String step) => [
    if (step.toLowerCase().contains('köttet')) '500 g högrev',
    '500 g potatis',
    '1 gul lök',
    '1 krm salt',
  ];

  setUpAll(() async {
    final read = (await registryAllergens()).allergensOf;
    food = LeftOutFood(read, title: 'Gryta');
  });

  test('words that are no food where they stand leave no doubt', () async {
    for (final step in _noFood) {
      expect(
        await food.mentionsLeaveDoubt([step], rowsFor(step)),
        isFalse,
        reason: step,
      );
    }
  });

  test('the same words as food, and food beside them, still do', () async {
    for (final step in _food) {
      expect(
        await food.mentionsLeaveDoubt([step], rowsFor(step)),
        isTrue,
        reason: step,
      );
    }
  });

  test('only the shape is taken out, never the food after it', () {
    expect(
      WordsAsNoFood.removedFrom('Forma den till en korv med ost.'),
      'Forma den till en  –  med ost.',
    );
    expect(
      WordsAsNoFood.removedFrom('Rulla den till en korv, lägg på korven.'),
      'Rulla den till en  – , lägg på korven.',
    );
    for (final text in const [
      'Servera till en korv.',
      'Rulla ihop och servera till en korv.',
    ]) {
      expect(WordsAsNoFood.removedFrom(text), text);
    }
  });

  test('no food the lists know loses a word, alone or in a sentence', () {
    for (final name in KnownIngredients.all) {
      for (final text in [
        name,
        'Servera med $name och sallad.',
        'Lägg i $name. Rör om.',
        'Stir in the $name and serve.',
      ]) {
        expect(WordsAsNoFood.removedFrom(text), text, reason: name);
      }
    }
  });
}
