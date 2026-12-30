/// BUT-1216: structured ingredient foundation.
///
/// Intent: a Recipe can carry amount/unit/name per ingredient (round-trips
/// through serialization), legacy free-text-only docs stay fully functional,
/// and stale structured data (free-text edited after import) is never served
/// — each test pins one of those contracts.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parsed_ingredient.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';

void main() {
  group('RecipeIngredient.fromParsed', () {
    test('maps quantity/unit/name and folds size+preparation into note', () {
      final parsed = ParsedIngredient.structured(
        name: 'lök',
        originalLine: '2 stora lökar, hackade',
        quantity: '2',
        unit: 'st',
        size: 'stora',
        preparation: 'hackade',
      );
      final ing = RecipeIngredient.fromParsed(parsed);
      expect(ing.amount, 2);
      expect(ing.unit, 'st');
      expect(ing.name, 'lök');
      expect(ing.note, 'stora, hackade');
      expect(ing.raw, '2 stora lökar, hackade');
    });

    test('parses Swedish decimal comma ("1,5" → 1.5)', () {
      final ing = RecipeIngredient.fromParsed(
        ParsedIngredient.structured(
          name: 'mjölk',
          originalLine: '1,5 dl mjölk',
          quantity: '1,5',
          unit: 'dl',
        ),
      );
      expect(ing.amount, 1.5);
    });

    test('reads halves, fractions and the midpoint of a range', () {
      double? amountOf(String quantity) => RecipeIngredient.fromParsed(
        ParsedIngredient.structured(
          name: 'vaniljkräm',
          originalLine: '$quantity sats vaniljkräm',
          quantity: quantity,
        ),
      ).amount?.toDouble();

      expect(amountOf('½'), 0.5);
      expect(amountOf('2 ½'), 2.5);
      expect(amountOf('1,5'), 1.5);
      expect(amountOf('1/2'), 0.5);
      expect(amountOf('½–1'), 0.75);
      expect(amountOf('1–1½'), 1.25);
      expect(amountOf('1-1 ½'), 1.25);
    });

    test('a range keeps its midpoint as amount and the range in raw', () {
      final ing = RecipeIngredient.fromParsed(
        ParsedIngredient.structured(
          name: 'vitlöksklyftor',
          originalLine: '1-2 vitlöksklyftor',
          quantity: '1-2',
        ),
      );
      expect(ing.amount, 1.5);
      expect(ing.raw, '1-2 vitlöksklyftor');
      expect(ing.isStructured, isTrue);
    });

    test('a quantity in words yields null amount', () {
      final ing = RecipeIngredient.fromParsed(
        ParsedIngredient.structured(
          name: 'salt',
          originalLine: 'en nypa salt',
          quantity: 'en',
        ),
      );
      expect(ing.amount, isNull);
    });
  });

  group('serialization', () {
    test('toJson + fromJson round-trip preserves every field', () {
      const original = RecipeIngredient(
        amount: 2.5,
        unit: 'dl',
        name: 'vetemjöl',
        note: 'siktat',
        raw: '2,5 dl vetemjöl, siktat',
      );
      final restored = RecipeIngredient.fromJson(original.toJson());
      expect(restored, original);
    });

    test('rawOnly entry round-trips (null amount/unit/note omitted)', () {
      final original = RecipeIngredient.rawOnly('en nypa salt');
      final json = original.toJson();
      expect(json.containsKey('amount'), isFalse);
      expect(RecipeIngredient.fromJson(json), original);
    });

    test('listFromJson drops garbage entries instead of throwing', () {
      final result = RecipeIngredient.listFromJson([
        {'name': 'salt', 'raw': 'salt'},
        'not-a-map',
        42,
      ]);
      expect(result, hasLength(1));
      expect(result!.single.name, 'salt');
      expect(RecipeIngredient.listFromJson('not-a-list'), isNull);
      expect(RecipeIngredient.listFromJson(null), isNull);
    });
  });

  group('section field (ingredient sub-groups)', () {
    test('round-trips through toJson/fromJson', () {
      const original = RecipeIngredient(
        amount: 5,
        unit: 'dl',
        name: 'vetemjöl',
        raw: '5 dl vetemjöl',
        section: 'Deg',
      );
      final json = original.toJson();
      expect(json['section'], 'Deg');
      expect(RecipeIngredient.fromJson(json), original);
    });

    test(
      'sectionless entry omits the key (legacy docs stay byte-identical)',
      () {
        final json = RecipeIngredient.rawOnly('salt').toJson();
        expect(json.containsKey('section'), isFalse);
      },
    );

    test('blank/whitespace section from JSON normalizes to null — an empty '
        'heading must not create a phantom group', () {
      final restored = RecipeIngredient.fromJson({
        'name': 'salt',
        'raw': 'salt',
        'section': '   ',
      });
      expect(restored.section, isNull);
    });

    test('copyWithSection sets, clears, and normalizes', () {
      const entry = RecipeIngredient(name: 'salt', raw: 'salt');
      expect(entry.copyWithSection('Fyllning').section, 'Fyllning');
      expect(entry.copyWithSection(' Deg ').section, 'Deg');
      expect(entry.copyWithSection('').section, isNull);
      expect(
        entry.copyWithSection('Deg').copyWithSection(null).section,
        isNull,
        reason:
            'null must CLEAR, not keep — the copyWith ambiguity this '
            'dedicated method exists to avoid',
      );
    });

    test('fromParsed carries the parser section through', () {
      final ing = RecipeIngredient.fromParsed(
        ParsedIngredient(
          name: 'jäst',
          originalLine: '25 g jäst',
          confidence: ParseConfidence.high,
          quantity: '25',
          unit: 'g',
          section: 'Deg',
        ),
      );
      expect(ing.section, 'Deg');
    });

    test('fromParsed normalizes a blank parser section to null — an '
        'LLM-emitted whitespace section must not create a phantom group', () {
      final ing = RecipeIngredient.fromParsed(
        const ParsedIngredient(
          name: 'salt',
          originalLine: 'salt',
          confidence: ParseConfidence.medium,
          section: '  ',
        ),
      );
      expect(ing.section, isNull);
    });

    test('equality distinguishes section (same line, different group)', () {
      const inDeg = RecipeIngredient(
        name: 'socker',
        raw: 'socker',
        section: 'Deg',
      );
      const inFyllning = RecipeIngredient(
        name: 'socker',
        raw: 'socker',
        section: 'Fyllning',
      );
      expect(inDeg == inFyllning, isFalse);
      expect(
        inDeg,
        const RecipeIngredient(name: 'socker', raw: 'socker', section: 'Deg'),
      );
    });
  });

  group('RecipeCore integration', () {
    RecipeCore coreWith({List<RecipeIngredient>? structured}) => RecipeCore(
      id: 'r1',
      title: 'Pannkakor',
      description: '',
      ingredients: ['2,5 dl vetemjöl', '3 ägg'],
      structuredIngredients: structured,
      instructions: ['Vispa', 'Stek'],
      mealType: 'Middag',
    );

    final structured = [
      // One sectioned + one flat entry so both recipe-level round-trip tests
      // below also prove sections survive Firestore and JSON paths.
      const RecipeIngredient(
        amount: 2.5,
        unit: 'dl',
        name: 'vetemjöl',
        raw: '2,5 dl vetemjöl',
        section: 'Deg',
      ),
      const RecipeIngredient(amount: 3, name: 'ägg', raw: '3 ägg'),
    ];

    test('structured ingredients round-trip through toJson/fromJson', () {
      final restored = RecipeCore.fromJson(
        coreWith(structured: structured).toJson(),
      );
      expect(restored.structuredIngredients, structured);
    });

    test(
      'structured ingredients round-trip through fromMap (Firestore path)',
      () {
        final data = coreWith(structured: structured).toJson()
          ..remove('createdAt')
          ..remove('updatedAt');
        final restored = RecipeCore.fromMap('r1', data);
        expect(restored.structuredIngredients, structured);
      },
    );

    test('legacy doc without the field deserializes to null (no throw)', () {
      final data = coreWith().toJson();
      expect(data.containsKey('structuredIngredients'), isFalse);
      final restored = RecipeCore.fromJson(data);
      expect(restored.structuredIngredients, isNull);
    });

    test('dataChecksum is byte-identical with and without structured data', () {
      // The checksum guards the user-visible content (raw strings); the
      // derived structured form must not invalidate existing checksums.
      final without = coreWith()..updateChecksum();
      final with_ = coreWith(structured: structured)..updateChecksum();
      expect(with_.dataChecksum, without.dataChecksum);
    });
  });

  group('Recipe.structuredIngredients (alignment-validated getter)', () {
    Recipe recipeWith({
      required List<String> ingredients,
      List<RecipeIngredient>? structured,
    }) => Recipe(
      core: RecipeCore(
        id: 'r1',
        title: 'T',
        description: '',
        ingredients: ingredients,
        structuredIngredients: structured,
        instructions: const ['x'],
        mealType: 'Middag',
      ),
      type: RecipeType.personal,
    );

    test('returns stored data when aligned with the ingredient strings', () {
      final structured = [
        const RecipeIngredient(
          amount: 2,
          unit: 'dl',
          name: 'mjöl',
          raw: '2 dl mjöl',
        ),
      ];
      final recipe = recipeWith(
        ingredients: ['2 dl mjöl'],
        structured: structured,
      );
      expect(recipe.structuredIngredients, same(structured));
    });

    test('falls back to raw-only when free-text was edited after import', () {
      final recipe = recipeWith(
        ingredients: ['4 dl mjöl'], // edited — no longer matches raw below
        structured: [
          const RecipeIngredient(
            amount: 2,
            unit: 'dl',
            name: 'mjöl',
            raw: '2 dl mjöl',
          ),
        ],
      );
      final effective = recipe.structuredIngredients;
      expect(effective.single.raw, '4 dl mjöl');
      expect(
        effective.single.amount,
        isNull,
        reason: 'stale amount (2) must never be served for the edited line',
      );
    });

    test('legacy recipe (no structured data) yields raw-only entries', () {
      final recipe = recipeWith(ingredients: ['salt', 'peppar']);
      final effective = recipe.structuredIngredients;
      expect(effective, hasLength(2));
      expect(effective.map((i) => i.raw), ['salt', 'peppar']);
      expect(effective.every((i) => !i.isStructured), isTrue);
    });
  });

  group('ingredientId (registry link)', () {
    const linked = RecipeIngredient(
      amount: 2,
      unit: 'dl',
      name: 'mellanmjölk',
      raw: '2 dl mellanmjölk',
      ingredientId: 'milk',
    );

    test('round-trips through toJson/fromJson', () {
      final json = linked.toJson();
      expect(json['ingredientId'], 'milk');
      expect(RecipeIngredient.fromJson(json).ingredientId, 'milk');
    });

    test(
      'an unlinked line omits the key (legacy docs stay byte-identical)',
      () {
        expect(
          RecipeIngredient.rawOnly('salt').toJson().containsKey('ingredientId'),
          isFalse,
        );
      },
    );

    test('withIngredientId sets and clears, leaving the rest of the line', () {
      const bare = RecipeIngredient(
        amount: 1,
        unit: 'st',
        name: 'lök',
        note: 'hackad',
        raw: '1 hackad lök',
        section: 'Sås',
      );
      final set = bare.withIngredientId('onion');
      expect(set.ingredientId, 'onion');
      expect(set.copyWithSection('Sås'), set);
      expect(set.withIngredientId(null), bare);
    });

    test('copyWithSection keeps the id', () {
      expect(linked.copyWithSection('Deg').ingredientId, 'milk');
    });

    test('lines differing only in id are not equal', () {
      expect(linked.withIngredientId('oat-milk'), isNot(linked));
      expect(linked.withIngredientId(null), isNot(linked));
      expect(linked.withIngredientId('milk'), linked);
      expect(linked.withIngredientId('milk').hashCode, linked.hashCode);
    });
  });

  group('ParsedRecipe → import wire-through shape', () {
    test('fromParsed list is index-aligned with the originalLine strings', () {
      // Mirrors url_import_strategy._convertParsedRecipeToImportResult:
      // ingredients[i] = parsed[i].originalLine AND structured[i].raw must
      // match — otherwise the alignment getter would discard the data.
      final parsedList = [
        ParsedIngredient.structured(
          name: 'mjöl',
          originalLine: '2 dl mjöl',
          quantity: '2',
          unit: 'dl',
        ),
        ParsedIngredient.simple('en nypa salt'),
      ];
      final strings = parsedList.map((p) => p.originalLine).toList();
      final structured = parsedList.map(RecipeIngredient.fromParsed).toList();
      for (var i = 0; i < strings.length; i++) {
        expect(structured[i].raw, strings[i]);
      }
      expect(structured[0].amount, 2);
      expect(structured[1].isStructured, isFalse);
    });
  });
}
