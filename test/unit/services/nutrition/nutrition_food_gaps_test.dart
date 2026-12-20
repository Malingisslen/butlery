/// Foods and measures that real recipes use and the food list lacked. Grams
/// are worked out by hand from the list's weights.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

void main() {
  late NutritionCalculator calculator;
  setUpAll(() {
    calculator = NutritionCalculator(
      table: NutritionTable.fromJsonStrings(
        foodsJson: File('assets/data/livsmedel_naring.json').readAsStringSync(),
        matchingJson: File(
          'assets/data/naring_matchning.json',
        ).readAsStringSync(),
      ),
    );
  });

  String read(String raw) {
    final lines = calculator
        .calculate(
          ingredients: [RecipeIngredient(name: '', raw: raw)],
          portions: 4,
        )
        .lines;
    return [
      for (final l in lines) '${l.status.name} ${l.food?.name} ${l.grams}',
    ].join(' | ');
  }

  const cases = <String, String>{
    '10 cm purjolök': 'counted Purjolök 50.0',
    '0,5 kruka färsk körvel': 'counted Persilja blad 12.5',
    '2 msk taco kryddmix': 'counted Kryddblandning taco 13.5',
    'bröd': 'estimated Bröd vitt fibrer 3,5% 140.0',
    '3 cm ingefära': 'counted Ingefära färsk 15.0',
    '5 cm gurka': 'counted Gurka 50.0',
    '420 g 5-minuterssill': 'counted Sill matjessill konserv. 420.0',
    '2 pizzadegar': 'counted Pizzadeg tillagad hemlagad 800.0',
    '2 dl Arla Köket® Smetana': 'counted Vispgrädde fett 40% 200.0',
    '1 förp Felix Klassiska Rösti':
        'counted Schweizisk potatiskaka rösti värmd frysvara 750.0',
    '9 soltorkade tomater': 'counted Tomat torkad m. olja avrunnen 54.0',
    '4 dl avorioris (eller annat lämpligt risottoris)':
        'counted Ris grötris rundkornigt okokt 340.0',
    '600 g risotto, kallt': 'counted Risotto m. kyckling spenat 600.0',
    '4 dl Felix risgröt': 'counted Risgrynsgröt 420.0',
    '1 tärning grönsaksbuljong':
        'counted Grönsaksbuljong pasta el. pulver storhushåll 10.0',
    '2 tärningar köttbuljong': 'counted Köttbuljong pulver tärning 20.0',
    '1 tärning kycklingbuljong':
        'counted Hönsbuljong pasta el. pulver storhushåll 10.0',
    '2 tärningar svampbuljong':
        'counted Grönsaksbuljong pasta el. pulver storhushåll 20.0',
    '2 dl syrad grädde': 'counted Crème fraiche fett 32% 200.0',
    '2 dl lätt syrad grädde': 'counted Crème fraiche lätt fett 13% 200.0',
    '1 laxsida': 'noAmount Lax odlad Norge fjordlax rå null',
    '1 laxsida (ca 800 g)': 'counted Lax odlad Norge fjordlax rå 800.0',
    '0,5 förp körsbärstomat': 'counted Tomat körsbärstomat röd 125.0',
    '1 knippe rädisor': 'counted Rädisa 150.0',
    '1 dl haricots verts': 'counted Gröna bönor 45.0',
    '200 g blandad grönsallad': 'counted Huvudsallat 200.0',
    '1 burk hela konserverade tomater':
        'counted Tomat hel konserv. m. lag 400.0',
    '1 förp färdigkokta svarta bönor (à 380 g)':
        'counted Svarta bönor konserv. u. lag 380.0',
    '1 msk vitvinsvinager': 'counted Vinäger ättiksyra 7% 15.0',
    '1 hel vitlök delad på mitten': 'counted Vitlök 50.0',
    '3 dl Dansukker Rörsocker Strö': 'counted Socker 255.0',
    '1 medelstor riven rättika': 'counted Rättika 250.0',
    '400 g tagliatelle (torkad)': 'counted Pasta okokt 400.0',
    '4 port tagliatelle': 'estimated Pasta okokt 300.0',
    '400 g kokosmjölk (ej light)': 'counted Kokosmjölk fett ca 18% 400.0',
    '800 g kikärtor, avrunna': 'counted Kikärtor konserv. u. lag 800.0',
    '200 g Philadelphia Original':
        'counted Färskost cream cheese fett 27% 200.0',
    '1 dl matyoghurt': 'counted Yoghurt naturell fett 3% berikad 100.0',
    '400 g Zeta Linguine Casa Di Luca': 'counted Pasta okokt 400.0',
    '500 g Anamma Baljväxtfärs':
        'counted Sojaprotein färs kylvara el. frysvara 500.0',
    '1 liter Kelda® Thaisoppa': 'counted Kycklingsoppa thailändsk 1000.0',
    '2 dl Felix Ketchup': 'counted Ketchup 220.0',
    '1 burk Santa Maria Svarta bönor':
        'counted Svarta bönor konserv. u. lag 250.0',
    '2 dl Felix': 'noMatch null null',
    '2 msk mirin': 'counted Sweet chilisås 33.0',
    '2 msk kimchi base': 'counted Grönsaker blandade fermenterade 30.0',
    '1 tsk piri piri': 'counted Chilisås tomat 5.5',
    '1 kg sparrispotatis': 'counted Potatis rå 1000.0',
    '1500 g lammlägg': 'counted Lamm lägg rå 750.0',
    '1 tärning örtbuljong':
        'counted Grönsaksbuljong pasta el. pulver storhushåll 10.0',
    'bulgur till 4 personer': 'estimated Bulgur 260.0',
    '6 port pizzadeg': 'estimated Pizzadeg tillagad hemlagad 780.0',
    '4 skivor utskuren biff': 'counted Nöt ryggbiff rå 360.0',
    '1 burk kokta torkade vita bönor':
        'counted Vita bönor torkade kokta m. salt 250.0',
    '100 g Kvibille Ädel': 'counted Ädelost blågrön mögelost fett 30% 100.0',
  };

  for (final MapEntry(key: raw, value: expected) in cases.entries) {
    test('"$raw" is counted', () => expect(read(raw), expected));
  }

  test('a fond named by its brand and liquid smoke do not hide the figure', () {
    expect(
      read('1 msk Bong Touch of Taste Brynt Schalottenlöksfond'),
      'counted Köttbuljong ätf. 15.0',
    );
    expect(read('1-2 tsk liquid smoke, efter smak'), startsWith('skipped'));
  });

  test('a serving line is shown in grams, so the amount sheet can open it', () {
    final line = calculator
        .calculate(
          ingredients: [RecipeIngredient(name: '', raw: '6 port pizzadeg')],
          portions: 4,
        )
        .lines
        .single;
    expect(line.amount, 780);
    expect(line.amountUnit, 'g');
  });
}
