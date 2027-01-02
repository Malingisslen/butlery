/// Serving tips and what a step calls optional hold back no "free from", and
/// food put on the dish, in it or under it does (Malin 2027-01-01 and
/// 2027-01-02). Through the app's own tagger over the committed registry.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/page_lines/counted_step_text.dart';
import 'package:butlery/services/import/page_lines/left_out_food.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'registry_allergens.dart';

const _rows = ['500 g potatis', '1 gul lök', '1 krm salt'];

const _tips = [
  'Servera med ostpaj.',
  'Servera med ett gott bröd.',
  'Serveras gärna med pasta och en sallad.',
  'Servera soppan med smör och bröd.',
  'Servera till stekt fisk.',
  'Servera med riven ost.',
  'Servera med en klick crème fraiche.',
  'Servera med pitabröd och tzatziki.',
  'Servera burgarna med hamburgerbröd, ost och dressing.',
  'Serveras gärna med rostade mandelflarn.',
  'Servera med vispad grädde eller glass.',
  'Servera i djupa tallrikar med bröd.',
  'Servera genast med bröd och ost.',
  'Servera med t.ex. bröd och ost.',
  'Servera med bröd och toppa med persilja.',
  'Servera med bröd, rör ner persiljan.',
  'Servera till 4 personer med bröd.',
  'Servera bröd till.',
  'Serveras med fördel med rostat bröd.',
  'Smaka av med salt och servera med bröd.',
  'Bryn löken, sänk värmen och servera med kokt pasta.',
  'Servera gärna med bröd om du vill.',
  'Servera med pasta (valfritt).',
  'Ris med mandelflarn är gott till.',
  'Passar till lax eller räkor.',
  'Passar bra till grillad fisk.',
  'Passar utmärkt tillsammans med nybakat bröd.',
  'Nybakat bröd passar bra till.',
  'Ostpaj är gott till.',
  'Jättegott till fisk.',
  'Tillbehör: bröd och smör',
  'Ett bra tillbehör är scones.',
  'Serveringsförslag: pasta med pesto',
  'Serve with crusty bread.',
  'Serve the soup with garlic bread and butter.',
  'Serve with grated parmesan.',
  'Serve with a dollop of sour cream.',
  'Serve with rice and almond flakes.',
  'Rice with almond flakes goes well with it.',
  'Serve alongside toasted bread.',
  'Serve with your favourite bread.',
  'Servera med en skiva bröd med ost.',
  'Serve bread on the side.',
  'Serve in bowls with crusty bread.',
  'Goes well with fish.',
  'Pairs well with pasta.',
  'Serveringstips: en klick yoghurt och rostade nötter vid sidan om.',
  'Serving tip: smoked trout.',
  'Ät den med knäckebröd och ost.',
  'Vi äter den alltid med pasta.',
  'Njut av den med ett gott bröd.',
  'Best enjoyed with sourdough bread.',
  'Den är god med knäckebröd till.',
  'Delicious with garlic bread.',
  'Lovely with oven-baked salmon.',
  'Perfekt som tillbehör till lax.',
  'Great as a side dish to grilled fish.',
  'Till maten serveras bröd och smör.',
  'Bröd passar bra att servera till.',
  'Bread and butter are great to serve with this.',
  'Works well with noodles.',
  'Accompany with buttered bread.',
  'A slice of cheddar on the side makes it complete.',
  'Serve with vanilla ice cream.',
];

const _optional = [
  'Toppa med parmesan om du vill.',
  'Toppa med parmesan, om så önskas.',
  'Toppa gärna med riven ost.',
  'Toppa gärna soppan med riven ost och rostade nötter.',
  'Toppa gärna med parmesan före servering.',
  'Strö över hackade nötter (valfritt).',
  'Strö gärna över nötter.',
  'Tillsätt gärna lite mjölk.',
  'Ringla gärna över crème de balsamico.',
  'Rör ner grädde om du vill.',
  'Toppa med 1 dl riven ost om du vill.',
  'Valfritt: toppa med ost.',
  'Om du vill kan du toppa med parmesan.',
  'Servera gärna med parmesan på toppen.',
  'Top with parmesan, optional.',
  'Top with walnuts if you like.',
  'Optional: sprinkle with parmesan.',
  'Garnish with walnuts if desired.',
];

/// Put on the dish, into it or under it, or not plainly one of the above.
final _counted = [
  // Put on by the same sentence, whatever order its words are in.
  'Servera med nötter och sedan strö dem över.',
  'Servera med nötter och sen strö över.',
  'Servera med parmesan och därefter riv den över.',
  'Serve with walnuts and then scatter them over.',
  'Servera med nötter, sedan strö över.',
  'Servera med nötter, strö över och persilja.',
  'Servera med nötter och strö över med persilja.',
  'Servera med nötter och blanda med persilja.',
  'Servera med nötter och sedan blanda ner.',
  'Servera med parmesan, finriven, över.',
  'Garnera och servera med nötter.',
  // Participles that say it is put on or in.
  'Servera överstrött med nötter.',
  'Servera överöst med parmesan.',
  'Servera med nötter nedblandade.',
  'Servera med nötter uppblandade.',
  'Servera med grädde ivispad.',
  'Serve strewn with walnuts.',
  'Servera beströdd med mandel.',
  'Servera insmord med smör.',
  'Servera täckt med ost.',
  'Serveras dold under ost.',
  'Serve smothered with cheese.',
  'Serve with cheese melted over.',
  'Servera med ägg, hackat och utspritt.',
  'Servera med mandel: strö den över.',
  'Servera med mandel, som topping.',
  'Serve with cream, then pour it in slowly.',
  'Passar bra med smör i degen.',
  'Mandel är gott till och ovanpå.',
  'Till soppan serveras ost, riven över.',
  'Cheese on the side or stirred in.',
  // "Gärna" about how much.
  for (final much in ['rikligt', 'generöst', 'extra mycket', 'ordentligt'])
    'Toppa gärna $much med nötter.',
  'Avsluta gärna rikligt med parmesan.',
  'Garnera gärna rikligt med nötter.',
  'Strö gärna rikligt med nötter över.',
  'Tillsätt gärna mjölk, lite i taget.',
  'Toppa gärna frikostigt med ost.',
  'Toppa gärna med ost i ett tjockt lager.',
  'Om du vill, toppa med nötter, massor.',
  'Toppa med mandel om du vill, annars med hasselnötter.',
  'Toppa med hackade hasselnötter.',
  // Optional words beside food the dish already has some of, or has spoken of.
  'Toppa gärna med extra ost.',
  'Toppa gärna med nötterna.',
  'Toppa med parmesanen om du vill.',
  'Strö över riven ost.',
  'Ringla över smält smör.',
  'Rör ner grädden.',
  'Tillsätt grädden.',
  'Garnera med räkor.',
  'Servera med riven parmesan på toppen.',
  'Servera med bröd och parmesan på toppen.',
  'Servera med parmesan över.',
  'Servera med parmesan strödd över.',
  'Servera genast, toppad med nötter.',
  'Servera soppan toppad med nötter.',
  'Servera blandad med pesto.',
  'Servera med nötter till garnering.',
  'Servera med grädde i soppan.',
  'Servera med ost som du river över.',
  'Servera med parmesan och strö den över pastan.',
  'Servera med parmesan. Strö över.',
  'Servera med bröd och toppa med ost.',
  'Servera med bröd, rör ner grädden.',
  'Servera i skålar och avsluta med grädde.',
  'Servera med 1 dl grädde.',
  'Servera med nötterna.',
  'Servera med den rivna osten.',
  'Servera med ost- och skinksalladen.',
  'Servera pastan med lax.',
  'Servera smörstekt fisk.',
  'Servera med en sås gjord på grädde och ost.',
  'Servera med sås: blanda yoghurt och vitlök.',
  'Serve with the walnuts.',
  'Serve with parmesan on top.',
  'Serve topped with walnuts.',
  'Serve drizzled with butter.',
  // What it is served in or on.
  'Servera i pitabröd.',
  'Servera i pitabröd med tzatziki.',
  'Servera på rostat bröd.',
  'Servera gärna på rostat bröd.',
  'Servera i hamburgerbröd med ost och dressing.',
  'Servera mellan två brödskivor.',
  'Servera på nudlar.',
  'Servera över pasta.',
  'Lägg upp på tortillabröd.',
  'Serve in pita bread.',
  'Serve on toast.',
  'Serve in tortillas.',
  'Serve over rice noodles and egg noodles.',
  // A verb no list knows puts in what follows it.
  'Servera med bröd och bryt i fetaost.',
  'Servera med ris och hyvla parmesan.',
  'Servera med ris och skiva mozzarella.',
  'Servera med ris, smält smör och salta.',
  'Serve with rice and slice cheese.',
  'Servera med ris och karva ner parmesan.',
  'Servera med ris, cashewnötter rör du ner sist.',
  'Servera först när du rört ner jordnötssmör.',
  'Servera först när du rört ner jordnötssmör med salt.',
  'Rör ner mandel, det är gott till.',
  'Servera med ris\nRör ner mandel',
  // "Gärna" and "om du vill" about how, how much or something else.
  'Toppa med nötter, gärna rostade.',
  'Vänd ner mandeln, gärna precis före servering.',
  'Strö över mandel, grovhackad om du vill.',
  'Rör ner jordnötssmöret, mer om du vill.',
  'Häll i grädden, extra mycket om du vill ha den tunnare.',
  'Toppa med mandel som du rostat om du vill.',
  'Om du vill rosta mandeln först, gör det. Strö över.',
  'Om du vill, toppa med persilja, rör ner grädden och servera.',
  'Tillsätt sojan (valfri mängd).',
  'Season with soy sauce to taste.',
  'Season with soy sauce as you like.',
  'Rör ner osten, gärna i omgångar.',
  'Rör gärna ner osten lite i taget.',
  'Tillsätt vätska, gärna mjölk.',
  'Toppa med nötter och persilja om du vill.',
  'Toppa med smör eller ost om du vill.',
  'Om du vill ha det krämigare, rör ner grädde.',
  'Stek gärna i smör.',
  'Stek löken i smör om du vill.',
  'Byt grädden mot mjölk om du vill.',
  'Rör ner grädde och toppa gärna med persilja.',
  'Toppa med ost och salta om du vill.',
  // Eaten, good or served with, and still on the dish or in it.
  'Ät med nötter strödda över.',
  'Ät pastan med ost.',
  'Njut av den med grädde i.',
  'Enjoy topped with walnuts.',
  'God med nötter på toppen.',
  'Delicious with walnuts on top.',
  'Den blir extra god med lite smör.',
  'Såsen blir godare med grädde.',
  'It tastes better with butter.',
  'Till såsen används smör.',
  'Till degen passar vetemjöl bäst.',
  'Lägg osten vid sidan om.',
  'Accompany with the walnuts.',
  'Works with butter instead.',
  'Scatter the croutons on top!',
  'Strö skorpor över.',
  // Baked food that is no dish to the lists.
  'Toppa med krossade digestivekex.',
  'Bred på rån.',
  'Lägg i strutar.',
];

/// The dish of the recipe itself, where a sentence speaks of it.
String _titleOf(String text) => text.contains('soppan')
    ? 'Soppa'
    : text.contains('soup')
    ? 'Soup'
    : text.contains('burgarna')
    ? 'Grillade burgare'
    : 'Mormors bästa';

void main() {
  late AllergenReader read;
  late TaggingService tagger;

  setUpAll(() async {
    final registry = await registryAllergens();
    read = registry.allergensOf;
    tagger = registry.tagger;
  });

  Future<bool> doubt(
    List<String> texts, {
    List<String> rows = _rows,
    String title = 'Mormors bästa',
  }) => LeftOutFood(read, title: title).mentionsLeaveDoubt(texts, rows);

  for (final text in _tips) {
    test(
      'tip: $text',
      () async => expect(await doubt([text], title: _titleOf(text)), isFalse),
    );
  }

  for (final text in _optional) {
    test(
      'optional: $text',
      () async => expect(await doubt([text], title: _titleOf(text)), isFalse),
    );
  }

  for (final text in _counted) {
    test(
      'counts: $text',
      () async => expect(await doubt([text], title: _titleOf(text)), isTrue),
    );
  }

  test('a tip counts when the next sentence or step puts it on', () async {
    for (final after in const [
      'Strö sedan över.',
      'Strö generöst över.',
      'Strö rikligt över.',
      'Strö ett tjockt lager över.',
      'Riv sedan över.',
      'Häll försiktigt över.',
      'Rör försiktigt ner.',
      'Scatter generously over.',
      'Sedan strör du över dem.',
      'Fördela jämnt över grytan.',
      'Dessa strös över.',
      'De ska strös över grytan.',
      'Alltihop strös över.',
      'These go on top.',
      'Hacka dem. Strö över.',
      'Hacka fint.',
      'Skär i tunna skivor.',
      'Späd vid behov.',
      'Låt dem smälta.',
      'Spara lite till att strö på.',
      'Allra sist hamnar de ovanpå.',
      // Other food named in the same sentence.
      'Riv den över och toppa med basilika.',
      'Riv över och dekorera med basilika.',
      'Strö dem över tillsammans med persilja.',
      'Strö över tillsammans med persilja.',
      'Strö över dem och lite persilja.',
      'Hacka dem, blanda med persilja och strö över.',
      'Rör ner dem tillsammans med spenaten.',
      'Riv lite över varje portion och ringla över olivolja.',
      'Häll den över och strö på kanel.',
      'Smula det över och avsluta med gräslök.',
      'Grate it over and add basil.',
      'Scatter them over with the parsley.',
      'Strö över och garnera med persilja.',
      'Strö persiljan och dem över.',
      'Strö dem över salladen och persiljan.',
      'Blanda med persilja.',
      'Divide among the plates and drizzle with olive oil.',
      'Lägg några på varje tallrik bredvid löken.',
      'Toppa med persilja och strö över.',
      'Press them gently onto the surface.',
    ]) {
      for (final tip in const ['Servera med nötter.', 'Serve with walnuts.']) {
        expect(await doubt(['$tip $after']), isTrue, reason: '$tip $after');
        expect(await doubt([tip, after]), isTrue, reason: '$tip | $after');
      }
    }
    for (final after in const [
      'Strö över persilja.',
      'Strö persilja över.',
      'Toppa med persilja och ringla över olivolja.',
      'Garnera med persilja och servera.',
      'Krydda med salt och peppar.',
      'Koka löken i 10 minuter under tiden.',
      'Förvara resten i kylen.',
      'Skär potatisen i mindre bitar.',
      'Smaklig måltid!',
      'Rör ner löken.',
    ]) {
      expect(
        await doubt(['Servera med nötter. $after']),
        isFalse,
        reason: after,
      );
    }
  });

  test('a tip holds when the next step puts it on', () async {
    expect(await doubt(['Servera med nötter.', 'Strö över.']), isTrue);
    expect(
      await doubt(['Strö över.', 'Servera med nötter.', 'Strö över.']),
      isTrue,
    );
    expect(await doubt(['Servera med nötter.', 'Salta.']), isFalse);
  });

  test('the recipe named in its title is served with a tip', () async {
    for (final (title, text) in const [
      ('Rabarberpaj', 'Servera rabarberpajen med vaniljsås.'),
      ('Rhubarb pie', 'Serve the rhubarb pie with custard.'),
      ('Linssoppa', 'Soppan är extra god med knäckebröd till.'),
    ]) {
      expect(await doubt([title, text], title: title), isFalse, reason: text);
    }
  });

  test('the title is read whole', () async {
    for (final title in ['Lax serverad med nötter', 'Gryta med muffins']) {
      expect(await doubt([title], title: title), isTrue, reason: title);
    }
  });

  test('the last step is not read on into the first of a second telling', () {
    List<String> counted(List<String> texts) =>
        CountedStepText.of(texts, title: 'Gryta');
    const steps = ['Strö över.', 'Servera med nötter.'];
    expect(
      counted([...steps, CountedStepText.again, ...steps]).last,
      'Servera med  – .',
    );
    expect(
      counted([...steps, CountedStepText.again, ...steps])[1],
      'Servera med  – .',
    );
    expect(counted([...steps, ...steps])[1], 'Servera med nötter.');
  });

  test('only the food that is a tip or optional is taken out', () {
    expect(
      CountedStepText.without(
        'Servera med nötter. Skär kycklingen i mindre bitar.',
      ),
      'Servera med  – . Skär kycklingen i mindre bitar.',
    );
    expect(
      CountedStepText.without('Servera med bröd och toppa med ost.'),
      'Servera med  –  och toppa med ost.',
    );
    expect(
      CountedStepText.without('Toppa med nötter, och ost om du vill.'),
      'Toppa med nötter, och  –  om du vill.',
    );
  });

  test('a saved recipe: a tip, food put on, and a row', () async {
    Future<TriState> milk(String step, [List<String> more = const []]) async {
      final tags = await tagger.readTags(
        Recipe.personal(
          title: 'Rotmos',
          description: '',
          mealType: 'Middag',
          ingredients: [..._rows, ...more],
          instructions: [step],
        ),
      );
      return tags!.getAllergenStatus('mjölk');
    }

    for (final tip in ['Servera med ost.', 'Toppa med ost om du vill.']) {
      expect(await milk(tip), TriState.free, reason: tip);
      expect(await milk(tip, ['100 g ost']), TriState.contains, reason: tip);
    }
    expect(await milk('Toppa med ost.'), TriState.unknown);
    expect(await milk('Servera på ostpaj.'), TriState.unknown);
  });
}
