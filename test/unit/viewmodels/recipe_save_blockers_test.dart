/// Spara is refused only with a reason the form names: `isValid` is false
/// exactly when `saveBlockers` lists something, and a refused row is named
/// with its index (helhetstest omgång 1: an imported step over 500 characters
/// or with a filtered word stopped the save with no word about which).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';

import 'package:butlery/models/recipe/recipe_factory.dart';
import 'package:butlery/services/moderation/content_filter_service.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_save_blocker.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_save_blockers.dart';

String? _noFilter(String? _) => null;
String? _flagsFan(String? v) => (v ?? '').contains('fan') ? 'nej' : null;

List<RecipeSaveBlocker> _blockers({
  String title = 'Soppa',
  List<String> ingredients = const ['1 lök'],
  List<String> steps = const ['Koka.'],
  String description = '',
  bool consistent = true,
  bool stepsOptional = false,
}) => recipeSaveBlockers(
  title: title,
  description: description,
  titleCleanCheck: _flagsFan,
  descriptionCleanCheck: _flagsFan,
  ingredients: ingredients,
  steps: steps,
  ingredientCleanCheck: _flagsFan,
  stepCleanCheck: _flagsFan,
  bookkeepingConsistent: () => consistent,
  stepsOptional: stepsOptional,
);

void main() {
  group('recipeSaveBlockers', () {
    test('a complete recipe has none', () {
      expect(_blockers(), isEmpty);
    });

    test('each cause is named, a row cause with its index', () {
      expect(_blockers(title: ' '), [RecipeSaveBlocker.title]);
      expect(_blockers(ingredients: const ['', ' ']), [
        RecipeSaveBlocker.ingredients,
      ]);
      expect(_blockers(steps: const ['']), [RecipeSaveBlocker.instructions]);
      expect(_blockers(ingredients: ['1 lök', 'x' * 201]), [
        const RecipeSaveBlocker.ingredientTooLong(1),
      ]);
      expect(_blockers(ingredients: const ['1 fan lök']), [
        const RecipeSaveBlocker.ingredientNotAllowed(0),
      ]);
      expect(_blockers(steps: ['Koka.', '', 'x' * 501]), [
        const RecipeSaveBlocker.stepTooLong(2),
      ]);
      expect(_blockers(steps: const ['Sätt på fan.']), [
        const RecipeSaveBlocker.stepNotAllowed(0),
      ]);
    });

    test('a recipe that came without steps needs none, but a step typed there '
        'is still checked (BUT-2609)', () {
      expect(_blockers(steps: const [''], stepsOptional: true), isEmpty);
      expect(_blockers(steps: ['x' * 501], stepsOptional: true), [
        const RecipeSaveBlocker.stepTooLong(0),
      ]);
    });

    test('rows exactly at the limit pass', () {
      expect(
        _blockers(ingredients: ['x' * 200], steps: ['x' * 500]),
        isEmpty,
      );
    });

    test('a title or description the form refuses is named', () {
      expect(_blockers(title: 'Ål'), [RecipeSaveBlocker.titleTooShort]);
      expect(_blockers(title: 'x' * 101), [RecipeSaveBlocker.titleTooLong]);
      expect(_blockers(title: 'Fin fan'), [RecipeSaveBlocker.titleNotAllowed]);
      expect(_blockers(description: 'x' * 501), [
        RecipeSaveBlocker.descriptionTooLong,
      ]);
      expect(_blockers(description: 'fan vad gott'), [
        RecipeSaveBlocker.descriptionNotAllowed,
      ]);
      expect(_blockers(title: 'x' * 100, description: 'x' * 500), isEmpty);
    });

    test('internal is named when nothing typed is wrong', () {
      expect(_blockers(consistent: false), [RecipeSaveBlocker.internal]);
      // Something the user can fix comes first; internal waits.
      expect(_blockers(title: '', consistent: false), [
        RecipeSaveBlocker.title,
      ]);
    });

    test('the row rule is the one the field validators use', () {
      expect(
        recipeRowProblem('x' * 201, maxLength: 200, cleanCheck: _noFilter),
        RecipeRowProblem.tooLong,
      );
      expect(
        recipeRowProblem('fan', maxLength: 200, cleanCheck: _flagsFan),
        RecipeRowProblem.notAllowed,
      );
      expect(
        recipeRowProblem('lök', maxLength: 200, cleanCheck: _flagsFan),
        isNull,
      );
    });
  });

  group('RecipeFormState', () {
    // The form reaches the content filter through the production locator,
    // which the test locator leaves empty.
    setUpAll(() async {
      ServiceLocator.reset();
      ServiceLocator.initialize(DIContainer());
      await GetIt.instance.reset();
      GetIt.instance.registerSingleton<ContentFilterService>(
        ContentFilterService(),
      );
    });

    tearDownAll(() async {
      await GetIt.instance.reset();
      ServiceLocator.reset();
    });

    // The word filter only applies to a recipe that is shown on the profile
    // or shared, so those cases load the recipe as an edit, not a template.
    RecipeFormState stateWith({
      List<String> ingredients = const ['1 lök'],
      List<String> steps = const ['Koka.'],
      bool onProfile = false,
    }) {
      final recipe = RecipeFactory.createPersonal(
        title: 'Soppa',
        description: '',
        ingredients: ingredients,
        instructions: steps,
        mealType: 'Middag',
      );
      return RecipeFormState(
        initialRecipe: onProfile
            ? recipe.copyWith(showOnProfile: true)
            : recipe,
        isTemplate: !onProfile,
      );
    }

    final cases = <String, (RecipeFormState Function(), RecipeSaveBlocker?)>{
      'complete': (() => stateWith(), null),
      'ingredient too long': (
        () => stateWith(ingredients: ['1 lök', 'x' * 201]),
        const RecipeSaveBlocker.ingredientTooLong(1),
      ),
      'step too long': (
        () => stateWith(steps: ['Koka.', 'x' * 501]),
        const RecipeSaveBlocker.stepTooLong(1),
      ),
      'step with a filtered word': (
        () => stateWith(
          onProfile: true,
          steps: const ['Preheat oven to 180°C (both fuck and standard).'],
        ),
        const RecipeSaveBlocker.stepNotAllowed(0),
      ),
      'a mild word in a shared recipe is no blocker': (
        () => stateWith(
          onProfile: true,
          steps: const ['Preheat oven to 180°C (both fan and standard).'],
        ),
        null,
      ),
    };

    test('a recipe opened without steps saves without them, a new one does '
        'not (BUT-2609)', () {
      final recipe = RecipeFactory.createPersonal(
        title: 'Soppa',
        description: '',
        ingredients: const ['1 lök', '1 dl grädde'],
        instructions: const [],
        mealType: 'Middag',
      );
      for (final isTemplate in [true, false]) {
        final state = RecipeFormState(
          initialRecipe: recipe,
          isTemplate: isTemplate,
        );
        addTearDown(state.dispose);
        expect(state.saveBlockers, isEmpty, reason: 'template: $isTemplate');
        expect(state.createRecipe().instructions, isEmpty);
      }

      final written = RecipeFormState();
      addTearDown(written.dispose);
      expect(written.saveBlockers, contains(RecipeSaveBlocker.instructions));

      final emptied = stateWith();
      addTearDown(emptied.dispose);
      emptied.instructionsManager.updateItems(['']);
      expect(emptied.saveBlockers, contains(RecipeSaveBlocker.instructions));
    });

    test('an imported description is clipped, a saved one is not', () {
      final recipe = RecipeFactory.createPersonal(
        title: 'Soppa',
        description: 'x' * 505,
        ingredients: const ['1 lök'],
        instructions: const ['Koka.'],
        mealType: 'Middag',
      );
      final imported = RecipeFormState(
        initialRecipe: recipe,
        isTemplate: true,
      );
      addTearDown(imported.dispose);
      expect(imported.saveBlockers, isEmpty);

      final saved = RecipeFormState(initialRecipe: recipe);
      addTearDown(saved.dispose);
      expect(saved.saveBlockers, [RecipeSaveBlocker.descriptionTooLong]);
    });

    test('a filtered word in a shared title or description is named', () {
      final recipe = RecipeFactory.createPersonal(
        title: 'Fuck soppa',
        description: 'Fuck vad gott',
        ingredients: const ['1 lök'],
        instructions: const ['Koka.'],
        mealType: 'Middag',
      ).copyWith(showOnProfile: true);
      final state = RecipeFormState(initialRecipe: recipe);
      addTearDown(state.dispose);
      expect(state.saveBlockers, [
        RecipeSaveBlocker.titleNotAllowed,
        RecipeSaveBlocker.descriptionNotAllowed,
      ]);
    });

    for (final c in cases.entries) {
      test('${c.key}: the refused row is named', () {
        final state = c.value.$1();
        addTearDown(state.dispose);

        final expected = c.value.$2;
        expect(
          state.saveBlockers,
          expected == null ? isEmpty : contains(expected),
        );

        // Independent of the builder: every row a field validator refuses
        // is named.
        final iv = state.ingredientsManager.validator!;
        final sv = state.instructionsManager.validator!;
        final ingredients = state.ingredientsManager.values;
        final steps = state.instructionsManager.values;
        for (var i = 0; i < ingredients.length; i++) {
          if (ingredients[i].trim().isEmpty || iv(ingredients[i]) == null) {
            continue;
          }
          expect(
            state.saveBlockers.where((b) => !b.isStep && b.index == i),
            isNotEmpty,
            reason: 'ingredient $i',
          );
        }
        for (var i = 0; i < steps.length; i++) {
          if (steps[i].trim().isEmpty || sv(steps[i]) == null) continue;
          expect(
            state.saveBlockers.where((b) => b.isStep && b.index == i),
            isNotEmpty,
            reason: 'step $i',
          );
        }
      });
    }
  });
}
