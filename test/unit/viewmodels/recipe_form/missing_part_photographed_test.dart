import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_form/embedded_part_form_state.dart';
import 'package:butlery/viewmodels/recipe_form/ingredient_section_state.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_resolution.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';

/// "Fota sidan" for a missing part (BUT-2518/2519 del 5d): the page's rows go
/// in under the part's heading, and the part counts as put in only while an
/// ingredient row under it is filled. A refused page changes nothing, so the
/// dish stays "ej kontrollerat".
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final vaniljkram = RecipeFactory.build(
    id: 'van',
    title: 'Vaniljkräm',
    ingredients: ['5 dl mjölk', '4 äggulor', '1 vaniljstång'],
    instructions: ['Värm mjölken'],
  );

  const missing = EmbeddedPart(
    heading: 'Vaniljkräm',
    sourceTitle: 'Vaniljkräm',
    status: EmbeddedPartStatus.missing,
  );

  Recipe tarta([List<String>? rows]) => RecipeFactory.build(
    id: 'dish',
    title: 'Prinsesstårta',
    ingredients: rows ?? ['4 ägg', '1 sats vaniljkräm', '2 dl socker'],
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

  PartEditFailure? photograph(Recipe page) => form.editParts(
    (p) => p.missing.photographed(
      p,
      waiting(),
      page,
      dishHeading: 'Prinsesstårta',
    ),
  );
  List<String> headingsNamed(IngredientSectionState sections, String name) => [
    for (final id in sections.headingIds)
      if (sections.headingController(id).text == name) id,
  ];
  List<Object> snapshot() => [
    ...form.parts.ingredients.values,
    ...form.parts.steps.values,
    for (final s in [form.ingredientSectionState, form.parts.stepSections])
      for (final id in s.headingIds) s.headingController(id).text,
  ];

  test('puts the rows under the heading and the part stops waiting', () {
    form = RecipeFormState(initialRecipe: tarta());

    expect(photograph(vaniljkram), isNull);

    expect(parts().waiting, isEmpty);
    final saved = form.createRecipe();
    expect(saved.hasMissingParts, isFalse);
    expect(saved.core.embeddedParts, isNull);
    expect(
      [
        for (final r in saved.core.structuredIngredients!)
          if (r.section == 'Vaniljkräm') r.raw,
      ],
      ['5 dl mjölk', '4 äggulor', '1 vaniljstång'],
    );
    expect(saved.core.ingredients, containsAll(['4 ägg', '2 dl socker']));
    expect(saved.core.instructions, contains('Värm mjölken'));
  });

  test('takes out only the row that named the part', () {
    form = RecipeFormState(initialRecipe: tarta());

    photograph(vaniljkram);

    final rows = form.createRecipe().core.ingredients;
    expect(rows, isNot(contains('1 sats vaniljkräm')));
    expect(rows, containsAll(['4 ägg', '2 dl socker']));
  });

  test('a row that holds more than the part stays', () {
    form = RecipeFormState(
      initialRecipe: tarta(['4 ägg', '1 sats vaniljkräm och 2 dl grädde']),
    );

    expect(photograph(vaniljkram), isNull);

    expect(
      form.createRecipe().core.ingredients,
      contains('1 sats vaniljkräm och 2 dl grädde'),
    );
  });

  test('the part is offered as a recipe of its own before saving', () {
    form = RecipeFormState(initialRecipe: tarta());

    photograph(vaniljkram);

    final draft = parts().typedDrafts().single;
    expect(draft.heading, 'Vaniljkräm');
    expect(draft.ingredientLines, [
      '5 dl mjölk',
      '4 äggulor',
      '1 vaniljstång',
    ]);
    expect(draft.stepLines, ['Värm mjölken']);
  });

  test('a page that itself misses a part changes nothing', () {
    form = RecipeFormState(initialRecipe: tarta());
    final before = snapshot();
    final page = vaniljkram.copyWith(
      embeddedParts: const [
        EmbeddedPart(
          heading: 'Mördeg',
          sourceTitle: 'Mördeg',
          status: EmbeddedPartStatus.missing,
        ),
      ],
    );

    expect(photograph(page), PartEditFailure.sourceHasMissingPart);

    expect(snapshot(), before);
    expect(parts().waiting, hasLength(1));
    expect(form.createRecipe().hasMissingParts, isTrue);
  });

  test('a full heading list changes nothing', () {
    form = RecipeFormState(initialRecipe: tarta());
    while (form.ingredientSectionState.addHeading() != null) {}
    final before = snapshot();

    expect(photograph(vaniljkram), PartEditFailure.headingCap);

    expect(snapshot(), before);
    expect(parts().waiting, hasLength(1));
    expect(form.createRecipe().hasMissingParts, isTrue);
  });

  test('steps without ingredients leave the part missing and the row', () {
    form = RecipeFormState(initialRecipe: tarta());
    final stepsOnly = RecipeFactory.build(
      id: 'steg',
      title: 'Vaniljkräm',
      ingredients: const [],
      instructions: ['Vispa krämen'],
    );

    expect(photograph(stepsOnly), isNull);

    expect(parts().waiting, hasLength(1));
    final saved = form.createRecipe();
    expect(saved.hasMissingParts, isTrue);
    expect(saved.core.ingredients, contains('1 sats vaniljkräm'));
    expect(saved.core.instructions, contains('Vispa krämen'));

    final sections = form.ingredientSectionState;
    final range = sections.linesUnder(
      headingsNamed(sections, 'Vaniljkräm').single,
    )!;
    expect(range.count, 2);
    form.parts.ingredients.replaceRange(range.start, 1, ['4 äggulor']);
    expect(parts().waiting, isEmpty);
    expect(form.createRecipe().hasMissingParts, isFalse);
  });

  test('removing the heading afterwards makes the part missing again', () {
    form = RecipeFormState(initialRecipe: tarta());
    photograph(vaniljkram);
    final sections = form.ingredientSectionState;

    sections.removeHeading(headingsNamed(sections, 'Vaniljkräm').single);

    expect(parts().waiting, hasLength(1));
    expect(form.createRecipe().hasMissingParts, isTrue);
  });

  test('after an empty write-in the part keeps one heading', () {
    form = RecipeFormState(initialRecipe: tarta());
    parts().writeIn(waiting(), dishHeading: 'Prinsesstårta');

    expect(photograph(vaniljkram), isNull);

    final sections = form.ingredientSectionState;
    final id = headingsNamed(sections, 'Vaniljkräm').single;
    expect(sections.linesUnder(id)!.count, 3);
    expect(headingsNamed(sections, 'Vaniljkräm 2'), isEmpty);
    expect(
      headingsNamed(form.parts.stepSections, 'Vaniljkräm'),
      hasLength(1),
    );
    expect(parts().typedDrafts().single.heading, 'Vaniljkräm');
    expect(form.createRecipe().hasMissingParts, isFalse);
  });

  test(
    'after a write-in whose heading was cleared the page keeps its name',
    () {
      form = RecipeFormState(initialRecipe: tarta());
      parts().writeIn(waiting(), dishHeading: 'Prinsesstårta');
      final sections = form.ingredientSectionState;
      sections
              .headingController(headingsNamed(sections, 'Vaniljkräm').single)
              .text =
          ' ';

      expect(photograph(vaniljkram), isNull);

      expect(headingsNamed(sections, 'Vaniljkräm'), hasLength(1));
      expect(parts().waiting, isEmpty);
    },
  );

  group('a page with a row the reader could not read is refused', () {
    for (final row in ['[oläsligt] smör', '} dl potatismjöl']) {
      test(row, () {
        form = RecipeFormState(initialRecipe: tarta());
        final before = snapshot();
        final page = RecipeFactory.build(
          id: 'van',
          title: 'Vaniljkräm',
          ingredients: ['5 dl mjölk', row, '4 äggulor'],
          instructions: ['Värm mjölken'],
        );

        expect(photograph(page), PartEditFailure.sourceHasUnreadLine);

        expect(parts().waiting, [missing]);
        expect(parts().isWritingIn(missing), isFalse);
        expect(form.createRecipe().hasMissingParts, isTrue);
        expect(snapshot(), before);
      });
    }
  });

  test('a part no longer waiting is not photographed in', () {
    form = RecipeFormState(initialRecipe: tarta());
    final part = waiting();
    parts().buyReady(form.parts, part);
    final before = snapshot();

    final failure = form.editParts(
      (p) => p.missing.photographed(
        p,
        part,
        vaniljkram,
        dishHeading: 'Prinsesstårta',
      ),
    );

    expect(failure, PartEditFailure.notFound);
    expect(snapshot(), before);
  });

  test('a part already filled in is not photographed in a second time', () {
    form = RecipeFormState(initialRecipe: tarta());
    final part = waiting();
    expect(photograph(vaniljkram), isNull);
    final before = snapshot();

    final failure = form.editParts(
      (p) => p.missing.photographed(
        p,
        part,
        vaniljkram,
        dishHeading: 'Prinsesstårta',
      ),
    );

    expect(failure, PartEditFailure.notFound);
    expect(snapshot(), before);
    final sections = form.ingredientSectionState;
    expect(headingsNamed(sections, 'Vaniljkräm'), hasLength(1));
    expect(headingsNamed(sections, 'Vaniljkräm 2'), isEmpty);
  });
}
