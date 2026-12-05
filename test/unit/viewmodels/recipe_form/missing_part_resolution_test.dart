import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_resolution.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';

/// Resolving a missing part in the editor (BUT-2518/2519 del 5): only an
/// explicit choice takes it off the dish; "Senare", saying no and an empty
/// written-in heading leave it missing, so the dish stays "ej kontrollerat".
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final vaniljkram = RecipeFactory.build(
    id: 'van',
    title: 'Vaniljkräm',
    ingredients: ['5 dl mjölk', '4 äggulor', '1 vaniljstång'],
    instructions: ['Värm mjölken'],
  );
  final potAuFeu = RecipeFactory.build(
    id: 'pot',
    title: 'Pot au feu',
    ingredients: [
      '800 g högrev',
      '1 bit rotselleri',
      '2 klyftor vitlök',
      '3 kvistar timjan',
    ],
    instructions: ['Koka köttet'],
  );

  const missing = EmbeddedPart(
    heading: 'Vaniljkräm',
    sourceTitle: 'Vaniljkräm',
    status: EmbeddedPartStatus.missing,
  );

  Recipe tarta() => RecipeFactory.build(
    id: 'dish',
    title: 'Prinsesstårta',
    ingredients: ['4 ägg', '1 sats vaniljkräm', '2 dl socker'],
    instructions: ['Vispa äggen'],
  ).copyWith(embeddedParts: const [missing]);

  late RecipeFormState form;
  setUpAll(() async => TestServiceLocator.initialize());
  tearDown(() {
    try {
      form.dispose();
    } catch (_) {}
  });

  MissingParts parts() => form.parts.missing;
  EmbeddedPart waiting() => parts().waiting.single;

  test('a loaded missing part waits, and "Senare" saves it unchanged', () {
    form = RecipeFormState(initialRecipe: tarta());

    expect(parts().waiting, hasLength(1));
    final saved = form.createRecipe();
    expect(saved.hasMissingParts, isTrue);
    expect(saved.core.embeddedParts!.single.toMap(), missing.toMap());
  });

  test('buying it ready takes the part off and keeps the row', () {
    form = RecipeFormState(initialRecipe: tarta());

    expect(parts().buyReady(form.parts, waiting()), isTrue);

    final saved = form.createRecipe();
    expect(saved.hasMissingParts, isFalse);
    expect(saved.core.ingredients, contains('1 sats vaniljkräm'));
  });

  test('buying it ready when a row names it adds no row', () {
    form = RecipeFormState(initialRecipe: tarta());
    final before = form.parts.ingredients.values;

    parts().buyReady(form.parts, waiting());

    expect(form.parts.ingredients.values, before);
  });

  group('buying ready a part no row names', () {
    const nougat = EmbeddedPart(
      heading: 'Nougat',
      sourceTitle: 'Nougat',
      status: EmbeddedPartStatus.missing,
    );
    Recipe oscar() => RecipeFactory.build(
      id: 'dish',
      title: 'Oscar II tårta',
      ingredients: ['4 ägg', '2 dl socker'],
      instructions: ['Gör i ordning nougaten'],
    ).copyWith(embeddedParts: const [nougat]);

    test('adds a row named after it after the last filled row', () {
      form = RecipeFormState(initialRecipe: oscar());
      final before = form.parts.ingredients.values;
      final last = before.lastIndexWhere((v) => v.trim().isNotEmpty);

      expect(parts().buyReady(form.parts, waiting()), isTrue);

      expect(form.parts.ingredients.values, [
        ...before.take(last + 1),
        'Nougat',
        ...before.skip(last + 1),
      ]);
      final saved = form.createRecipe();
      expect(saved.hasMissingParts, isFalse);
      expect(saved.core.ingredients, contains('Nougat'));
    });

    test('Ångra takes exactly that row out again', () {
      form = RecipeFormState(initialRecipe: oscar());
      final before = form.parts.ingredients.values;
      final part = waiting();

      parts().buyReady(form.parts, part);
      parts().restore(part);

      expect(form.parts.ingredients.values, before);
      expect(form.createRecipe().hasMissingParts, isTrue);
    });
  });

  test('Ångra after buying it ready puts the part back', () {
    form = RecipeFormState(initialRecipe: tarta());
    final part = waiting();

    parts().buyReady(form.parts, part);
    parts().restore(part);

    expect(form.createRecipe().hasMissingParts, isTrue);
  });

  test('baking in replaces the part and drops the row that named it', () {
    form = RecipeFormState(initialRecipe: tarta());

    final failure = form.editParts(
      (p) => p.missing.bakeIn(
        p,
        waiting(),
        vaniljkram,
        scale: 1,
        excluded: const {},
        dishHeading: 'Prinsesstårta',
      ),
    );

    expect(failure, isNull);
    final saved = form.createRecipe();
    expect(saved.hasMissingParts, isFalse);
    expect(saved.core.embeddedParts!.single.status, EmbeddedPartStatus.ready);
    expect(saved.core.ingredients, isNot(contains('1 sats vaniljkräm')));
    expect(saved.core.ingredients, containsAll(['5 dl mjölk', '4 ägg']));
  });

  test('the row is found by its text even after the rows moved', () {
    form = RecipeFormState(initialRecipe: tarta());
    form.parts.ingredients.replaceRange(0, 0, ['1 tsk bakpulver']);

    expect(
      parts().referringLine(form.parts, waiting()),
      '1 sats vaniljkräm',
    );
  });

  group('the row that named the part', () {
    EmbeddedPart part(String name) => EmbeddedPart(
      heading: name,
      sourceTitle: name,
      status: EmbeddedPartStatus.missing,
    );
    Recipe dish(List<String> rows, EmbeddedPart p) => RecipeFactory.build(
      id: 'dish',
      title: 'Rätt',
      ingredients: rows,
      instructions: ['Blanda'],
    ).copyWith(embeddedParts: [p]);
    final ost = RecipeFactory.build(
      id: 'ost',
      title: 'Ost',
      ingredients: ['1 l mjölk'],
      instructions: ['Värm'],
    );

    test('a row that only holds the name inside a word is not it', () {
      form = RecipeFormState(
        initialRecipe: dish(['1 dl rostad lök', '2 dl mjölk'], part('Ost')),
      );
      expect(parts().referringLine(form.parts, waiting()), isNull);

      form.dispose();
      form = RecipeFormState(
        initialRecipe: dish(['1 dl rostad lök', '2 dl mjölk'], part('Mjöl')),
      );
      expect(parts().referringLine(form.parts, waiting()), isNull);
    });

    test('the true row is found and only it is taken out', () {
      form = RecipeFormState(
        initialRecipe: dish(['1 dl rostad lök', '100 g ost'], part('Ost')),
      );
      expect(parts().referringLine(form.parts, waiting()), '100 g ost');

      form.editParts(
        (p) => p.missing.bakeIn(
          p,
          waiting(),
          ost,
          scale: 1,
          excluded: const {},
          dishHeading: 'Rätt',
        ),
      );

      final rows = form.createRecipe().core.ingredients;
      expect(rows, contains('1 dl rostad lök'));
      expect(rows, isNot(contains('100 g ost')));
    });

    test('two rows naming the part: none is taken out', () {
      form = RecipeFormState(
        initialRecipe: dish([
          '1 sats vaniljkräm',
          '2 dl vaniljkräm till servering',
        ], missing),
      );
      expect(parts().referringLine(form.parts, waiting()), isNull);

      form.editParts(
        (p) => p.missing.bakeIn(
          p,
          waiting(),
          vaniljkram,
          scale: 1,
          excluded: const {},
          dishHeading: 'Rätt',
        ),
      );

      expect(
        form.createRecipe().core.ingredients,
        containsAll(['1 sats vaniljkräm', '2 dl vaniljkräm till servering']),
      );
    });

    test('a row that holds more than the part stays on bake-in', () {
      form = RecipeFormState(
        initialRecipe: dish([
          '4 ägg',
          '1 sats vaniljkräm och 2 dl grädde',
        ], missing),
      );
      expect(parts().replacedLine(form.parts, waiting()), isNull);

      form.editParts(
        (p) => p.missing.bakeIn(
          p,
          waiting(),
          vaniljkram,
          scale: 1,
          excluded: const {},
          dishHeading: 'Rätt',
        ),
      );

      expect(
        form.createRecipe().core.ingredients,
        contains('1 sats vaniljkräm och 2 dl grädde'),
      );
    });

    test('a row of only an amount and the part is the one replaced', () {
      form = RecipeFormState(initialRecipe: tarta());
      expect(
        parts().replacedLine(form.parts, waiting()),
        '1 sats vaniljkräm',
      );
    });

    test('a written-in section for the part is not searched on bake-in', () {
      form = RecipeFormState(initialRecipe: tarta());
      final p = waiting();
      parts().writeIn(p, dishHeading: 'Tårta');
      final id = form.ingredientSectionState.headingIds.firstWhere(
        (id) =>
            form.ingredientSectionState.headingController(id).text ==
            'Vaniljkräm',
      );
      final range = form.ingredientSectionState.linesUnder(id)!;
      form.parts.ingredients.replaceRange(range.start, 1, ['2 dl vaniljkräm']);

      form.editParts(
        (f) => f.missing.bakeIn(
          f,
          p,
          vaniljkram,
          scale: 1,
          excluded: const {},
          dishHeading: 'Prinsesstårta',
        ),
      );

      final rows = form.createRecipe().core.ingredients;
      expect(rows, contains('2 dl vaniljkräm'));
      expect(rows, isNot(contains('1 sats vaniljkräm')));
    });
  });

  test('a failed bake-in leaves the part missing', () {
    form = RecipeFormState(initialRecipe: tarta());

    final failure = form.editParts(
      (p) => p.missing.bakeIn(
        p,
        waiting(),
        vaniljkram,
        scale: 1,
        excluded: const {0, 1, 2},
        dishHeading: 'Prinsesstårta',
      ),
    );

    expect(failure, isNotNull);
    expect(form.createRecipe().hasMissingParts, isTrue);
    expect(form.createRecipe().core.ingredients, contains('1 sats vaniljkräm'));
  });

  group('writing it in', () {
    test('an empty heading keeps the part missing', () {
      form = RecipeFormState(initialRecipe: tarta());

      expect(parts().writeIn(waiting(), dishHeading: 'Tårta'), isNull);

      expect(parts().waiting, hasLength(1));
      expect(form.createRecipe().hasMissingParts, isTrue);
    });

    test('a typed-in part is offered as a draft only once a row is filled', () {
      form = RecipeFormState(initialRecipe: tarta());
      final part = waiting();
      parts().writeIn(part, dishHeading: 'Tårta');
      expect(parts().typedDrafts(), isEmpty);

      final id = form.ingredientSectionState.headingIds.firstWhere(
        (id) =>
            form.ingredientSectionState.headingController(id).text ==
            'Vaniljkräm',
      );
      final range = form.ingredientSectionState.linesUnder(id)!;
      form.parts.ingredients.replaceRange(range.start, 1, ['5 dl mjölk']);
      final stepId = form.parts.stepSections.headingIds.firstWhere(
        (id) =>
            form.parts.stepSections.headingController(id).text == 'Vaniljkräm',
      );
      final stepRange = form.parts.stepSections.linesUnder(stepId)!;
      form.parts.steps.replaceRange(stepRange.start, 1, ['Vispa ihop']);

      final drafts = parts().typedDrafts();
      expect(drafts, hasLength(1));
      expect(drafts.single.heading, 'Vaniljkräm');
      expect(drafts.single.ingredientLines, ['5 dl mjölk']);
      expect(drafts.single.stepLines, ['Vispa ihop']);
    });

    test('a typed-in part bought ready afterwards is no longer a draft', () {
      form = RecipeFormState(initialRecipe: tarta());
      final part = waiting();
      parts().writeIn(part, dishHeading: 'Tårta');
      final id = form.ingredientSectionState.headingIds.firstWhere(
        (id) =>
            form.ingredientSectionState.headingController(id).text ==
            'Vaniljkräm',
      );
      final range = form.ingredientSectionState.linesUnder(id)!;
      form.parts.ingredients.replaceRange(range.start, 1, ['5 dl mjölk']);
      expect(parts().typedDrafts(), hasLength(1));

      form.parts.missing.buyReady(form.parts, part);

      expect(parts().typedDrafts(), isEmpty);
    });

    test('one filled row under the heading makes it a plain heading', () {
      form = RecipeFormState(initialRecipe: tarta());
      final part = waiting();
      parts().writeIn(part, dishHeading: 'Tårta');
      final id = form.ingredientSectionState.headingIds.firstWhere(
        (id) =>
            form.ingredientSectionState.headingController(id).text ==
            'Vaniljkräm',
      );
      final range = form.ingredientSectionState.linesUnder(id)!;
      form.parts.ingredients.replaceRange(range.start, 1, ['5 dl mjölk']);

      expect(parts().isFilledIn(part), isTrue);
      final saved = form.createRecipe();
      expect(saved.hasMissingParts, isFalse);
      expect(
        saved.core.structuredIngredients!.any(
          (r) => r.section == 'Vaniljkräm' && r.raw == '5 dl mjölk',
        ),
        isTrue,
      );
    });

    test('a filled row under a cleared heading leaves the part missing', () {
      form = RecipeFormState(initialRecipe: tarta());
      final part = waiting();
      parts().writeIn(part, dishHeading: 'Tårta');
      final sections = form.ingredientSectionState;
      final id = sections.headingIds.firstWhere(
        (id) => sections.headingController(id).text == 'Vaniljkräm',
      );
      final range = sections.linesUnder(id)!;
      form.parts.ingredients.replaceRange(range.start, 1, ['5 dl mjölk']);
      sections.headingController(id).text = ' ';

      expect(parts().isFilledIn(part), isFalse);
      expect(form.createRecipe().hasMissingParts, isTrue);
    });

    test('removing the written-in heading leaves the part missing', () {
      form = RecipeFormState(initialRecipe: tarta());
      final part = waiting();
      parts().writeIn(part, dishHeading: 'Tårta');
      final id = form.ingredientSectionState.headingIds.firstWhere(
        (id) =>
            form.ingredientSectionState.headingController(id).text ==
            'Vaniljkräm',
      );
      form.ingredientSectionState.removeHeading(id);

      expect(form.createRecipe().hasMissingParts, isTrue);
    });
  });

  group('leftOut', () {
    test('"uteslut selleri, vitlök och timjan" leaves out those rows', () {
      final result = MissingParts.leftOut(potAuFeu, [
        'Följ receptet till Pot au feu, men uteslut selleri, vitlök och timjan.',
      ]);

      expect(result.excluded, {2, 3});
      expect(result.phrase, 'uteslut selleri, vitlök och timjan');
    });

    test('"uteslut ost" leaves out the cheese, not "rostade mandlar"', () {
      final dish = RecipeFactory.build(
        id: 'x',
        title: 'X',
        ingredients: ['100 g rostade mandlar', '200 g ost'],
        instructions: ['Blanda'],
      );
      expect(MissingParts.leftOut(dish, ['uteslut ost']).excluded, {1});
    });

    test('no such phrase leaves nothing out', () {
      final result = MissingParts.leftOut(potAuFeu, ['Koka allt.']);
      expect(result.excluded, isEmpty);
      expect(result.phrase, isNull);
    });
  });
}
