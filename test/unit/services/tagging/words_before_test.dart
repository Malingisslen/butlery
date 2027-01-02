/// BUT-2779: an unknown word directly before a known food ("zhoug mjölk",
/// "zhoug filet") proves nothing free, while known Swedish and English
/// describing words, units and makers still read in full. Run over the
/// committed registry snapshot, the real lookup and the real tagger.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/services/tagging/words_before.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/helpers/registry_snapshot.dart';

void main() {
  late IngredientLookupService lookup;

  setUpAll(() async {
    lookup = IngredientLookupService(
      ingredientRepository: await registrySnapshot(),
      userIngredientRepository: NoUserIngredients(),
    );
  });

  Future<({double coverage, TagResult tag})> tagged(String row) async {
    final result = await lookup.lookupFromRaw([row]);
    final tag = TagGenerator(firebaseConfig: null).generate(
      ingredients: result,
      recipe: Recipe.personal(
        title: 'Rätt',
        description: '',
        ingredients: [row],
        instructions: const ['Blanda.'],
        mealType: 'middag',
        portions: 4,
        timeMinutes: 10,
      ),
    );
    return (coverage: result.coverage, tag: tag);
  }

  group('unknown word before a known food proves nothing free', () {
    for (final row in [
      'zhoug mjölk',
      'zhoug filet',
      'zhoug file',
      'zhoug butter',
      'zhoug milk',
      'zorka tomat',
      'harissa cream',
      'blarg flour',
      'zhoug, 2 dl mjölk',
      '2 dl mjölk, zhoug',
      'zhoug till servering',
      'zhoug till garnering',
      'isbergs mjölk',
      'zhoug grytkött i kycklingbuljong',
      // Words that end like Swedish adjectives/participles but name foods,
      // allergens, seasonings or plant-based makers.
      'oat mjölk',
      'wheat pasta',
      'mead mjölk',
      'krydda mjölk',
      'soppkrydda mjölk',
      'sojabaserad mjölk',
      'chocolat mjölk',
      'bönkurd mjölk',
      'präst ost',
      'crust mjölk',
      'shortcrust mjölk',
      'smelt lax',
      'flathead lax',
      'goat ost',
      'spread bröd',
      'planti grädde',
      'sproud mjölk',
      'alpro mjölk',
      'alpro® mjölk',
      'oatly® grädde',
      'yipin mjölk',
      'anamma mjölk',
      'fazer mjölk',
      'cloetta mjölk',
      'kind mjölk',
      'ka zorka® mjölk',
      'zhoug myzhoug® mjölk',
      'griljerad lax',
      'julgriljerad skinka',
      'parmalindad sparris',
      'creamed corn',
      'floured chicken',
      'crusted salmon',
      'gräddfärskt lax',
      'frysmörad lax',
      // Real cookbook rows that stay uncertain for safety.
      '1 tsk herbamare-salt eller annat örtsalt',
      '½ dl lättmajonnäs + ½ dl gräddfil',
    ]) {
      test('"$row"', () async {
        final out = await tagged(row);
        expect(out.coverage, lessThan(1));
        expect(out.tag.allergenStatus.values, isNot(contains(TriState.free)));
      });
    }
  });

  group('ordinary Swedish and English rows still read in full', () {
    for (final row in [
      // Swedish
      '2 dl hackad tomat',
      '1 röd paprika',
      '1 grön paprika',
      '2 dl ljum mjölk',
      '½ kuvert saffran',
      'några salladsblad',
      '1 litet stånd färsk fänkål',
      '2 dl vispbar grädde',
      '1 späd purjolök',
      '1 ¼ dl kokhett vatten',
      '2 hela kycklingar',
      'en aning riven muskotnöt',
      '750 g jämnstor potatis med skal',
      '8 medelstora långsmala potatisar',
      '1 "bricka" smörgåskrasse',
      '½ msk nystötta kardemummakärnor',
      '2–3 msk röd eller grön thailändsk currypasta',
      '2 dl ekologisk mjölk',
      '1 dl Arla mellanmjölk',
      'isbergs sallad',
      'lollo rosso sallad',
      'babyleaf sallad',
      '1 huvud sallat',
      '1 ring falukorv',
      '1 burk Arla Köket matlagningsgrädde',
      'servera med ris',
      'garnera med persilja',
      'krossat vete till servering',
      'ris till servering',
      '1 msk. smör',
      // English
      '2 cups finely chopped onion',
      '1 tbsp extra virgin olive oil',
      '3 large ripe tomatoes',
      '1 can diced tomatoes',
      '2 tbsp unsalted butter',
      '1 cup organic milk',
      '2 cloves freshly minced garlic',
    ]) {
      test('"$row"', () async {
        final out = await tagged(row);
        expect(out.coverage, 1);
      });
    }
  });

  test('trademark symbol marks a brand word in the row', () {
    expect(WordsBefore.describe('zorka', 'zorka® mjölk'), isTrue);
    expect(WordsBefore.describe('zorka', 'zorka™ mjölk'), isTrue);
    expect(WordsBefore.describe('alpro', 'alpro® mjölk'), isFalse);
    expect(WordsBefore.describe('oatly', 'oatly® grädde'), isFalse);
    expect(WordsBefore.describe('zorka', 'zorka mjölk'), isFalse);
    expect(WordsBefore.describe('ka', 'ka zorka® mjölk'), isFalse);
    expect(WordsBefore.describe('zhoug', 'zhoug myzhoug® mjölk'), isFalse);
    expect(WordsBefore.describe('griljerad', 'griljerad skinka'), isFalse);
  });

  test('tag generator version is bumped past 2.4.36', () {
    expect(kTagGeneratorVersion, '2.4.48');
  });
}
