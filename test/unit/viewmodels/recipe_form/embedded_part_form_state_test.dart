import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/embedded_part_baker.dart';
import 'package:butlery/viewmodels/recipe_form/embedded_part_form_state.dart';
import 'package:butlery/viewmodels/recipe_form/ingredient_section_state.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';

/// Baking a recipe into a dish in the editor (BUT-2518/2519 del 4): where the
/// rows land, what a save writes, and that the menu actions never lose a
/// missing part.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final potAuFeu = RecipeFactory.build(
    id: 'pot',
    title: 'Pot au feu',
    ingredients: ['800 g högrev', '2 morötter', '1 bit rotselleri'],
    instructions: ['Koka köttet', 'Sjud med grönsakerna'],
  );
  final vaniljkram = RecipeFactory.build(
    id: 'van',
    title: 'Vaniljkräm',
    ingredients: ['3 dl mjölk', '2 äggulor'],
    instructions: ['Värm mjölken'],
  );

  Recipe dillkott({List<EmbeddedPart>? parts}) => RecipeFactory.build(
    id: 'dish',
    title: 'Dillkött',
    ingredients: ['2 msk ättika', '1 knippe dill'],
    instructions: ['Red av spadet'],
  ).copyWith(embeddedParts: parts);

  const missing = EmbeddedPart(
    heading: 'Sås',
    sourceTitle: 'Dillsås',
    status: EmbeddedPartStatus.missing,
  );

  late RecipeFormState form;

  setUpAll(() async => TestServiceLocator.initialize());
  tearDown(() {
    try {
      form.dispose();
    } catch (_) {}
  });

  PartEditFailure? bake(
    Recipe original, {
    double scale = 1,
    Set<int>? out,
    String dish = 'Dillkött',
  }) => form.editParts(
    (p) => p.bakeIn(
      original,
      scale: scale,
      dishHeading: dish,
      excluded: out ?? const {},
    ),
  );

  String headingId(String label) =>
      form.ingredientSectionState.headingIds.firstWhere(
        (id) => form.ingredientSectionState.headingController(id).text == label,
      );

  group('bakeIn', () {
    test('puts the part first and gives the dish rows their own heading', () {
      form = RecipeFormState(initialRecipe: dillkott());

      expect(bake(potAuFeu, out: {2}), isNull);
      final saved = form.createRecipe();

      expect(saved.ingredients, [
        '800 g högrev',
        '2 morötter',
        '2 msk ättika',
        '1 knippe dill',
      ]);
      expect(saved.core.structuredIngredients!.map((e) => e.section), [
        'Pot au feu',
        'Pot au feu',
        'Dillkött',
        'Dillkött',
      ]);
      expect(saved.instructions, [
        'Koka köttet',
        'Sjud med grönsakerna',
        'Red av spadet',
      ]);
      expect(saved.core.instructionSections, [
        'Pot au feu',
        'Pot au feu',
        'Dillkött',
      ]);
      final part = saved.core.embeddedParts!.single;
      expect(part.heading, 'Pot au feu');
      expect(part.sourceRecipeId, 'pot');
      expect(part.status, EmbeddedPartStatus.ready);
      // The deselected row is still in the copy of the original, so a later
      // update can tell the user removed it.
      expect(part.sourceIngredients, contains('1 bit rotselleri'));
    });

    test('a half batch is read back as half the amount', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(potAuFeu, scale: 0.5);

      final first = form.createRecipe().core.structuredIngredients!.first;
      expect(first.amount, 400);
      expect(first.unit, 'g');
    });

    test('a second part goes after the first, not before it', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(potAuFeu);
      bake(vaniljkram);

      final sections = form
          .createRecipe()
          .core
          .structuredIngredients!
          .map((e) => e.section)
          .toSet()
          .toList();
      expect(sections, ['Pot au feu', 'Vaniljkräm', 'Dillkött']);
    });

    test('a heading name already in the dish gets a number', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(potAuFeu, dish: 'Pot au feu');

      final saved = form.createRecipe();
      expect(saved.core.embeddedParts!.single.heading, 'Pot au feu 2');
      expect(saved.core.structuredIngredients!.last.section, 'Pot au feu');
    });

    test('nothing ticked bakes nothing in', () {
      form = RecipeFormState(initialRecipe: dillkott());
      expect(bake(potAuFeu, out: {0, 1, 2}), PartEditFailure.nothingSelected);
      expect(form.createRecipe().core.embeddedParts, isNull);
    });

    test('past the heading cap nothing changes', () {
      form = RecipeFormState(initialRecipe: dillkott());
      while (form.ingredientSectionState.headingCount <
          IngredientSectionState.maxHeadings - 1) {
        form.addIngredientHeading();
      }
      final before = form.ingredients;

      expect(bake(potAuFeu), PartEditFailure.headingCap);
      expect(form.ingredients, before);
      expect(form.parts.current, isNull);
    });
  });

  group('the part follows its heading row', () {
    test('a renamed heading renames the part and its step heading', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(potAuFeu);
      form.ingredientSectionState
              .headingController(headingId('Pot au feu'))
              .text =
          'Buljong';

      final saved = form.createRecipe();
      expect(saved.core.embeddedParts!.single.heading, 'Buljong');
      expect(saved.core.instructionSections!.first, 'Buljong');
    });

    test('removing the heading forgets the part', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(potAuFeu);
      form.removeIngredientHeading(headingId('Pot au feu'));

      expect(form.createRecipe().core.embeddedParts, isNull);
    });

    test('a saved dish reopens with its part tied to the heading', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(potAuFeu);
      final saved = form.createRecipe();
      form.dispose();

      form = RecipeFormState(initialRecipe: saved);
      final part = form.parts.partAt(headingId('Pot au feu'));
      expect(part?.sourceRecipeId, 'pot');
      expect(form.parts.stepHeadingOf(headingId('Pot au feu')), isNotNull);
    });

    test(
      'a restored draft keeps the part and its ingredient heading',
      () async {
        form = RecipeFormState(initialRecipe: dillkott());
        bake(potAuFeu);
        final data = form.serializeFormData();
        form.dispose();

        SharedPreferences.setMockInitialValues({
          'recipe_draft_d1': jsonEncode(data),
        });
        form = RecipeFormState();
        expect(await form.loadFromDraft('d1'), isTrue);

        expect(
          form.parts.partAt(headingId('Pot au feu'))?.sourceRecipeId,
          'pot',
        );
        expect(
          form.createRecipe().core.structuredIngredients!.first.section,
          'Pot au feu',
        );
      },
    );
  });

  test('a draft with no parts keeps a missing part it never saw', () async {
    form = RecipeFormState(initialRecipe: dillkott());
    final data = form.serializeFormData();
    expect(data['embeddedParts'], isEmpty);
    form.dispose();

    SharedPreferences.setMockInitialValues({
      'recipe_draft_d2': jsonEncode(data),
    });
    form = RecipeFormState(initialRecipe: dillkott(parts: const [missing]));
    expect(await form.loadFromDraft('d2'), isTrue);
    expect(
      form.createRecipe().core.embeddedParts!.single.toMap(),
      missing.toMap(),
    );
  });

  test('the signal of a food left unread stays through the form and an older '
      'draft', () async {
    const unread = [EmbeddedPart.unreadFood];
    form = RecipeFormState(initialRecipe: dillkott(parts: unread));
    expect(form.createRecipe().hasMissingParts, isTrue);
    form.dispose();

    form = RecipeFormState(initialRecipe: dillkott());
    final data = form.serializeFormData();
    form.dispose();
    SharedPreferences.setMockInitialValues({
      'recipe_draft_d3': jsonEncode(data),
    });
    form = RecipeFormState(initialRecipe: dillkott(parts: unread));
    expect(await form.loadFromDraft('d3'), isTrue);
    expect(
      form.createRecipe().core.embeddedParts!.single.status,
      EmbeddedPartStatus.unread,
    );
  });

  group('menu', () {
    test('change amount rescales the rows', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(potAuFeu);
      final id = headingId('Pot au feu');

      expect(form.editParts((p) => p.changeScale(id, 2)), isNull);
      final saved = form.createRecipe();
      expect(saved.ingredients.first, '1,6 kg högrev');
      expect(saved.core.embeddedParts!.single.scale, 2);
    });

    test('change amount from a half batch reads the original again', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(potAuFeu, scale: 0.5);
      final id = headingId('Pot au feu');

      expect(form.editParts((p) => p.changeScale(id, 1)), isNull);
      expect(
        form.createRecipe().ingredients.take(3),
        potAuFeu.ingredients,
      );
    });

    test('update at a half batch brings the new row in at half', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(potAuFeu, scale: 0.5);
      final changed = potAuFeu.copyWith(
        ingredients: [...potAuFeu.ingredients, '4 dl buljong'],
      );
      form.editParts(
        (p) => p.updateFromOriginal(
          headingId('Pot au feu'),
          changed,
          dishHeading: 'Dillkött',
        ),
      );

      expect(form.createRecipe().ingredients.take(4), [
        ...EmbeddedPartBaker.scaleLines(potAuFeu.ingredients, from: 1, to: 0.5),
        '2 dl buljong',
      ]);
    });

    test('remove still takes the steps after the steps were reordered', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(potAuFeu);
      form.ingredientSectionState
              .headingController(headingId('Pot au feu'))
              .text =
          'Buljong';
      form.reorderInstructionLine(0, 2);
      form.editParts((p) {
        p.removePart(headingId('Buljong'));
        return null;
      });

      expect(form.createRecipe().instructions, ['Red av spadet']);
    });

    test('remove takes the heading, rows and steps', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(potAuFeu);
      form.editParts((p) {
        p.removePart(headingId('Pot au feu'));
        return null;
      });

      final saved = form.createRecipe();
      expect(saved.ingredients, ['2 msk ättika', '1 knippe dill']);
      expect(saved.instructions, ['Red av spadet']);
      expect(saved.core.embeddedParts, isNull);
      expect(form.ingredients.last, '', reason: 'the empty last line stays');
    });

    test('make plain keeps the rows and forgets the original', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(potAuFeu);
      form.editParts((p) {
        p.makePlain(headingId('Pot au feu'));
        return null;
      });

      final saved = form.createRecipe();
      expect(saved.ingredients.first, '800 g högrev');
      expect(saved.core.structuredIngredients!.first.section, 'Pot au feu');
      expect(saved.core.embeddedParts, isNull);
    });

    test('update brings the original in and keeps removed rows out', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(potAuFeu, out: {2});
      final changed = potAuFeu.copyWith(
        ingredients: [
          '800 g högrev',
          '3 morötter',
          '1 bit rotselleri',
          '1 lagerblad',
        ],
      );
      final id = headingId('Pot au feu');
      expect(form.parts.isUpToDate(id, changed), isFalse);

      expect(
        form.editParts(
          (p) => p.updateFromOriginal(id, changed, dishHeading: 'Dillkött'),
        ),
        isNull,
      );
      final saved = form.createRecipe();
      expect(saved.ingredients, [
        '800 g högrev',
        '3 morötter',
        '1 lagerblad',
        '2 msk ättika',
        '1 knippe dill',
      ]);
      expect(form.parts.isUpToDate(id, changed), isTrue);
      expect(
        saved.core.embeddedParts!.single.sourceFingerprint,
        EmbeddedPartBaker.fingerprintOf(changed),
      );
    });
  });

  group('a missing part', () {
    test('survives a bake-in and a removal, and has no menu', () {
      form = RecipeFormState(initialRecipe: dillkott(parts: const [missing]));
      bake(potAuFeu);
      form.editParts((p) {
        p.removePart(headingId('Pot au feu'));
        return null;
      });

      expect(
        form.ingredientSectionState.headingIds.map(form.parts.partAt),
        everyElement(isNull),
      );
      final saved = form.createRecipe();
      expect(saved.core.embeddedParts!.single.isMissing, isTrue);
      expect(saved.hasMissingParts, isTrue);
    });

    test('is not tied to a plain heading with the same name', () {
      form = RecipeFormState(
        initialRecipe: dillkott(parts: const [missing]).copyWith(
          ingredients: ['1 dl grädde'],
          structuredIngredients: null,
        ),
      );
      form.addIngredientHeading();
      final id = form.ingredientSectionState.headingIds.single;
      form.ingredientSectionState.headingController(id).text = 'Sås';
      form.removeIngredientHeading(id);

      expect(form.createRecipe().core.embeddedParts!.single.isMissing, isTrue);
    });

    test('is not tied to a heading of its name the dish was loaded with', () {
      form = RecipeFormState(
        initialRecipe: dillkott(parts: const [missing]).copyWith(
          structuredIngredients: [
            RecipeIngredient(
              name: 'grädde',
              raw: '1 dl grädde',
              section: 'Sås',
            ),
            RecipeIngredient.rawOnly('1 knippe dill'),
          ],
        ),
      );
      final id = headingId('Sås');
      expect(form.parts.partAt(id), isNull);

      form.removeIngredientHeading(id);
      final saved = form.createRecipe().core.embeddedParts!;
      expect(saved.single.toMap(), missing.toMap());
    });

    test('blocks its original from being baked in elsewhere', () {
      expect(
        EmbeddedPartBaker.eligibility(dillkott(parts: const [missing])),
        PartEligibility.hasMissingPart,
      );
      form = RecipeFormState(initialRecipe: dillkott());
      final waiting = vaniljkram.copyWith(embeddedParts: const [missing]);

      expect(bake(waiting), PartEditFailure.sourceHasMissingPart);
      expect(form.createRecipe().core.embeddedParts, isNull);
      expect(form.ingredientSectionState.headingIds, isEmpty);
    });

    test('an original that gained a missing part does not update a part', () {
      form = RecipeFormState(initialRecipe: dillkott());
      bake(vaniljkram);
      final id = headingId('Vaniljkräm');
      final before = form.createRecipe().core.embeddedParts!.single.toMap();

      final failure = form.editParts(
        (p) => p.updateFromOriginal(
          id,
          vaniljkram.copyWith(embeddedParts: const [missing]),
          dishHeading: 'Dillkött',
        ),
      );

      expect(failure, PartEditFailure.sourceHasMissingPart);
      expect(form.createRecipe().core.embeddedParts!.single.toMap(), before);
    });
  });

  group('a ready part whose heading is gone', () {
    test('is saved exactly as loaded and still counts as baked in', () {
      final orphan = EmbeddedPartBaker.partFor(
        potAuFeu,
        heading: 'Buljong',
        scale: 1,
      );
      form = RecipeFormState(initialRecipe: dillkott(parts: [orphan]));

      expect(form.parts.bakedSourceIds, contains('pot'));
      expect(
        form.createRecipe().core.embeddedParts!.single.toMap(),
        orphan.toMap(),
      );
    });
  });
}
