/// BUT-2483: the reading a recipe keeps with the household's own answers reads
/// back exactly or not at all, and stays out of every copy made for others.
library;

import 'package:butlery/models/household.dart';
import 'package:butlery/models/ingredient_meanings.dart';
import 'package:butlery/models/realtime/realtime_recipe.dart';
import 'package:butlery/models/recipe/recipe_factory.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/household_tag_result.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/offline/queued_recipe_copy.dart';
import 'package:flutter_test/flutter_test.dart';

const _household = HouseholdTagResult(
  answers: {'zhoug': 'koriander#0123456789abcdef'},
  coverage: 1,
  allergenStatus: {'mjölk': TriState.free, 'soja': TriState.unknown},
  dietaryStatus: {'vegansk': TriState.free},
);

TagResult _result([HouseholdTagResult? household = _household]) => TagResult(
  tags: const {'middag'},
  allergenStatus: const {'mjölk': TriState.unknown},
  dietaryStatus: const {'vegansk': TriState.unknown},
  coverage: 0.5,
  unknownIngredients: const ['zhoug'],
  generatedAt: DateTime.utc(2026, 12),
  generatorVersion: 'test',
  household: household,
);

Recipe _recipe() => Recipe.personal(
  title: 'Rätt',
  description: '',
  ingredients: const ['2 msk zhoug'],
  instructions: const ['Blanda.'],
  mealType: 'middag',
  portions: 4,
  timeMinutes: 10,
).copyWith(createdBy: 'owner', tagResult: _result());

void main() {
  group('round trip', () {
    test('Firestore and JSON', () {
      expect(TagResult.fromFirestore(_result().toFirestore()), _result());
      expect(TagResult.fromJson(_result().toJson()), _result());
      expect(
        TagResult.fromFirestore(_result().toFirestore()).household,
        _household,
      );
    });

    test('a result without it writes no key', () {
      expect(_result(null).toFirestore(), isNot(contains('household')));
      expect(_result(null).toJson()['household'], isNull);
    });

    test('equality, hash and copies follow it', () {
      expect(_result(), isNot(_result(null)));
      expect(_result().hashCode, _result().hashCode);
      final other = _result(
        const HouseholdTagResult(
          answers: {'zhoug': 'persilja#0123456789abcdef'},
          coverage: 1,
          allergenStatus: {'mjölk': TriState.free, 'soja': TriState.unknown},
          dietaryStatus: {'vegansk': TriState.free},
        ),
      );
      expect(_result(), isNot(other));
      expect(_result().copyWith(coverage: 0.4).household, _household);
      expect(_result().withoutHousehold(), _result(null));
    });
  });

  test('a damaged reading is none', () {
    final whole = _household.toFirestore();
    expect(HouseholdTagResult.fromFirestore(whole), _household);
    for (final damaged in <Object?>[
      null,
      'x',
      const <String, dynamic>{},
      {...whole, 'answers': const <String, dynamic>{}},
      {
        ...whole,
        'answers': {'zhoug': 1},
      },
      {
        ...whole,
        'answers': {
          for (var i = 0; i <= kMaxHouseholdAnswers; i++) 'k$i': 'x#0',
        },
      },
      {...whole, 'coverage': 1.5},
      {...whole, 'coverage': '1'},
      {...whole, 'coverage': double.nan},
      {...whole}..remove('allergenStatus'),
      {
        ...whole,
        'dietaryStatus': ['x'],
      },
    ]) {
      expect(HouseholdTagResult.fromFirestore(damaged), isNull);
    }
    final unreadable = HouseholdTagResult.fromFirestore({
      ...whole,
      'allergenStatus': {'mjölk': 'maybe'},
    });
    expect(unreadable?.allergenStatus['mjölk'], isNot(TriState.free));
  });

  group('copies for other people leave it out', () {
    HouseholdTagResult? of(Recipe r) => r.tagResult?.household;

    test('a menu dish', () {
      final dish = _recipe().toMenuDish();
      expect(dish['tagResult'], isA<Map<String, dynamic>>());
      expect(dish['tagResult'], isNot(contains('household')));
    });

    test('a copy someone else saves', () {
      final copy = RecipeFactory.createPersonalCopy(
        _recipe(),
        newOwnerId: 'other',
      );
      expect(copy.tagResult, isNotNull);
      expect(of(copy), isNull);
    });

    test('a live recipe', () {
      final live = RealtimeRecipe.fromRecipe(
        recipe: _recipe(),
        ownerId: 'owner',
        ownerDisplayName: 'Malin',
      );
      expect(of(live.createPersonalCopy(newOwnerId: 'other')), isNull);
      // A suggestion to someone's recipe is this map too.
      final sent = (live.toFirestore()['recipe'] as Map)['core'] as Map;
      expect(sent['tagResult'], isA<Map<String, dynamic>>());
      expect(sent['tagResult'], isNot(contains('household')));
    });

    test('an offline copy, but not the owner\'s own', () {
      Map<String, dynamic>? tagsFor(String userId) {
        final json = ownCopyOfRecipeJson(
          _recipe().toJson(),
          id: 'new',
          userId: userId,
        );
        return (json['core'] as Map)['tagResult'] as Map<String, dynamic>?;
      }

      expect(tagsFor('other'), isNotNull);
      expect(tagsFor('other')!['household'], isNull);
      expect(tagsFor('owner')!['household'], isNotNull);
    });
  });

  group('the household keeps the answers', () {
    final stored = {
      'name': 'Hemma',
      'members': const <Object>[],
      'createdBy': 'u1',
      'ingredientMeanings': {
        'zhoug': 'koriander',
        'Fel nyckel': 'onion',
        'id_med_snedstreck': 'a/b',
        'fel_typ': 7,
      },
    };

    test('and drops an entry the rules would refuse', () {
      final h = Household.fromMap('h', stored);
      expect(h.ingredientMeanings, {'zhoug': 'koriander'});
      expect(h.copyWith(name: 'Nytt').ingredientMeanings, {
        'zhoug': 'koriander',
      });
      expect(Household.fromJson(h.toJson()).ingredientMeanings, {
        'zhoug': 'koriander',
      });
    });

    test('and never writes them back', () {
      expect(
        Household.fromMap('h', stored).toFirestore(),
        isNot(contains('ingredientMeanings')),
      );
      expect(IngredientMeanings.read('x'), isEmpty);
    });
  });
}
