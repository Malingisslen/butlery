/// BUT-2483: a recipe read with the household's own answers to what its
/// unknown ingredients are. Run over the committed registry snapshot, the real
/// lookup and the real tagging pipeline.
library;

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/tagging/household_tag_result.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/condition_operator.dart';
import 'package:butlery/models/tagging/condition_type.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/rule_condition.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/services/share_service.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/household_answers.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/merged_row.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/services/tagging/tagging_pipeline_runner.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/helpers/registry_snapshot.dart';

/// The answers the reader's household gives now, by line key.
class _Household implements HouseholdAnswerReader {
  _Household(this.answers);
  final Map<String, IngredientData> answers;

  @override
  String? currentStamp(String key) => switch (answers[key]) {
    final given? => HouseholdMeaningKey.stamp(given),
    null => null,
  };
}

void main() {
  late FirebaseIngredientRepository registry;
  late IngredientLookupService lookup;

  setUpAll(() async {
    registry = await registrySnapshot();
    lookup = IngredientLookupService(
      ingredientRepository: registry,
      userIngredientRepository: NoUserIngredients(),
    );
  });

  tearDown(() => HouseholdAnswers.readAs(null));

  Future<Map<String, IngredientData>> meanings(Map<String, String> ids) async =>
      {
        for (final e in ids.entries) e.key: (await registry.getById(e.value))!,
      };

  Recipe recipe(List<String> rows, {TagResult? tagResult}) => Recipe.personal(
    title: 'Rätt',
    description: '',
    ingredients: rows,
    instructions: const ['Blanda.'],
    mealType: 'middag',
    portions: 4,
    timeMinutes: 10,
  ).copyWith(tagResult: tagResult);

  /// [rows] tagged by a phone whose household answers [ids].
  Future<Recipe> tagged(
    List<String> rows, [
    Map<String, String> ids = const {},
  ]) async {
    final answers = await meanings(ids);
    final plain = recipe(rows);
    final run = await TaggingPipelineRunner(
      lookupService: lookup,
      generator: TagGenerator(firebaseConfig: null),
      householdMeanings: () async => answers,
    ).run(recipe: plain, ingredients: rows);
    return plain.copyWith(tagResult: run.tagResult);
  }

  Future<void> readAs(Map<String, String> ids) async =>
      HouseholdAnswers.readAs(_Household(await meanings(ids)));

  TriState effective(Recipe r, String key) =>
      AllergenVerdict.forAllergen(r, key).effective;

  /// What the household reads when it both tagged and reads the recipe.
  Future<TriState> read(
    List<String> rows,
    Map<String, String> ids,
    String allergen,
  ) async {
    await readAs(ids);
    return effective(await tagged(rows, ids), allergen);
  }

  group('an answer counts for the household that gave it', () {
    test('the recipe is free of what nothing in it holds', () async {
      final r = await tagged(['2 msk zhoug', '1 lök'], {'zhoug': 'koriander'});
      expect(effective(r, 'mjölk'), TriState.unknown);
      await readAs({'zhoug': 'koriander'});
      expect(effective(r, 'mjölk'), TriState.free);
      expect(
        AllergenVerdict.forDietary(r, 'vegansk').effective,
        TriState.free,
      );
    });

    test('the recipe contains what the answer holds, for everyone', () async {
      final r = await tagged(['2 msk zhoug', '1 lök'], {'zhoug': 'peanuts'});
      expect(r.tagResult!.getAllergenStatus('jordnötter'), TriState.contains);
      expect(effective(r, 'jordnötter'), TriState.contains);
    });

    test('the ordinary result keeps the line unknown', () async {
      final plain = await tagged(['2 msk zhoug', '1 lök']);
      final r = await tagged(['2 msk zhoug', '1 lök'], {'zhoug': 'koriander'});
      expect(r.tagResult!.unknownIngredients, ['zhoug']);
      expect(r.tagResult!.coverage, plain.tagResult!.coverage);
      expect(r.tagResult!.allergenStatus, plain.tagResult!.allergenStatus);
      expect(r.tagResult!.household!.coverage, 1.0);
    });

    test('without an answer nothing is stored', () async {
      final r = await tagged(['2 msk zhoug', '1 lök'], {'annat': 'koriander'});
      expect(r.tagResult!.household, isNull);
    });
  });

  group('an answer the reader does not share says nothing', () {
    late Recipe r;
    setUp(() async {
      r = await tagged(['2 msk zhoug', '1 lök'], {'zhoug': 'koriander'});
    });

    test('nobody signed in', () {
      expect(effective(r, 'mjölk'), TriState.unknown);
    });

    test('another household, with no answer or another one', () async {
      await readAs({});
      expect(effective(r, 'mjölk'), TriState.unknown);
      await readAs({'zhoug': 'persilja'});
      expect(effective(r, 'mjölk'), TriState.unknown);
    });

    test('the ingredient has other properties by now', () async {
      final now = (await registry.getById('koriander'))!;
      HouseholdAnswers.readAs(
        _Household({
          'zhoug': now.copyWith(properties: {...now.properties, 'dairy'}),
        }),
      );
      expect(effective(r, 'mjölk'), TriState.unknown);
    });

    test('one of two answers is gone', () async {
      const both = {'zhoug': 'koriander', 'mirepoix': 'onion'};
      final two = await tagged(['2 msk zhoug', '1 dl mirepoix'], both);
      await readAs(both);
      expect(effective(two, 'mjölk'), TriState.free);
      await readAs({'zhoug': 'koriander'});
      expect(effective(two, 'mjölk'), TriState.unknown);
    });

    test('tags that need redoing', () async {
      await readAs({'zhoug': 'koriander'});
      final stale = r.copyWith(
        tagResult: r.tagResult!.copyWith(generatorVersion: '2.4.11'),
      );
      expect(effective(stale, 'mjölk'), TriState.unknown);
    });

    test('a text that leaves the household', () async {
      await readAs({'zhoug': 'koriander'});
      expect(effective(r, 'mjölk'), TriState.free);
      expect(
        AllergenVerdict.forAllergen(r, 'mjölk', forOutsiders: true).effective,
        TriState.unknown,
      );
      final text = ShareService().formatRecipeComplete(r);
      final none = ShareService().formatRecipeComplete(
        await tagged(['2 msk zhoug', '1 lök']),
      );
      expect(text, none);
    });
  });

  group('an answer never makes a recipe free too early', () {
    test('another line is still unknown', () async {
      for (final a in AllergenConfig.allKeys) {
        expect(
          await read(
            ['2 msk zhoug', '1 dl mirepoix'],
            {'zhoug': 'koriander'},
            a,
          ),
          isNot(TriState.free),
          reason: a,
        );
      }
    });

    test('two lines looked up under one name do not share an answer', () async {
      final r = await tagged(
        ['2 msk zhoug', '1 dl hackad zhoug'],
        {'zhoug': 'koriander'},
      );
      await readAs({'zhoug': 'koriander'});
      expect(r.tagResult!.household!.answers.keys, ['zhoug']);
      expect(effective(r, 'mjölk'), TriState.unknown);
    });

    test('a found ingredient is kept beside the answer', () async {
      // "geisha choklad" is read as "choklad", which holds milk.
      const ids = {'geisha_choklad': 'koriander'};
      final r = await tagged(['100 g geisha choklad'], ids);
      await readAs(ids);
      expect(r.tagResult!.household!.answers, hasLength(1));
      expect(effective(r, 'mjölk'), TriState.contains);
    });

    test('a dish is never known by one ingredient', () async {
      const ids = {'räksallad': 'koriander', 'zhougsallad': 'koriander'};
      for (final row in ['200 g räksallad', '200 g zhougsallad']) {
        for (final a in ['mjölk', 'ägg', 'gluten', 'skaldjur']) {
          expect(
            await read([row, '1 lök'], ids, a),
            isNot(TriState.free),
            reason: '$row $a',
          );
        }
      }
      final r = await tagged(
        ['200 g räksallad'],
        {'räksallad': 'mayonnaise'},
      );
      expect(r.tagResult!.getAllergenStatus('ägg'), TriState.contains);
    });

    // Written from recipes as people type them, not from the word lists.
    test('no line with more than one food, or a dish, is known', () async {
      const rows = [
        ...['200 g räksallad.', '1 burk "räksallad"', '2 förp skagenröror'],
        ...['1 burk Felix pyttipanna', '400 g kryddig köttgryta'],
        ...['1 st baconpaj', '300 g rest av gårdagens lasagne', '6 kåldolmar'],
        ...['1 liten ostbricka', '2 dl hemgjord taco topping', '1 dl dipp'],
        ...['1 msk zhougsås med sumak', '1 frusen zhougpizza', '4 kroppkakor'],
        ...['2 dl currysås á la mormor', '1 dl spenatpesto o ricotta'],
        ...['1 dl nötter mandel cashew', '1 dl zhoug mandel cashew'],
        ...['2 wraps kyckling', '500 g grillspett', '1 zhougsmörgåstårta'],
        ...['1 burk zinkbullar i tomatsås', '2 dl zhougmix gräddfil'],
        ...['1 zhougburgare', '1 pokébowl lax', '2 dl zhougrisotto'],
        ...['1 zhougomelett', '2 dl zhouggranola', '2 bitar zhougkaka'],
        ...['1 dl zhoug gärna getost', '1 dl zhoug istället för vin'],
        ...['1 dl zhoug inkl russin', '1 dl zhoug m vaniljkräm'],
        ...['1 dl zhoug ca 50 g smör', '1 msk zhoug el olja', 'grytan 400g'],
        ...['2 portioner moussaka', '1 fp blinier', '300 g korv stroganoff'],
        ...['2 port pad thai', '1 st müslibar', '300 g grönsaksfräs'],
        ...['1 frittata', '1 burk barnmat', '4 calzone', '1 matlåda'],
        ...['1 förp panerad torskrygg', '1 dl zhoug persilja vitlök'],
      ];
      final given = (await registry.getById('koriander'))!;
      for (final row in rows) {
        final key = HouseholdMeaningKey.of(row);
        final read = await lookup.lookupFromRaw([row], meanings: {?key: given});
        expect(
          read.household?.lookup.lines.single.known ?? false,
          isFalse,
          reason: row,
        );
      }
      for (final row in ['2 msk zhoug', '3 msk färsk zhoug', '1 burk zhoug']) {
        final read = await lookup.lookupFromRaw(
          [row],
          meanings: {HouseholdMeaningKey.of(row)!: given},
        );
        expect(
          read.household!.lookup.lines.single.known,
          isTrue,
          reason: row,
        );
      }
    });

    test('a line the registry knows takes no answer', () async {
      const ids = {'lök': 'peanuts', 'smör': 'onion'};
      final r = await tagged(['1 lök', '50 g smör'], ids);
      await readAs(ids);
      expect(r.tagResult!.household, isNull);
      expect(effective(r, 'jordnötter'), TriState.free);
      expect(effective(r, 'mjölk'), TriState.contains);
    });

    test('a line saying it is without something takes no answer', () async {
      const ids = {
        'mjölkfri_zhoug': 'koriander',
        'zhoug': 'koriander',
        'vegansk_mjölk': 'koriander',
      };
      for (final row in ['1 dl mjölkfri zhoug', '1 dl vegansk mjölk']) {
        final r = await tagged([row, '1 lök'], ids);
        expect(r.tagResult!.household, isNull, reason: row);
      }
    });

    test('a choice, a list and a run-together row take no answer', () async {
      const ids = {'zhoug': 'koriander', 'mirepoix': 'onion'};
      for (final row in [
        '1 dl zhoug eller mirepoix',
        '1 dl zhoug och mirepoix',
        '1 dl zhoug, mirepoix',
        '1 dl zhoug 2 dl mirepoix',
        '1 dl zhoug (mirepoix)',
      ]) {
        final r = await tagged([row, '1 lök'], ids);
        expect(r.tagResult!.household, isNull, reason: row);
      }
    });

    test('a run-together row of known foods is still not fully read', () async {
      const ids = {'zhoug': 'koriander'};
      const merged = '500 g potatis 200 g morot';
      expect(MergedRow.isMerged(merged), isTrue);
      expect(await read(['1 dl zhoug', '1 lök'], ids, 'mjölk'), TriState.free);
      const rows = ['1 dl zhoug', merged];
      final r = await tagged(rows, ids);
      expect(r.tagResult!.household, isNotNull);
      expect(r.tagResult!.household!.coverage, lessThan(1));
      expect(await read(rows, ids, 'mjölk'), TriState.unknown);
    });

    test('a stored FREE with a name still unknown is not free', () async {
      const ids = {'zhoug': 'koriander'};
      await readAs(ids);
      final r = await tagged(['2 msk zhoug', '1 lök'], ids);
      Recipe covering(double coverage) => r.copyWith(
        tagResult: r.tagResult!.copyWith(
          household: HouseholdTagResult(
            answers: r.tagResult!.household!.answers,
            coverage: coverage,
            allergenStatus: const {'mjölk': TriState.free},
            dietaryStatus: const {},
          ),
        ),
      );
      expect(effective(covering(1), 'mjölk'), TriState.free);
      expect(effective(covering(0.5), 'mjölk'), TriState.unknown);
    });

    test('a choice line elsewhere keeps its own doubt', () async {
      const ids = {'zhoug': 'koriander'};
      const rows = ['1 dl zhoug', '50 g smör eller margarin'];
      expect(await read(rows, ids, 'mjölk'), TriState.contains);
      expect(await read(rows, ids, 'gluten'), TriState.unknown);
      expect(await read(rows, ids, 'fisk'), TriState.free);
    });

    test('an ingredient that varies by brand is not free of it', () async {
      const ids = {'zhoug': 'margarine'};
      const rows = ['50 g zhoug', '1 lök'];
      expect(await read(rows, ids, 'mjölk'), TriState.unknown);
      expect(await read(rows, ids, 'laktos'), TriState.unknown);
      expect(await read(rows, ids, 'gluten'), TriState.unknown);
      expect(await read(rows, ids, 'fisk'), TriState.free);
      final r = await tagged(rows, ids);
      expect(
        AllergenVerdict.forDietary(r, 'vegansk').effective,
        TriState.unknown,
      );
      expect(
        await read(rows, {'zhoug': 'frukt'}, 'sulfiter'),
        TriState.unknown,
      );
    });

    test('dried fruit is not free of sulfites (BUT-2683)', () async {
      Future<TriState> sulfites(String row, String key) =>
          read([row, '1 lök'], {key: 'cranberry-fresh'}, 'sulfiter');
      expect(
        await sulfites('1 dl torkade zhoug', 'torkade_zhoug'),
        TriState.unknown,
      );
      expect(await sulfites('1 dl zhoug', 'zhoug'), TriState.free);
      expect(
        await read(
          ['1 dl torkade zhoug', '1 lök'],
          {'torkade_zhoug': 'cranberry-fresh'},
          'gluten',
        ),
        TriState.free,
      );
    });

    test('a missing baked-in part', () async {
      const ids = {'zhoug': 'koriander'};
      final r = (await tagged(['2 msk zhoug', '1 lök'], ids)).copyWith(
        embeddedParts: const [
          EmbeddedPart(
            heading: 'Sås',
            sourceTitle: 'Sås',
            status: EmbeddedPartStatus.missing,
          ),
        ],
      );
      await readAs(ids);
      expect(effective(r, 'mjölk'), TriState.unknown);
    });
  });

  test('a tag rule stores nothing that rests on an answer', () async {
    const ids = {'zhoug': 'koriander'};
    await readAs(ids);
    final r = await tagged(['2 msk zhoug', '1 lök'], ids);
    expect(AllergenVerdict.forDietary(r, 'vegansk').effective, TriState.free);
    final vegan = RuleCondition(
      type: ConditionType.dietary,
      operator: ConditionOperator.equals,
      value: 'vegansk',
    );
    expect(vegan.evaluate(r, null), isFalse);
    expect(vegan.evaluate(await tagged(['1 lök']), null), isTrue);
  });

  group('corrections stand as they did', () {
    test('a manual answer decides over the household', () async {
      const ids = {'zhoug': 'koriander'};
      await readAs(ids);
      final r = (await tagged(['2 msk zhoug', '1 lök'], ids)).copyWith(
        tagOverrides: TagOverrides(
          allergenOverrides: const {
            'mjölk': TriState.contains,
            'gluten': TriState.unknown,
          },
          allergenEditedAt: {
            'mjölk': DateTime(2026),
            'gluten': DateTime(2026),
          },
        ),
      );
      expect(effective(r, 'mjölk'), TriState.contains);
      expect(effective(r, 'gluten'), TriState.unknown);
      expect(effective(r, 'ägg'), TriState.free);
    });

    test('a stored CONTAINS is never answered away', () async {
      const ids = {'zhoug': 'koriander'};
      await readAs(ids);
      final r = await tagged(['2 msk zhoug', '1 dl mjölk'], ids);
      expect(effective(r, 'mjölk'), TriState.contains);
      final forged = r.copyWith(
        tagResult: r.tagResult!.copyWith(
          household: r.tagResult!.household!.copyWith(
            allergenStatus: {'mjölk': TriState.free},
          ),
        ),
      );
      expect(effective(forged, 'mjölk'), TriState.contains);
    });
  });

  group('a recipe where every line is unknown', () {
    test('is read once answered', () async {
      expect(
        (await tagged(['2 msk zhoug'])).tagResult!.isAllUnknownToCurrentTagger,
        isTrue,
      );
      const ids = {'zhoug': 'koriander'};
      await readAs(ids);
      final r = await tagged(['2 msk zhoug'], ids);
      expect(r.tagResult!.household!.coverage, 1.0);
      expect(r.tagResult!.needsRetagging, isFalse);
      expect(effective(r, 'mjölk'), TriState.free);
    });

    test('is read also when the ingredient has no properties', () async {
      final plain = IngredientData(
        id: 'vatten-x',
        swedish: 'vattenx',
        english: 'waterx',
        group: 'other/water',
        properties: const {},
      );
      final run =
          await TaggingPipelineRunner(
            lookupService: lookup,
            generator: TagGenerator(firebaseConfig: null),
            householdMeanings: () async => {'zhoug': plain},
          ).run(
            recipe: recipe(['2 msk zhoug']),
            ingredients: ['2 msk zhoug'],
          );
      HouseholdAnswers.readAs(_Household({'zhoug': plain}));
      final r = recipe(['2 msk zhoug'], tagResult: run.tagResult);
      expect(run.tagResult.household, isNotNull);
      expect(effective(r, 'mjölk'), TriState.free);
    });
  });
}
