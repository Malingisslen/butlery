/// "Ger 20 bullar" (Malin 2026-12-24): a recipe has a portion count or a yield,
/// never both, and the yield follows the recipe through every copy.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/realtime/realtime_recipe.dart';
import 'package:butlery/models/realtime/recipe_serialization.dart' as realtime;
import 'package:butlery/models/recipe/recipe_factory.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/models/shared_recipe.dart';

Recipe _buns({int? portions, String? yieldText = '20 bullar'}) => Recipe(
  core: RecipeCore(
    id: 'buns',
    title: 'Kanelbullar',
    description: '',
    ingredients: const ['5 dl mjöl'],
    instructions: const ['Baka'],
    mealType: 'Bakning',
    portions: portions,
    yieldText: yieldText,
    createdBy: 'owner',
  ),
  type: RecipeType.personal,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a portion count or a yield, never both', () {
    test('portions win when both are given', () {
      expect(_buns(portions: 4).yieldText, isNull);
      expect(_buns(portions: 0).yieldText, '20 bullar');
    });

    test('a "Ger" typed in the field is not kept twice', () {
      expect(_buns(yieldText: 'Ger 20 bullar').yieldText, '20 bullar');
      expect(_buns(yieldText: 'ger: 5 dl').yieldText, '5 dl');
      expect(_buns(yieldText: 'Ger ').yieldText, isNull);
      expect(_buns(yieldText: 'gerbeller').yieldText, 'gerbeller');
    });

    test('setting portions drops the yield for good', () {
      final counted = _buns().copyWith(portions: 6);
      expect(counted.yieldText, isNull);
      expect(counted.copyWith(portions: null).yieldText, isNull);
    });

    test('a yield is written once the portions are cleared', () {
      final made = _buns(
        portions: 4,
      ).copyWith(portions: null, yieldText: '1 kaka');
      expect(made.portions, isNull);
      expect(made.yieldText, '1 kaka');
    });
  });

  test('is tidied, capped and never empty', () {
    expect(_buns(yieldText: '  20 \n bullar ').yieldText, '20 bullar');
    expect(_buns(yieldText: '   ').yieldText, isNull);
    expect(
      _buns(yieldText: 'b' * 200).yieldText,
      hasLength(RecipeCore.maxYieldLength),
    );
  });

  test('another change leaves it, and it can be cleared', () {
    expect(_buns().copyWith(title: 'Bullar').yieldText, '20 bullar');
    expect(_buns().copyWith(yieldText: null).yieldText, isNull);
  });

  final copies = <String, String? Function()>{
    'the device copy': () =>
        RecipeCore.fromJson(_buns().core.toJson()).yieldText,
    'the stored document': () =>
        RecipeCore.fromMap('buns', _buns().core.toFirestore()).yieldText,
    'a shared recipe snapshot': () => SharedRecipe.fromMap('s1', {
      'recipeSnapshot': _buns().core.toJson(),
    }).recipe!.yieldText,
    'a shared menu snapshot': () => SharedMenu.fromMap('m1', {
      'menuSnapshot': {
        'Måndag': [_buns().core.toJson()],
      },
    }).menuSnapshot.values.single.single.yieldText,
    'the realtime form': () => realtime.RecipeSerialization.deserializeRecipe(
      realtime.RecipeSerialization.serializeRecipe(_buns()),
      'x',
    ).yieldText,
    'a personal copy': () => RecipeFactory.createPersonalCopy(
      _buns(),
      newOwnerId: 'other',
    ).yieldText,
    'a saved copy': () => RecipeFactory.newPersonalFrom(
      _buns(),
      ownerId: 'other',
      id: 'new',
    ).yieldText,
    'a personal copy of a live recipe': () => RealtimeRecipe(
      id: 'rt1',
      ownerId: 'owner',
      ownerDisplayName: 'Anna',
      participants: const {},
      lastEditedBy: 'owner',
      lastEditedByDisplayName: 'Anna',
      recipe: _buns(),
    ).createPersonalCopy(newOwnerId: 'other').yieldText,
  };
  for (final MapEntry(key: name, value: read) in copies.entries) {
    test('$name keeps it', () => expect(read(), '20 bullar'));
  }

  test('every recipe built field by field from another carries it', () {
    final carriesPortions = RegExp(r'portions:\s*[\w.!?]*\.portions\s*,');
    var seen = 0;
    final losing = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final call in RegExp(r'\bRecipeCore\(').allMatches(source)) {
        var depth = 1;
        var end = call.end;
        while (depth > 0 && end < source.length) {
          final char = source[end++];
          if (char == '(') depth++;
          if (char == ')') depth--;
        }
        final arguments = source.substring(call.end, end);
        if (!carriesPortions.hasMatch(arguments)) continue;
        seen++;
        if (!arguments.contains('yieldText:')) losing.add(file.path);
      }
    }
    expect(seen, greaterThan(3)); // the pattern still finds them
    expect(losing, isEmpty);
  });
}
