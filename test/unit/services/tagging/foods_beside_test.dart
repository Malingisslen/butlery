/// BUT-2483: a row that names more than the food it is read as ("räk ost",
/// "ris med räkor") is never free of what it names. Run over the committed
/// registry snapshot, the real lookup and the real tagger.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/foods_beside.dart';
import 'package:butlery/services/tagging/ingredient_line_parts.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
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

  Future<TagResult> tagged(String row) async =>
      TagGenerator(firebaseConfig: null).generate(
        ingredients: await lookup.lookupFromRaw([row]),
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

  group('a food the row names is contained', () {
    for (final (row, allergen) in [
      ('räk risotto', 'skaldjur'),
      ('räk-risotto', 'skaldjur'),
      ('RÄK RISOTTO', 'skaldjur'),
      ('200 g räk ost', 'skaldjur'),
      ('räk chips', 'skaldjur'),
      ('räk curry', 'skaldjur'),
      ('kräft sallad', 'skaldjur'),
      ('krabb röra', 'skaldjur'),
      ('mussel soppa', 'skaldjur'),
      ('skaldjurs fond', 'skaldjur'),
      ('jordnöts smör', 'jordnötter'),
      ('valnöts bröd', 'trädnötter'),
      ('hasselnöts mjöl', 'trädnötter'),
      ('grädd sås', 'mjölk'),
      ('senaps sås', 'senap'),
      ('räk- och krabbröra', 'skaldjur'),
      ('2 dl ris med räkor', 'skaldjur'),
      ('sallad med räkor', 'skaldjur'),
      ('sallad med räk sallad', 'skaldjur'),
      ('potatis med räkor', 'skaldjur'),
      ('sallad med ägg', 'ägg'),
      ('sallad med kräftor', 'skaldjur'),
      ('ris med lök, räkor och ägg', 'skaldjur'),
      ('ris eller potatis med räkor', 'skaldjur'),
      ('4 hamburgerbröd med sesam', 'sesam'),
      ('1 dl choklad med nötter', 'trädnötter'),
      ('pasta med ostsås', 'mjölk'),
      ('1 cup rice with shrimp', 'skaldjur'),
      ('kyckling i gräddsås', 'mjölk'),
      ('räkor i dillsås', 'mjölk'),
      ('kex på ost', 'mjölk'),
      ('torsk i äggsås', 'ägg'),
      ('kyckling i jordnötssås', 'jordnötter'),
      ('lax i smördeg', 'gluten'),
      ('fisk i ströbröd', 'gluten'),
      ('färs på nöt', 'nötkött'),
      ('soppa på räkor', 'skaldjur'),
      ('räkfylld avokado', 'skaldjur'),
      ('ostfyllda champinjoner', 'mjölk'),
      ('gräddstuvad spenat', 'mjölk'),
      ('smörstekt svamp', 'mjölk'),
      ('svamp, smörstekt i panna', 'mjölk'),
      ('avokado, räkfylld med ost', 'skaldjur'),
      ('äggpenslad smördeg', 'ägg'),
      ('ostgratinerad potatis', 'mjölk'),
      ('jordnötspanerad kyckling', 'jordnötter'),
      ('smördegsinbakad lax', 'gluten'),
      // Joined, these are a paste of shrimps, a stock and a peanut butter.
      ('räk pasta', 'gluten'),
      ('räk-pasta', 'gluten'),
      ('räk pasta', 'skaldjur'),
      ('skaldjurs fond', 'kött'),
      ('jordnöts smör', 'mjölk'),
      ('taco med shells', 'gluten'),
      ('gris med svål', 'fläsk'),
      ('torkade aprikoser med kärnor', 'sulfiter'),
      ('korinter med kärnor', 'sulfiter'),
      ('nudlar, mjölkkokta', 'mjölk'),
      ('majs, smörpenslad', 'mjölk'),
      ('gräddtoppad frukt', 'mjölk'),
      ('majs, smörfriterad', 'mjölk'),
      ('hasselnöts kräm', 'mjölk'),
      ('mussel chips', 'blötdjur'),
    ]) {
      test('"$row"', () async {
        expect((await tagged(row)).allergenStatus[allergen], TriState.contains);
      });
    }
  });

  group('a row that names what the app cannot read is free of nothing', () {
    for (final row in [
      'räkrisotto',
      'skaldjurs risotto',
      'räkcurry',
      'räkchips',
      'krämig risotto',
      'chips med räksmak',
      'chips med smak av lök',
      'ris med räksallad',
      'paprika med fyllning',
      'lax med röra',
      // The parser keeps what stands after "med" and drops the dish.
      'nudelwok med räkor',
      'soppa med räkor',
      'noodles with shrimp',
      'soppa på räkor',
      // The lookup found the water alone.
      '1 burk artiskockor i vatten',
      'ris med zhoug',
      'bönor i zhoug',
      'ris på zhoug',
      'ris med räkor och zhoug',
      'kyckling i zhougsås',
      'kyckling i röd curry',
      'räkor i chilimajonnäs',
      'räkfylld avokado',
      'gräddstuvad spenat',
      'stuvad spenat',
      'fyllda paprikor',
      'zhougfylld paprika',
      'panerad torsk',
      'risotto',
      '300 g risotto, kallt',
      'räk pasta',
      'senaps frön',
      'paprikor, fyllda',
      'ris med lök, räksallad',
      'chips med lök, hallonsmak',
      'knäckebröd med kärnor',
      'Knäckebröd MED KÄRNOR',
      'kex med kärnor',
      'kex i bitar med kärnor',
      'pasta med kärnor',
      'surdegsbröd med kärnor',
      'granola med kärnor',
      'granola med eller utan kärnor',
      'choklad med kärna',
      'aprikosbröd med kärnor',
      'bröd med oliver med kärnor',
      'kex med skal',
      'pasta med blad',
      'bröd med ben',
      'bröd med fett',
      'knäckebröd, med kärnor',
      'yoghurt med bitar',
      'glass med kulor',
      'chips med smak',
      'till servering: ris med zhoug',
      'smör till servering med zhoug',
      'gratinerad blomkål',
      'paprika, panerad',
      'inbakad lax',
      'inlindad sparris',
      'zhougmarinerad kyckling',
      'zhougglaserad lax',
      'zhougsmaksatt olja',
      'lax med skinn zorb',
      'oliver med kärnor zorb',
      'yoghurt med mild smak av vanilj',
    ]) {
      test('"$row"', () async {
        final result = await tagged(row);
        expect(result.coverage, lessThan(1));
        expect(result.allergenStatus.values, isNot(contains(TriState.free)));
      });
    }
  });

  group('a row that only says more about its food stays known', () {
    for (final row in [
      'lax med skinn och ben',
      'lax med krispigt skinn',
      '300 g fiskfilé med eller utan skinn',
      '500 g kycklinglår med ben',
      '1 burk oliver med kärnor',
      '2 potatisar med skal',
      '2 dl yoghurt med 10% fett',
      '3 dl mjölk med 0,5 % fett',
      '400 g krossade tomater med basilika',
      'tomater med basilika',
      '1 msk smör med en nypa salt',
      '1 purjolök med det gröna',
      '1 lök, skivad med mandolin',
      'rikligt med dill',
      'servera med ris',
      'garnera med persilja',
      '200 g räkor',
      'räkor med skal',
      'gräddfil',
      'gräddglass',
      'jordnötsolja',
      'laxbitar med skinn, 600 g',
      'oliver i burk med kärnor',
      'kyckling med skinnet kvar',
      'räkor i skal',
      '4 morötter med blast',
      '1 knippe dill med blommor',
      '1 burk kikärtor med spad',
      'olivolja med mild smak',
      'ost, mild i smaken',
      'lax med citron i skivor',
      'yoghurt med citron skivor',
      'potatis skuren med kniv',
      'Servera med ris',
      '1 påse risottoris',
      'lite sallad',
      'mixad sallad',
      'babyleaf sallad',
      'baby leaf sallad',
      'lollo rosso sallad',
      'knaprig sallad',
      'sköljd sallad',
      '1 burk tonfisk i vatten',
      '1 burk tonfisk i olja',
      '400 g falukorv i bitar',
      '200 g bacon i tärningar',
      '1 gurka i tunna skivor',
      '200 g kikärtor på burk',
      'kikärtor på glas',
      'tomater på kvist',
      'majs på kolv',
      '100 g smör i rumstemperatur',
      '1 burk kräftstjärtar i lag',
      '500 g räkor i lake',
      '1 burk ananas i egen juice',
      '1 mango i mindre bitar',
      'smör att steka i',
      '2 msk smör i pannan',
      '4 äggvitor i en ren bunke',
      '1 kyckling på ca 1,5 kg',
      'ägg från höns på Österlen',
      '1 äpple med syrlig smak',
      '500 g vindruvor på klase',
      '2 dl ris med garam masala',
      'pytt i panna',
      'chipotle i adobo',
      'hårdkokta ägg',
      'helstekt kyckling',
      'ugnsbakad potatis',
      'saltkokt potatis',
      'stuvade makaroner',
      'risotto ris',
      '3 dl ris till risotto',
      'marinerad i olja',
      'fylld med ris',
      'ris med curry',
      'ris med lök, finfördelad',
    ]) {
      test('"$row"', () async {
        final result = await tagged(row);
        expect(result.coverage, 1);
        expect(result.allergenStatus['sesam'], TriState.free);
      });
    }

    test('and a salmon with its skin on holds no meat', () async {
      for (final row in ['lax med skinn', '1 fiskfilé med krispigt skinn']) {
        expect(
          (await tagged(row)).allergenStatus['kött'],
          TriState.free,
          reason: row,
        );
      }
    });
  });

  test('a word nobody can read adds no food of its own', () async {
    // The lookup finds "bitar" in a food made of egg, "blad" in beef.
    final yoghurt = (await tagged('yoghurt med bitar')).allergenStatus;
    expect(yoghurt['ägg'], isNot(TriState.contains));
    final pasta = (await tagged('pasta med blad')).allergenStatus;
    expect(pasta['kött'], isNot(TriState.contains));
  });

  test('a row that starts with a capital says what to do all the same', () {
    bool isKnown(String name) => name == 'ris' || name == 'pytt i panna';
    expect(FoodsBeside.beforeLink('Servera med ris', isKnown), isNull);
    expect(FoodsBeside.beforeLink('Pytt i panna', isKnown), isNull);
    expect(FoodsBeside.beforeLink('Nudelwok med ris', isKnown), 'Nudelwok');
  });

  test('"med" is read also when the row says what the food is for', () {
    List<String> texts(String row) => [
      for (final aside in FoodsBeside.asides(row)) aside.text.trim(),
    ];
    expect(texts('till servering: ris med zhoug'), ['zhoug']);
    expect(texts('smör att steka i pannan'), isEmpty);
    expect(texts('oliver med kärnor'), ['']);
    expect(texts('kex med kärnor'), ['kärnor']);
  });

  test('a name of several words is read whole, a dish once', () {
    List<String> unread(String row) => [
      for (final aside in FoodsBeside.asides(row))
        for (final p in FoodsBeside.unreadIn(
          aside.text,
          aside,
          isRead: (_) => false,
          isKnown: (name) => name == 'chipotle i adobo',
        ))
          p.normalized,
    ];
    expect(unread('chipotle i adobo'), isEmpty);
    expect(unread('kyckling i adobo'), ['adobo']);
    expect(unread('lax med röra'), ['röra']);
    expect(unread('yoghurt med bitar'), ['tillbehör']);
  });

  test('what a food was made with is read out of the word for it', () {
    List<String> made(String row) => [
      for (final p in FoodsBeside.preparedWith(row, {'smör'}.contains))
        p.normalized,
    ];
    expect(made('smörstekt svamp'), ['smör']);
    expect(made('zhougbakad lax'), ['zhougbakad']);
    expect(made('smörfylld lax'), ['smör', 'smörfylld']);
  });

  test('two words written apart name both and the two as one', () {
    const known = {'räkpasta', 'pasta', 'räka', 'korinter', 'fläsksvål'};
    List<String> named(String row) => [
      for (final p in FoodsBeside.namedApart(
        row,
        isRead: (w) => known.contains(w) || w == 'svål',
        isKnown: known.contains,
      ))
        p.normalized,
    ];
    expect(named('Räk pasta'), ['räka', 'räkpasta', 'pasta']);
    expect(named('räk gegga'), ['räka']);
    expect(named('korinter med kärnor'), ['korinter']);
    expect(named('kex med kärnor'), isEmpty);
    expect(named('gris med svål'), ['svål']);
    expect(FoodsBeside.plain('Oliver med kärnor, 200 g'), 'Oliver, 200 g');
    expect(FoodsBeside.plain('Bröd MED oliver med kärnor'), contains('kärnor'));
  });

  test('a jar of prawns in brine holds no fish', () async {
    // "Lake" is a fish as well.
    final status = (await tagged('500 g räkor i lake')).allergenStatus;
    expect(status['fisk'], TriState.free);
  });

  test('egg in mayonnaise is read with the mayonnaise', () async {
    final result = await tagged('ägg i majonnäs');
    expect(result.allergenStatus['senap'], TriState.contains);
  });

  test('a line where "med" adds a food is no choice', () {
    const known = {'ris', 'potatis', 'räkor', 'räka'};
    ({int names, bool choice}) read(String row) {
      final line = IngredientLineParts.read(row, additionalKnown: known);
      return (names: line.names.length, choice: line.choice != null);
    }

    expect(read('ris eller potatis').choice, isTrue);
    expect(read('ris eller potatis med räkor').choice, isFalse);
  });

  test('a word for how a food is prepared is no food', () {
    expect(FoodsBeside.saysNoFood('marinerad'), isTrue);
    expect(FoodsBeside.saysNoFood('tillbehör'), isTrue);
    expect(FoodsBeside.saysNoFood('kyckling'), isFalse);
    expect(FoodsBeside.saysNoFood('marinerad kyckling'), isFalse);
  });
}
