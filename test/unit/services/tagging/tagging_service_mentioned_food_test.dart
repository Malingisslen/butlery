import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../import_gate/tag_gate.dart';

void main() {
  late TaggingService tagger;

  setUpAll(() async {
    tagger = (await buildTagger()).tagger;
  });

  Recipe recipe({
    required String title,
    String description = '',
    required List<String> ingredients,
    required List<String> instructions,
  }) => Recipe.personal(
    title: title,
    description: description,
    mealType: 'Middag',
    ingredients: ingredients,
    instructions: instructions,
  );

  group('Rule-path unmeasured allergen mentions (BUT-2609)', () {
    for (final (what, rec, allergen) in [
      (
        'Swedish step mentions mandelflarn without an almond row',
        recipe(
          title: 'Kycklinggryta',
          ingredients: const ['500 g kyckling', '2 dl grädde', '1 krm salt'],
          instructions: const [
            'Koka ihop grytan.',
            'Serveras gärna med rostade mandelflarn.',
          ],
        ),
        'nötter',
      ),
      (
        'English step mentions almond flakes without an almond row',
        recipe(
          title: 'Chicken stew',
          ingredients: const ['500 g chicken', '200 ml cream', '5 g salt'],
          instructions: const [
            'Simmer until done.',
            'Serve with rice and almond flakes.',
          ],
        ),
        'nötter',
      ),
      (
        'Swedish title mentions mandelflarn without an almond row',
        recipe(
          title: 'Lax med mandelflarn',
          ingredients: const ['500 g kyckling', '2 dl grädde'],
          instructions: const ['Stek kycklingen i panna.'],
        ),
        'nötter',
      ),
      (
        'English title mentions butter without a dairy row',
        recipe(
          title: 'Butter chicken',
          ingredients: const ['500 g chicken', '1 onion', '5 g salt'],
          instructions: const ['Simmer until tender.'],
        ),
        'mjölk',
      ),
      (
        'Swedish description mentions mandelflarn without an almond row',
        recipe(
          title: 'Kycklinggryta',
          description: 'Serveras gärna med rostade mandelflarn.',
          ingredients: const ['500 g kyckling', '2 dl grädde'],
          instructions: const ['Koka ihop grytan.'],
        ),
        'nötter',
      ),
      (
        'English description mentions walnut crumbs without a nut row',
        recipe(
          title: 'Chicken stew',
          description: 'Top with walnut crumbs before serving.',
          ingredients: const ['500 g chicken', '200 ml cream'],
          instructions: const ['Simmer until tender.'],
        ),
        'nötter',
      ),
      (
        'Swedish "utan" phrase in title still withholds free-from safely',
        recipe(
          title: 'Kladdkaka utan ägg',
          ingredients: const [
            '100 g smör',
            '2 dl socker',
            '1 dl vetemjöl',
            '3 msk kakao',
          ],
          instructions: const ['Rör ihop smeten och grädda.'],
        ),
        'ägg',
      ),
      (
        'English "without" phrase in step still withholds free-from safely',
        recipe(
          title: 'Chocolate cake',
          ingredients: const [
            '100 g butter',
            '200 g sugar',
            '100 g wheat flour',
          ],
          instructions: const ['Serve without walnuts or with berries.'],
        ),
        'nötter',
      ),
      (
        'Accompaniment sauce after "med" in title (bearnaisesås) holds back '
            'free-from when missing from ingredients',
        recipe(
          title: 'Lax med bearnaisesås',
          ingredients: const ['400 g lax', '1 kg potatis', '1 tsk salt'],
          instructions: const ['Stek laxen och koka potatisen.'],
        ),
        'ägg',
      ),
      (
        'Accompaniment after "med" in title (remouladsås) holds back free-from',
        recipe(
          title: 'Stekt fisk med remouladsås',
          ingredients: const ['400 g torsk', '1 kg potatis', '1 tsk salt'],
          instructions: const ['Stek fisken och servera med potatis.'],
        ),
        'senap',
      ),
      (
        'Accompaniment after "med" in title (hollandaisesås) holds back '
            'free-from',
        recipe(
          title: 'Lax med hollandaisesås',
          ingredients: const ['400 g lax', '1 kg potatis', '1 tsk salt'],
          instructions: const ['Stek laxen och koka potatisen.'],
        ),
        'ägg',
      ),
      (
        'Accompaniment after "med" in title (skagenröra) holds back free-from',
        recipe(
          title: 'Kyckling med skagenröra',
          ingredients: const ['400 g kyckling', '1 kg potatis', '1 tsk salt'],
          instructions: const ['Stek kycklingen och koka potatisen.'],
        ),
        'skaldjur',
      ),
      (
        'Aged cheese (parmesanost) does not cover bare "ost" for lactose',
        recipe(
          title: 'Pasta',
          ingredients: const ['400 g pasta', '50 g parmesanost'],
          instructions: const ['Koka pastan.', 'Toppa med riven ost.'],
        ),
        'laktos',
      ),
      (
        'Plant-based cheese (vegansk fetaost) does not cover bare "ost" for '
            'dairy',
        recipe(
          title: 'Sallad',
          ingredients: const ['500 g kyckling', '100 g vegansk fetaost'],
          instructions: const ['Stek kycklingen.', 'Servera med ost.'],
        ),
        'mjölk',
      ),
    ]) {
      test(what, () async {
        final full = await tagger.generateTags(rec);
        final read = await tagger.readTags(rec);
        final preview = await tagger.generatePhase1Preview(rec);

        for (final tags in [full, read, preview]) {
          expect(tags, isNotNull);
          expect(tags!.allergenStatus[allergen], TriState.unknown);
          expect(tags.allergenStatus.values, isNot(contains(TriState.free)));
          expect(tags.dietaryStatus.values, isNot(contains(TriState.free)));
          expect(tags.lineChoices, isNull);
          expect(tags.household, isNull);
        }

        // Never invents ingredient rows or claims CONTAINS without a row.
        expect(rec.core.ingredients, isNot(contains('mandelflarn')));
        expect(full!.allergenStatus[allergen], isNot(TriState.contains));

        final tagged = rec.copyWith(tagResult: full);
        expect(
          AllergenVerdict.forAllergen(tagged, allergen).effective,
          TriState.unknown,
        );
      });
    }

    test(
      'recovers free-from when the missing ingredient row is added on edit',
      () async {
        final before = recipe(
          title: 'Kycklinggryta',
          ingredients: const ['500 g kyckling', '1 gul lök', '1 krm salt'],
          instructions: const ['Serveras gärna med rostade mandelflarn.'],
        );
        final beforeTags = await tagger.generateTags(before);
        expect(beforeTags!.allergenStatus['nötter'], TriState.unknown);
        expect(beforeTags.allergenStatus['gluten'], TriState.unknown);

        final edited = before.copyWith(
          ingredients: const [
            '500 g kyckling',
            '1 gul lök',
            '1 krm salt',
            '50 g mandel',
          ],
        );
        final editedTags = await tagger.generateTags(edited);
        expect(editedTags!.allergenStatus['nötter'], TriState.contains);
        expect(editedTags.allergenStatus['gluten'], TriState.free);
        expect(editedTags.allergenStatus['mjölk'], TriState.free);
      },
    );

    test(
      'clears lineChoices when a step mentions an unaccounted allergen or '
      'category head only offered in a choice row',
      () async {
        final rec = recipe(
          title: 'Stekt kyckling',
          ingredients: const ['500 g kyckling', '50 g smör eller olja'],
          instructions: const ['Stek kycklingen.', 'Servera med sesamfrön.'],
        );
        final tags = await tagger.generateTags(rec);
        expect(tags!.allergenStatus['mjölk'], TriState.contains);
        expect(tags.allergenStatus['sesam'], TriState.unknown);
        expect(tags.lineChoices, isNull);

        final choiceOst = recipe(
          title: 'Sallad',
          ingredients: const ['1 gurka', '50 g fetaost eller oliver'],
          instructions: const ['Skär gurkan.', 'Toppa med ost.'],
        );
        final choiceTags = await tagger.generateTags(choiceOst);
        expect(choiceTags!.allergenStatus['mjölk'], TriState.contains);
        expect(choiceTags.allergenStatus['gluten'], TriState.unknown);
        expect(choiceTags.lineChoices, isNull);
      },
    );

    test('keeps free-from for accounted, non-allergen, plant-milk, and '
        'homemade composite dish mentions', () async {
      for (final (rec, freeAllergen) in [
        (
          recipe(
            title: 'Kycklinggryta',
            description: 'En enkel vardagsgryta.',
            ingredients: const ['500 g kyckling', '1 gul lök', '1 krm salt'],
            instructions: const [
              'Rör ner kokosmjölk och servera med kokt ris.',
            ],
          ),
          'mjölk',
        ),
        (
          recipe(
            title: 'Chicken stew',
            description: 'A simple weeknight dinner.',
            ingredients: const ['500 g chicken', '1 onion', '5 g salt'],
            instructions: const ['Stir in coconut milk and serve with rice.'],
          ),
          'mjölk',
        ),
        (
          recipe(
            title: 'Klassiska svenska köttbullar',
            description: 'Perfekta köttbullar gjorda på nötfärs.',
            ingredients: const [
              '500 g nötfärs',
              '1 ägg',
              '2 dl ströbröd',
              '1 dl mjölk',
              '1 gul lök',
              '1 tsk salt',
            ],
            instructions: const ['Forma bullar och stek i panna.'],
          ),
          'nötter',
        ),
        (
          recipe(
            title: 'Fiskgryta med räkor',
            ingredients: const [
              '400 g torskfilé',
              '200 g räkor',
              '5 dl fiskbuljong',
              '2 dl vispgrädde',
            ],
            instructions: const ['Häll på buljong och grädde och koka upp.'],
          ),
          'nötter',
        ),
        (
          recipe(
            title: 'Korvgryta',
            ingredients: const ['400 g falukorv', '1 gul lök', '2 dl grädde'],
            instructions: const ['Skär korven i strimlor och stek med löken.'],
          ),
          'gluten',
        ),
      ]) {
        final tags = await tagger.generateTags(rec);
        expect(tags, isNotNull, reason: rec.title);
        expect(
          tags!.allergenStatus[freeAllergen],
          TriState.free,
          reason: '${rec.title} ($freeAllergen)',
        );
        expect(
          AllergenConfig.euAllergens
              .where((a) => tags.allergenStatus[a.key] == TriState.free)
              .isNotEmpty,
          isTrue,
          reason: rec.title,
        );
      }
    });
  });
}
