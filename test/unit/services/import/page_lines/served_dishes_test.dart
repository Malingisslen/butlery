/// A dish named beside the recipe's own holds back "free from"
/// (BUT-2812). Through the app's own tagger over the committed ingredient
/// registry.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/page_lines/left_out_food.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'registry_allergens.dart';

const _stew = ['500 g potatis', '1 gul lök', '1 krm salt'];

/// Rows with gluten: that the dish has gluten is then no news, and its milk
/// and egg still are.
const _flour = ['3 dl vetemjöl', '1 dl socker', '1 krm salt'];

const _beside = [
  'Smula kakor över.',
  'Toppa med smulad kaka.',
  'Köp en färdig paj.',
  'Servera till pizzan.',
  'Gott på mackan.',
  'Bred på scones.',
  'Lägg i en paj.',
  'Blanda ner söndersmulade kakor.',
  'Passar som fyllning i en paj.',
  'Lovely on toast.',
  'Spoon over waffles.',
  'Use as a filling for pies.',
  'Serve with the cake.',
  'Crumble cookies over the top.',
  'Top with crushed biscuits.',
  // A count says nothing of whose they are.
  'Servera 2 scones.',
  '1 bit paj.',
  'En bit paj och lök.',
  'Ät 2 kakor.',
  'Toppa med 3 smulade kakor.',
  'Smula 4 kakor över.',
  'Serve 2 slices of pie.',
  'A slice of cake and coffee.',
  'Crumble 4 cookies over.',
  'Add 2 muffins.',
  // What a verb makes ends where the sentence goes on.
  'Gör en sallad och servera paj.',
  'Gör en sallad, bjud på paj.',
  'Stek löken och lägg på pizza.',
  'Grädda i 10 minuter och servera scones.',
  'Baka potatisen och servera pajen.',
  'Make a salad and serve pie.',
  'Bake the potatoes and serve the pie.',
  'Fry the onion and add pizza.',
  // Put on or in one that the recipe does not make.
  'Klicka röran på mackor.',
  'Klicka röran på mackorna.',
  'Bred röran på mackor.',
  'Bred röran på mackorna.',
  'Lägg röran i pajer.',
  'Häll röran över pajen.',
  'Fördela röran på pizzorna.',
  'Dela röran mellan tacos.',
  'Rulla in röran i tacos.',
  'Divide the filling between tacos.',
  'Divide the filling between the tacos.',
  'Spread the mixture on sandwiches.',
  'Spoon it over the waffles.',
  'Scoop it onto muffins.',
  'Fill the pie shells.',
  'Gör 2 mackor.',
  'Servera mackorna genast.',
  'Kakorna smulas över.',
  'Varva med kakor i glasen.',
  'Mixa kakorna till smul och tryck ut i botten.',
  'Bred på rån.',
  'Lägg i strutar.',
  'Servera på våfflor.',
  'Servera i pajer.',
  // Bought.
  'Grädda en färdig pizza.',
  'Tina tårtan.',
  'Värm pajen.',
  'Grädda pizzan enligt förpackningen.',
  'Bake a frozen pizza.',
  'Räcker till 2 pizzor som du köper.',
  'Ett par scones till kaffet.',
  'Lägg 2 kakor i botten av varje glas.',
  'Fyll våfflorna med röran.',
  'Det blir godare med scones.',
  'Makes a great topping for pizza.',
  'Makes 2 cups, serve over cake.',
  'Put it between two waffles.',
  // Told of like the recipe, by a sentence about what to eat with it.
  'En paj passar bra här.',
  'En paj rundar av middagen.',
  'Pajen är ett bra tillbehör.',
  'Servera något gott, som en kaka.',
  'Avsluta med något sött som en kaka.',
  'Bjud gärna på en plåt med kakor.',
  'Ställ fram en plåt med kakor.',
  'Servera kakor på en plåt.',
  'A pie goes well here.',
  'A pizza rounds off the meal.',
  'The pizza is a great side.',
  'Serve something sweet, like a cake.',
  'Serve a tray of cookies.',
  'Serve cookies on a tray.',
  'Bring out a tray of muffins.',
  'Gästerna får en plåt med bullar.',
  'Kakan är en fin efterrätt.',
  'The cake is a good dessert.',
  'Bake potatoes alongside pizza.',
  'Baka potatisen bredvid pajen.',
  'Grädda potatis tillsammans med pizza.',
  'Roast and bake onions next to pizza.',
];

/// What the recipe is eaten with is no food in it (Malin 2027-01-01).
const _tips = [
  'En god paj vid sidan om.',
  'Forma till bollar och ät med kaka.',
  'Scones are good with it.',
  'Great with muffins.',
  'Ät den med mackor.',
  'A great side is a pizza.',
  'A great side is pizza.',
  'En kaka är ett gott tillbehör.',
  'Ett bra tillbehör är en paj.',
  'Ett bra tillbehör är scones.',
  'Goes well with pie.',
  'Jättegott till pizza!',
  'Ostpaj är gott till.',
  'Passar bra till smörgåsar.',
  'Roll it up and serve with muffins.',
  'Serve with 2 scones.',
  'Serve with cheese pie.',
  'Serve with pizza.',
  'Serve with warm scones.',
  'Servera gärna med kaka.',
  'Servera med 2 scones.',
  'Servera med 2 små pajer.',
  'Servera med blåbärspaj.',
  'Servera med en bit tårta.',
  'Servera med nybakade scones.',
  'Servera med ostkaka och sylt.',
  'Servera med ostpaj.',
  'Servera med pizza.',
  'Servera med sallad och paj.',
  'Servera med sallad, bröd och ostpaj',
  'Servera scones till.',
  'Serveras med muffins.',
  'Serveringsförslag: pizza',
  'Tillbehör: paj och sallad.',
];

const _noDish = [
  'Häll i en smord kakform.',
  'Ställ in ugnsformen med potatisen.',
  'Ställ pajformen i ugnen.',
  'Lägg på en het pizzasten.',
  'Lyft med en tårtspade.',
  'Grädda med kakformen täckt.',
  'Pour into a greased cake tin.',
  'Line with paper in a pie dish.',
  'Serve with a cake slicer.',
  'Bake on a pizza stone.',
  'Place on a cookie sheet.',
  'Grädda pajen i 30 minuter.',
  'Låt kakan svalna i formen.',
  'Forma till kakor.',
  'Rulla till bullar och låt jäsa.',
  'Räcker till 4 pizzor.',
  'Bake the cake for 30 minutes.',
  'Shape into buns.',
  'Makes 12 muffins.',
  'Det blir ca 20 små kakor.',
  'Ger 8 bullar.',
  'Makes about 12 small muffins.',
  'Forma smeten till små kakor.',
  'Dela den i 8 bullar.',
  'Divide the mixture into 8 buns.',
  'Den här kakan är saftig.',
  'Grädda i 10 minuter (kakan ska inte bli torr).',
  'Rundriv bullarna.',
  'Ställ plåten med kakor i ugnen.',
  'Lägg kakor på en plåt.',
  'Place cookies on a lined baking sheet.',
  'Let it cool in the cake pan.',
  'En saftig kaka som alla gillar.',
  'Det här är en saftig kaka.',
  'A moist cake that everyone likes.',
  'This is a moist cake.',
  "It's a moist cake.",
  'Den här kakan är en klassiker.',
  'Ställ in plåten med bullar.',
  'Sänk värmen när du sätter in plåten med bullar.',
  'Put the tray of muffins in the oven.',
  'Servera med kärlek.',
  'Skaka pannan försiktigt.',
  'Make two copies of the list.',
  'Cut it in eighths like a pizza.',
  'Skär den som en tårta.',
];

void main() {
  late AllergenReader read;
  late TaggingService tagger;

  setUpAll(() async {
    final registry = await registryAllergens();
    read = registry.allergensOf;
    tagger = registry.tagger;
  });

  Future<bool> doubt(
    List<String> texts,
    List<String> rows, {
    String title = 'Mormors bästa',
  }) => LeftOutFood(read, title: title).mentionsLeaveDoubt(texts, rows);

  test('a dish beside the recipe leaves doubt, whatever the rows', () async {
    for (final text in _beside) {
      expect(await doubt([text], _stew), isTrue, reason: text);
      expect(await doubt([text], _flour), isTrue, reason: text);
    }
  });

  test('a dish only eaten with the recipe leaves none', () async {
    for (final text in _tips) {
      expect(await doubt([text], _stew), isFalse, reason: text);
      expect(await doubt([text], _flour), isFalse, reason: text);
    }
  });

  test('a saved recipe reads free from nothing beside one', () async {
    Future<Set<TriState>> milkAndEgg(String step) async {
      final tags = await tagger.readTags(
        Recipe.personal(
          title: 'Rotmos',
          description: '',
          mealType: 'Middag',
          ingredients: _stew,
          instructions: [step],
        ),
      );
      return {
        tags!.getAllergenStatus('mjölk'),
        tags.getAllergenStatus('ägg'),
      };
    }

    expect(await milkAndEgg('Koka tills det är mjukt.'), {TriState.free});
    expect(await milkAndEgg('Servera med ostpaj.'), {TriState.free});
    expect(await milkAndEgg('Smula ostpaj över.'), {TriState.unknown});
    expect(await milkAndEgg('Spoon it over a pizza.'), {TriState.unknown});
  });

  test('a tool, the recipe itself and ordinary words leave none', () async {
    for (final text in _noDish) {
      expect(await doubt([text], _stew), isFalse, reason: text);
    }
  });

  test('a title names its own dish first and another after that', () async {
    for (final (title, rows, isDoubt) in const [
      ('Kyckling med ostpaj', _stew, true),
      ('Soppa och scones', _stew, true),
      ('Chicken with pizza', _stew, true),
      ('Gryta med muffins', _stew, true),
      ('Glass med cookies', _stew, true),
      ('Sallad med toast', _stew, true),
      ('Pizza', _stew, false),
      ('Glutenfri pizza', _stew, false),
      ('Morfars paj', _flour, false),
      ('Morfars paj: gammaldags lökpaj', _flour, false),
      ('Morfars lök, pizza', _flour, true),
      ('Potatis- och purjolökssoppa', _stew, false),
      ('Potatis och purjolökssoppa', _stew, true),
      // What its name says is in it has to be in a row.
      ('Ostpaj', _flour, true),
      ('Ostpaj', [..._flour, '200 g ost'], false),
    ]) {
      expect(await doubt([title], rows, title: title), isDoubt, reason: title);
    }
  });

  test('a dish a step makes is the recipe in every other step', () async {
    for (final texts in const [
      ['Grädda pajen i 30 minuter.', 'Servera pajen ljummen med lök.'],
      ['Grädda kakan.', 'Garnera med lök på kakan.', 'Strö salt över kakan.'],
      ['Forma till 12 bullar.', 'Lägg löken i bullarna.'],
      ['Mixa soppan slät.', 'Servera soppa i skålar.'],
      ['Bake the pie for 30 minutes.', 'Serve the pie warm.'],
      ['Let the cake cool.', 'Spread the onion on the cake.'],
    ]) {
      expect(await doubt(texts, _stew), isFalse, reason: '$texts');
      expect(
        await doubt([...texts, 'Smula scones över.'], _stew),
        isTrue,
        reason: '$texts',
      );
    }
  });

  test('the recipe serves its own dish, and not another of the kind', () async {
    expect(
      await doubt(
        ['Morfars paj', 'Servera paj med lök.'],
        _stew,
        title: 'Morfars paj',
      ),
      isFalse,
    );
    expect(
      await doubt(
        ['Pannkakor', 'Fluffiga frukostpannkakor.'],
        [..._flour, '6 dl mjölk', '3 ägg'],
        title: 'Pannkakor',
      ),
      isFalse,
    );
    expect(
      await doubt(
        ['Morfars lökkaka', 'Smula havrekakor över.'],
        _flour,
        title: 'Morfars lökkaka',
      ),
      isTrue,
    );
    expect(
      await doubt(
        ['Grädda kakorna.', 'Servera kakor och kaffe.'],
        _stew,
      ),
      isFalse,
    );
    expect(
      await doubt(
        ['Morfars paj', 'Smula ostpaj över.'],
        [..._flour, '200 g ost'],
        title: 'Morfars paj',
      ),
      isTrue,
    );
  });

  test('a bought dish is never the one the title names', () async {
    for (final text in const [
      'Servera med den köpta ostpajen.',
      'Servera med den köpta pajen.',
      'Servera med köpt paj.',
      'Servera med pajen du köpte.',
      'Serve with the store-bought pie.',
      'Serve with the pie you bought.',
    ]) {
      for (final title in const ['Lökpaj', 'Paj', 'Onion pie', 'Pie']) {
        expect(await doubt([title, text], _flour, title: title), isTrue);
      }
    }
    for (final (title, text) in const [
      ('Lökpaj', 'Servera pajen ljummen.'),
      ('Paj', 'Den färdiga pajen är gyllene.'),
      ('Paj', 'Lägg köpt deg i formen till pajen.'),
      ('Pie', 'Serve the pie warm.'),
    ]) {
      expect(await doubt([text], _flour, title: title), isFalse, reason: text);
    }
  });

  test('a dish with a row of its own is read there', () async {
    expect(
      await doubt(['Toppa med muffins.'], [..._stew, '4 muffins']),
      isFalse,
    );
  });
}
