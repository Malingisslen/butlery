/// BUT-2483: a registry match that does not account for what a row names adds
/// what it contains and never proves the row free of anything. Run over the
/// committed registry snapshot, the real lookup and the real tagger.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/services/tagging/unknown_make.dart';
import 'package:butlery/viewmodels/shopping/shopping_dietary_hints_controller.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _NoUserIngredients extends Mock implements UserIngredientRepository {}

void main() {
  late IngredientLookupService lookup;

  setUpAll(() async {
    final firestore = FakeFirebaseFirestore();
    final rows =
        jsonDecode(
              File(
                'scripts/crf/data/firebase_ingredients.json',
              ).readAsStringSync(),
            )
            as List;
    for (final row in rows.cast<Map<String, dynamic>>()) {
      await firestore
          .collection(FirestoreCollections.ingredients)
          .doc(row['id'] as String)
          .set(row);
    }
    final repo = FirebaseIngredientRepository(firestore: firestore);
    await repo.initialize();
    lookup = IngredientLookupService(
      ingredientRepository: repo,
      userIngredientRepository: _NoUserIngredients(),
    );
  });

  Future<TagResult> tagged(List<String> rows) async {
    final result = await lookup.lookupFromRaw(rows);
    return TagGenerator(firebaseConfig: null).generate(
      ingredients: result,
      recipe: Recipe.personal(
        title: 'Rätt',
        description: '',
        ingredients: rows,
        instructions: const ['Blanda.'],
        mealType: 'middag',
        portions: 4,
        timeMinutes: 10,
      ),
    );
  }

  Future<TriState> status(List<String> rows, String allergen) async =>
      (await tagged(rows)).allergenStatus[allergen] ?? TriState.unknown;

  group('a product is never read free of what its name leaves open', () {
    for (final (row, allergen) in [
      ('200 g Philadelphia', 'mjölk'),
      ('2 Risifrutti', 'mjölk'),
      ('1 Kexchoklad', 'mjölk'),
      ('1 Cloetta Kexchoklad', 'soja'),
      ('4 skivor Pågen Lingongrova', 'gluten'),
      ('4 skivor Lingongrova', 'gluten'),
      ('2 dl Risenta müsli', 'gluten'),
      ('100 g Marabou Peanut butter & Toffee', 'jordnötter'),
      ('100 g Marabou Peanut butter & Toffee', 'soja'),
      ('100 g Marabou Oreo', 'mjölk'),
      ('100 g Marabou Jordnöt', 'mjölk'),
      ('100 g Geisha choklad', 'trädnötter'),
      ('1 dl Rhode Island dressing', 'ägg'),
      ('2 Punschrullar', 'trädnötter'),
      ('1 hönökaka', 'gluten'),
      ('Pågen Hönö', 'gluten'),
      ('1 dl chili cheese', 'mjölk'),
      ('1 dl mango raja', 'mjölk'),
      ('100 g baconost', 'mjölk'),
      ('300 g hjortkorv', 'gluten'),
      ('1 dl vitlöksost', 'mjölk'),
      ('200 g skinksallad', 'ägg'),
      ('2 dl vaniljyoghurt', 'mjölk'),
      ('1 dl saltlakrits', 'gluten'),
      ('1 dl currysill', 'mjölk'),
      ('1 dl zorkaioli', 'mjölk'),
    ]) {
      test('"$row" and $allergen', () async {
        expect(await status([row], allergen), isNot(TriState.free));
      });
    }
  });

  group('a misspelled or unread food is never read free (BUT-2678)', () {
    for (final (row, allergen) in [
      ('2 msk jordnltssmör', 'jordnötter'),
      ('2 msk jordnötsmör', 'jordnötter'),
      ('2 dl ris, rakro', 'kräftdjur'),
      ('2 dl ris med räkro', 'kräftdjur'),
      ('2 dl ris (selelri)', 'selleri'),
      ('1 msk olja + 1 msk sennap', 'senap'),
      ('2 dl manelmjöl', 'trädnötter'),
      ('1 dl sesmaolja', 'sesam'),
      ('2 dl peanut buter', 'jordnötter'),
    ]) {
      test('"$row" and $allergen', () async {
        expect(await status([row], allergen), isNot(TriState.free));
      });
    }

    test('it takes only the free away', () async {
      expect(await status(['2 msk jordnltssmör'], 'mjölk'), TriState.contains);
      expect(
        await status(['2 msk jordnltssmör'], 'jordnötter'),
        TriState.unknown,
      );
    });
  });

  group('a word near a food is not one (BUT-2678)', () {
    for (final (row, allergen) in [
      ('4 port ris', 'sulfiter'),
      ('1 kilo potatis', 'gluten'),
      ('1 msk hackade blad persilja', 'mjölk'),
      ('2 dl mjöl', 'mjölk'),
      ('1 burk Arla Köket matlagningsgrädde', 'blötdjur'),
    ]) {
      test('"$row" and $allergen', () async {
        expect(await status([row], allergen), TriState.free);
      });
    }
  });

  group('a plain ingredient still reads free', () {
    for (final (row, allergen) in [
      ('500 g potatis', 'mjölk'),
      ('2 tsk färskriven ingefära', 'fisk'),
      ('1 krm mald spiskummin', 'fisk'),
      ('2 dl siktat florsocker', 'fisk'),
      ('1 röd chilifrukt, urkärnad och hackad', 'mjölk'),
      ('2 dl polentagryn', 'mjölk'),
      ('3 msk paprikapulver', 'mjölk'),
      ('1 huvud sallat', 'mjölk'),
      ('2 kycklingfiléer', 'mjölk'),
      ('2 kantskurna brödskivor', 'fisk'),
      ('1 dl Arla mellanmjölk', 'gluten'),
      ('50 g smör eller margarin', 'fisk'),
      ('2 dl torkad frukt', 'mjölk'),
    ]) {
      test('"$row" and $allergen', () async {
        expect(await status([row], allergen), TriState.free);
      });
    }
  });

  test('a seasoning written in two words is not another seasoning '
      '(BUT-2688)', () async {
    for (final row in [
      '1 msk grill-krydda',
      '1 msk gyros krydda',
      '1 msk krydda',
    ]) {
      for (final allergen in ['gluten', 'mjölk', 'soja']) {
        expect(await status([row], allergen), TriState.unknown, reason: row);
      }
    }
    // Read as the seasoning they name, by its own count.
    expect(await status(['1 msk grill krydda'], 'selleri'), TriState.unknown);
    expect(await status(['1 msk grill krydda'], 'gluten'), TriState.free);
    for (final row in ['1 msk pepparkakskrydda', '1 msk italiensk krydda']) {
      expect(await status([row], 'mjölk'), TriState.free, reason: row);
    }
  });

  group('bought foods that vary (BUT-2688)', () {
    for (final (row, open, free) in [
      ('1 tsk kryddsalt', ['selleri', 'mjölk'], 'ägg'),
      ('2 msk kebabsås', ['senap'], 'fisk'),
      ('4 hamburgare', ['fläsk'], 'mjölk'),
      ('2 msk harissa', ['sulfiter'], 'mjölk'),
    ]) {
      test(row, () async {
        for (final allergen in open) {
          expect(await status([row], allergen), TriState.unknown);
        }
        expect(await status([row], free), TriState.free);
      });
    }

    test('a burger said to be beef is free of pork', () async {
      for (final row in ['4 hamburgare av nötkött', '4 hamburgare (nöt)']) {
        expect(await status([row], 'fläsk'), TriState.free, reason: row);
      }
      for (final row in [
        '4 hamburgare av fläsk',
        '4 hamburgare av fläskfärs',
        '4 hamburgare av vildsvin',
      ]) {
        final result = await tagged([row]);
        expect(
          result.allergenStatus['fläsk'],
          isNot(TriState.free),
          reason: row,
        );
        expect(
          result.dietaryStatus['halalanpassad'],
          isNot(TriState.free),
          reason: row,
        );
      }
      expect(await status(['4 hamburgerbröd'], 'fläsk'), TriState.free);
    });

    test('crisp chilli is not chilli and oil', () async {
      for (final row in [
        '2 msk krispig chili i olja',
        '1 msk crispy chili',
        '1 msk chili crisp',
      ]) {
        for (final allergen in ['jordnötter', 'sesam', 'soja']) {
          expect(
            await status([row], allergen),
            row == '1 msk crispy chili' && allergen == 'soja'
                ? TriState.contains
                : TriState.unknown,
            reason: row,
          );
        }
      }
      for (final row in ['1 röd chili', '2 msk chili i olja']) {
        expect(await status([row], 'jordnötter'), TriState.free, reason: row);
      }
    });

    for (final (row, open, free) in [
      ('8 majstortillas', ['gluten'], 'ägg'),
      ('1 glutenfri tortilla', ['ägg', 'mjölk', 'laktos', 'soja'], 'gluten'),
      ('5 dl glutenfri mjölmix', ['mjölk', 'laktos'], 'gluten'),
      ('5 dl glutenfritt mjöl', ['mjölk', 'laktos'], 'gluten'),
      ('400 g glutenfri pasta', ['soja'], 'ägg'),
    ]) {
      test('"$row" is open for $open and free of $free (BUT-2695)', () async {
        for (final allergen in open) {
          expect(
            await status([row], allergen),
            TriState.unknown,
            reason: allergen,
          );
        }
        expect(await status([row], free), TriState.free);
      });
    }

    test('gluten-free spaghetti and plain flours stay free', () async {
      for (final row in ['400 g glutenfri spaghetti', '2 dl rismjöl']) {
        for (final allergen in ['gluten', 'ägg', 'mjölk']) {
          expect(
            await status([row], allergen),
            TriState.free,
            reason: '$row $allergen',
          );
        }
      }
    });

    test('a corn tortilla by its other name is open for gluten', () async {
      expect(
        await status(['8 tortillabröd majs'], 'gluten'),
        isNot(TriState.free),
      );
      for (final row in ['1 dl majs', '8 tacoskal', '1 glutenfri tortilla']) {
        expect(await status([row], 'gluten'), TriState.free, reason: row);
      }
    });

    test('wild boar is pork in every row of it (BUT-2695)', () async {
      for (final row in [
        '500 g vildsvin',
        '1 kg vildsvinskött',
        '500 g vildsvinsfärs',
        '1 kg vildsvinsstek',
        '1 vildsvinsfilé',
      ]) {
        final result = await tagged([row]);
        expect(
          result.allergenStatus['fläsk'],
          TriState.contains,
          reason: row,
        );
        for (final diet in ['halalanpassad', 'kosheranpassad']) {
          expect(
            result.dietaryStatus[diet],
            TriState.contains,
            reason: '$row $diet',
          );
        }
      }
    });

    test('game that names no animal may be wild boar (BUT-2695)', () async {
      for (final row in [
        '500 g vilt',
        '600 g viltkött',
        '500 g viltfärs',
        '2 viltkorvar',
        '3 dl viltfond',
      ]) {
        final result = await tagged([row]);
        expect(result.allergenStatus['fläsk'], TriState.unknown, reason: row);
        expect(result.allergenStatus['nötkött'], TriState.unknown, reason: row);
        expect(
          result.dietaryStatus['halalanpassad'],
          TriState.unknown,
          reason: row,
        );
      }
    });

    test(
      'margarine and cooking fat are vegan, and usually without milk',
      () async {
        for (final row in ['50 g margarin', '2 msk matfett']) {
          final result = await tagged([row]);
          expect(result.dietaryStatus['vegansk'], TriState.free, reason: row);
          expect(
            result.dietaryStatus['vegetarisk'],
            TriState.free,
            reason: row,
          );
          expect(result.allergenStatus['mjölk'], TriState.free, reason: row);
        }
        expect(
          (await tagged(['50 g smör'])).dietaryStatus['vegansk'],
          TriState.contains,
        );
      },
    );
  });

  test('a partial match still says what it contains', () async {
    expect(await status(['1 Kexchoklad'], 'gluten'), TriState.contains);
    expect(await status(['100 g Geisha choklad'], 'mjölk'), TriState.contains);
    expect(await status(['300 g mager fläskfärs'], 'fisk'), TriState.free);
  });

  for (final rows in [
    ['4 kex', '1 kexchoklad'],
    ['1 kexchoklad', '4 kex'],
  ]) {
    test('$rows: only the row the match falls short on is unknown', () async {
      final result = await lookup.lookupFromRaw(rows);
      final known = {
        for (var i = 0; i < rows.length; i++) rows[i]: result.lines[i].known,
      };
      expect(known, {'4 kex': true, '1 kexchoklad': false});
      expect(result.unmatched, ['kexchoklad']);
      expect(result.coverage, 0.5);
    });
  }

  for (final row in ['100 g geisha choklad', '1 dl vitlöksost']) {
    test('"$row" read alone is unknown, not clear', () async {
      final filter = SubstitutionSafetyFilter(
        lookupService: lookup,
        currentUserId: () => null,
      );
      expect(
        await filter.containedKeys(ingredientName: row, allergenKeys: {'ägg'}),
        isA<IngredientAllergenUnknown>(),
      );
    });
  }

  test('a partly read row keeps a choice beside it from freeing', () async {
    final plain = await tagged(['50 g smör eller margarin', '1 kg potatis']);
    final partly = await tagged([
      '50 g smör eller margarin',
      '100 g geisha choklad',
    ]);
    // Premise: beside a fully read row the choice does free something.
    expect(plain.lineChoices!.freeAllergens, contains('trädnötter'));
    expect(partly.lineChoices!.freeAllergens, isEmpty);
  });

  test('matching counts a partly matched name once, by its row', () async {
    final result = await lookup.lookupFromRaw(['100 g geisha choklad']);
    expect(result.unmatched, isNotEmpty);
    expect(result.matchKeys, {'choklad'});
  });

  test('a shopping row matched in part keeps its reminder', () async {
    final properties = await ShoppingDietaryHintsController.lookupProperties(
      lookup,
      ['Geisha choklad', 'Räksallad'],
    );
    expect(properties.first, contains('dairy'));
  });

  test('a known food nothing was read from is found in the whole lookup, and '
      'takes the free away', () async {
    final result = await lookup.lookupFromRaw(['2 dl ris, rakor']);
    expect(result.lines.single.known, isFalse);
    expect(await status(['2 dl ris, rakor'], 'kräftdjur'), TriState.unknown);
  });

  group('a row that leaves open what is in it proves nothing (BUT-2683)', () {
    for (final row in [
      '2 dl ris, zhoug',
      'kyckling i currysås',
      'kyckling med såsen',
      '2 dl marinade',
      '2 dl ris samt zhoug',
      '1 dl sås',
      '1 msk kryddblandning',
      '2 tsk kryddor',
      '500 g marinerad kyckling',
      '500 g glaserad skinka',
      '1 dl smaksatt yoghurt',
      '600 g kycklingvingar i marinad',
      '1 kryddad kycklingfilé',
      '1 paket dumplings',
      '12 st frysta vårrullar',
    ]) {
      test(row, () async {
        for (final allergen in ['selleri', 'senap', 'sesam', 'soja']) {
          expect(
            await status([row], allergen),
            isNot(TriState.free),
            reason: allergen,
          );
        }
      });
    }

    test('but what it does say is read', () async {
      expect(
        await status(['lax för 4 personer i äggsås'], 'ägg'),
        TriState.contains,
      );
    });
  });

  group('a cut that does not say its animal (BUT-2683)', () {
    for (final row in [
      '500 g rökt bog',
      '1 kg stek',
      '500 g färs',
      '500 g grytbitar',
      '1 kg bringa',
      '500 g ytterfilé',
      '600 g innerfilé',
      '500 g ICA färs',
      '1 kg bog av gris',
      '500 g bogbitar',
      '600 g grytkött',
      '1 kg benfritt grytkött',
      '400 g skav',
      '500 g minced meat',
      '100 g paté',
      '100 g paté med hasselnötter',
      '500 g skav med muskotnöt',
      '500 g grytkött i kycklingbuljong',
      'kyckling med grytkött',
    ]) {
      test('"$row" is free of neither pork nor beef', () async {
        final tags = await tagged([row]);
        for (final meat in ['fläsk', 'nötkött']) {
          expect(
            tags.allergenStatus[meat],
            isIn([TriState.unknown, TriState.contains]),
            reason: meat,
          );
        }
        for (final diet in ['halalanpassad', 'kosheranpassad']) {
          expect(
            tags.dietaryStatus[diet],
            isIn([TriState.unknown, TriState.contains]),
            reason: diet,
          );
        }
        expect(tags.allergenStatus['fisk'], TriState.free);
      });
    }

    test('a name the registry gives to several animals', () async {
      final rows =
          jsonDecode(
                File(
                  'scripts/crf/data/firebase_ingredients.json',
                ).readAsStringSync(),
              )
              as List;
      final owners = <String, List<Set<String>>>{};
      for (final row in rows.cast<Map<String, dynamic>>()) {
        final properties = (row['properties'] as List).cast<String>().toSet();
        if (!properties.contains('meat')) continue;
        for (final name in {
          row['swedish'] as String,
          ...(row['aliasesSv'] as List? ?? const []).cast<String>(),
          ...(row['aliasesEn'] as List? ?? const []).cast<String>(),
        }) {
          owners.putIfAbsent(name.toLowerCase(), () => []).add(properties);
        }
      }
      final free = <String>[];
      for (final MapEntry(key: name, value: animals) in owners.entries) {
        for (final (animal, key) in [('pork', 'fläsk'), ('beef', 'nötkött')]) {
          final holds = animals.where((p) => p.contains(animal)).length;
          if (holds == 0 || holds == animals.length) continue;
          if (await status([name], key) == TriState.free) {
            free.add('$name: $key');
          }
        }
      }
      expect(free, isEmpty);
    });

    test('a substitute like that is not cleared of pork', () async {
      final filter = SubstitutionSafetyFilter(
        lookupService: lookup,
        currentUserId: () => null,
      );
      expect(
        await filter.containedKeys(
          ingredientName: '500 g rökt bog',
          allergenKeys: {'fläsk'},
        ),
        isA<IngredientAllergenUnknown>(),
      );
      expect(
        await filter.containedKeys(
          ingredientName: '500 g rökt bog',
          allergenKeys: {'fisk'},
        ),
        isA<IngredientAllergenClear>(),
      );
    });

    test('one written after its animal is free of the others', () async {
      final tags = await tagged(['500 g kyckling filé']);
      expect(tags.allergenStatus['fläsk'], TriState.free);
    });

    for (final row in [
      '500 g renskav',
      '1 kg älgkött',
      '500 g älgfärs',
      '1 kg hjortkött',
      '1 rapphöna',
      '500 g lammracks',
      '500 g renskav med lingon',
      '1 rapphöna i ugn',
    ]) {
      test('"$row" says its animal', () async {
        expect(await status([row], 'fläsk'), TriState.free);
      });
    }

    test('one that does is read as before', () async {
      final lamb = await tagged(['500 g rökt lammbog']);
      expect(lamb.allergenStatus['fläsk'], TriState.free);
      final pork = await tagged(['500 g fläskbog']);
      expect(pork.allergenStatus['fläsk'], TriState.contains);
    });
  });

  group('dried fruit (BUT-2683, Malin 2026-12-24)', () {
    for (final row in [
      '100 g torkade aprikoser',
      '1 dl torkade tranbär',
      'fikon, torkade',
      '1 dl torkad frukt',
      'tranbär (torkade)',
      '1 dl korinter',
      'dried cherries',
    ]) {
      test('"$row" leaves sulfites open and nothing else', () async {
        final status = (await tagged([row])).allergenStatus;
        expect(status['sulfiter'], TriState.unknown);
        expect(status['gluten'], TriState.free);
        expect(status['mjölk'], TriState.free);
      });
    }

    for (final row in [
      '3 aprikoser',
      '1 dl tranbär',
      '1 apelsin och torkad timjan',
      'frystorkade hallon',
      'osvavlade torkade aprikoser',
      'sulfitfria torkade aprikoser',
      '5 medjooldadlar',
      '1 tsk torkad oregano',
    ]) {
      test('"$row" is free of sulfites', () async {
        expect(await status([row], 'sulfiter'), TriState.free);
      });
    }

    for (final row in [
      'ris med torkade aprikoser',
      'kyckling med torkade tranbär',
      'yoghurt med torkade fikon',
      'potatis och torkade tranbär',
    ]) {
      test('"$row" is not free of sulfites', () async {
        expect(await status([row], 'sulfiter'), isNot(TriState.free));
      });
    }

    test('what the registry says it contains stands', () async {
      expect(await status(['1 dl russin'], 'sulfiter'), TriState.contains);
    });

    test('a substitute like that is not cleared of sulfites', () async {
      final filter = SubstitutionSafetyFilter(
        lookupService: lookup,
        currentUserId: () => null,
      );
      expect(
        await filter.containedKeys(
          ingredientName: '100 g torkade aprikoser',
          allergenKeys: {'sulfiter'},
        ),
        isA<IngredientAllergenUnknown>(),
      );
    });
  });

  group('a bought food whose recipe the maker decides (BUT-2683)', () {
    for (final (row, allergens) in [
      ('10 fisknuggets', ['ägg', 'mjölk', 'soja', 'selleri', 'senap']),
      ('300 g frysta blandade grönsaker', ['selleri']),
      ('1 msk berbere', ['selleri', 'senap']),
      ("2 tsk za'atar", ['sesam']),
      ('2 msk röd currypasta', ['kräftdjur']),
      ('1 dl kimchi', ['kräftdjur', 'blötdjur']),
      ('1 dl nötter', ['jordnötter']),
      ('2 msk tapenade', ['fisk']),
      ('1 påse krutonger', ['mjölk', 'sesam']),
      ('1 msk aromat', ['mjölk']),
    ]) {
      test(row, () async {
        for (final allergen in allergens) {
          expect(
            await status([row], allergen),
            isNot(TriState.free),
            reason: allergen,
          );
        }
      });
    }

    test('every food listed by id is in the registry', () {
      final rows =
          jsonDecode(
                File(
                  'scripts/crf/data/firebase_ingredients.json',
                ).readAsStringSync(),
              )
              as List;
      expect(
        rows.map((row) => (row as Map)['id']),
        containsAll(UnknownMake.someMakersAdd.keys),
      );
    });

    test('plain spices and vegetables still read free', () async {
      for (final row in [
        '1 tsk timjan',
        '1 tsk spiskummin',
        '2 morötter',
        '200 g woknudlar',
        '500 g okryddad kycklingfilé',
      ]) {
        expect(await status([row], 'senap'), TriState.free, reason: row);
      }
      expect(await status(['1 msk curry'], 'mjölk'), TriState.free);
    });
  });

  group('matching a pantry asks only for foods (BUT-2683)', () {
    for (final (row, asked) in [
      ('1 burk tonfisk i vatten', {'tuna-canned'}),
      ('500 g marinerad kyckling', {'chicken'}),
      ('kyckling i currysås', {'chicken', 'sas'}),
    ]) {
      test(row, () async {
        final result = await lookup.lookupFromRaw([row]);
        expect(result.matchKeys, asked);
      });
    }

    test('a food the registry lacks is still asked for', () async {
      final result = await lookup.lookupFromRaw(['1 dl zhoug']);
      expect(result.matchKeys, {'zhoug'});
    });
  });

  group('plant-based brands without a named plant base stay uncertain', () {
    for (final row in [
      '2 dl alpro mjölk',
      '2 dl alpro® mjölk',
      '2 dl alpro-mjölk',
      '2 dl mjölk alpro',
      '2 dl mjölk från alpro',
      '2 dl mjölk (alpro)',
      '2 dl Alpro yoghurt',
      '2 dl alpro grädde',
      '2 dl alpro matlagningsgrädde',
      '2 dl alpro vispgrädde',
      '2 dl alpro fraiche',
      '1 dl alpro vaniljsås',
      '2 dl alpro dryck',
      '2 dl alpro växtbaserad mjölk',
      '2 dl planti grädde',
      '2 dl sproud mjölk',
      '50 g naturli smör',
      '100 g violife ost',
    ]) {
      test(
        '"$row" is never cow dairy and never free of soy/gluten/nuts',
        () async {
          final result = await tagged([row]);
          for (final key in [
            'mjölk',
            'laktos',
            'soja',
            'gluten',
            'trädnötter',
          ]) {
            expect(
              result.allergenStatus[key],
              TriState.unknown,
              reason: '$row $key',
            );
          }
          expect(
            result.dietaryStatus['vegansk'],
            isNot(TriState.contains),
            reason: row,
          );
          expect(
            result.dietaryStatus['graviditetssäker'],
            isNot(TriState.contains),
            reason: row,
          );
        },
      );
    }

    test(
      'alpro yoghurt with almond warns for nuts without claiming dairy',
      () async {
        final result = await tagged(['2 dl alpro yoghurt med mandel']);
        expect(result.allergenStatus['trädnötter'], TriState.contains);
        expect(result.allergenStatus['mjölk'], TriState.unknown);
        expect(result.allergenStatus['soja'], TriState.unknown);
        expect(result.allergenStatus['gluten'], TriState.unknown);
      },
    );

    test(
      'milk or alpro milk keeps dairy while leaving plant allergens open',
      () async {
        final result = await tagged(['2 dl mjölk eller alpro mjölk']);
        expect(result.allergenStatus['mjölk'], TriState.contains);
        expect(result.allergenStatus['soja'], TriState.unknown);
        expect(result.allergenStatus['gluten'], TriState.unknown);
        expect(result.allergenStatus['trädnötter'], TriState.unknown);
      },
    );

    test(
      'substitution filter and shopping hints stay fail-closed for alpro mjölk',
      () async {
        final filter = SubstitutionSafetyFilter(
          lookupService: lookup,
          currentUserId: () => null,
        );
        expect(
          await filter.containedKeys(
            ingredientName: '2 dl alpro mjölk',
            allergenKeys: {'mjölk', 'soja', 'gluten', 'trädnötter'},
          ),
          isA<IngredientAllergenUnknown>(),
        );
        final properties =
            await ShoppingDietaryHintsController.lookupProperties(
              lookup,
              ['alpro mjölk', 'alpro sojamjölk'],
            );
        expect(properties[0] ?? const <String>{}, isNot(contains('dairy')));
        expect(properties[1], contains('soy'));
      },
    );

    for (final (row, containsAllergen) in [
      ('2 dl alpro sojamjölk', 'soja'),
      ('2 dl alpro sojadryck', 'soja'),
      ('2 dl alpro sojayoghurt', 'soja'),
      ('2 dl alpro® sojamjölk', 'soja'),
      ('2 dl alpro-sojamjölk', 'soja'),
      ('2 dl alpro unsweetened soy milk', 'soja'),
      ('2 dl alpro havremjölk', 'gluten'),
      ('2 dl alpro havredryck', 'gluten'),
      ('2 dl alpro havregurt', 'gluten'),
      ('2 dl oatly havredryck', 'gluten'),
      ('2 dl alpro mandelmjölk', 'trädnötter'),
      ('2 dl alpro mandeldryck', 'trädnötter'),
      ('2 dl alpro unsweetened almond milk', 'trädnötter'),
    ]) {
      test(
        'explicit "$row" reads $containsAllergen and is free of dairy',
        () async {
          final result = await tagged([row]);
          expect(result.allergenStatus[containsAllergen], TriState.contains);
          expect(result.allergenStatus['mjölk'], TriState.free);
          expect(result.dietaryStatus['vegansk'], TriState.free);
          for (final other in ['soja', 'gluten', 'trädnötter']) {
            if (other != containsAllergen) {
              expect(
                result.allergenStatus[other],
                TriState.free,
                reason: other,
              );
            }
          }
        },
      );
    }

    test(
      'explicit coconut and rice drinks with alpro stay free of milk',
      () async {
        for (final row in [
          '2 dl alpro kokosmjölk',
          '2 dl alpro kokosdryck',
          '2 dl alpro risdryck',
        ]) {
          final result = await tagged([row]);
          expect(result.allergenStatus['mjölk'], TriState.free, reason: row);
          expect(result.dietaryStatus['vegansk'], TriState.free, reason: row);
        }
      },
    );

    test('dairy brands keep reading as cow milk', () async {
      for (final row in ['2 dl arla mjölk', '2 dl valio mjölk']) {
        final result = await tagged([row]);
        expect(result.allergenStatus['mjölk'], TriState.contains, reason: row);
        expect(result.allergenStatus['gluten'], TriState.free, reason: row);
      }
    });
  });
}
