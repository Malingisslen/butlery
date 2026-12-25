// "Säg vad varan är" in "Om receptet" (BUT-2483, Malin 2026-12-24): the
// household says once what a food the app does not know is.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';
import 'package:butlery/services/tagging/household_meaning_service.dart';
import 'package:butlery/services/tagging/ingredient_line_parts.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/sheets/sheet_notice.dart';
import 'package:butlery/widgets/tagging/household_answer_sheet.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/fake_household_meanings.dart';
import 'recipe_about_harness.dart';

const _line = '1 msk sambal badjak';

final _oelek = food('sambal oelek');
final _shrimp = food('sambal terasi', properties: {'crustacean', 'seafood'});

Recipe _recipe({
  List<String> unknown = const ['sambal badjak'],
  String line = _line,
}) =>
    RecipeFactory.build(
      id: 'r1',
      title: 'Nasi goreng',
      ingredients: ['3 dl jasminris', line, '1 tsk garam eller salt'],
    ).copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: const {
          'gluten': TriState.unknown,
          'mjölk': TriState.unknown,
        },
        dietaryStatus: const {},
        coverage: 0.5,
        unknownIngredients: unknown,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    );

Finder _answerRow(IngredientData food) =>
    find.byKey(ValueKey('household-answer-${food.id}'));

/// What is said on the open sheet, not under it on the page.
Finder _notice(String text) => find.descendant(
  of: find.byType(SheetNoticeHost),
  matching: find.text(text),
);

void main() {
  late FakeHouseholdMeanings meanings;
  final key = HouseholdMeaningKey.of(_line)!;

  setUp(
    () => meanings = FakeHouseholdMeanings(
      unknown: {'sambal badjak'},
      foods: [_oelek, _shrimp],
    ),
  );

  Future<void> open(
    WidgetTester tester, {
    bool adult = true,
    bool canAnswer = true,
    Recipe? recipe,
    double textScale = 1,
  }) async {
    await registerHouseholdMeanings(meanings, adult: adult);
    await pumpAbout(
      tester,
      recipe ?? _recipe(),
      canAnswerFoods: canAnswer,
      textScale: textScale,
      size: const Size(360, 1400),
    );
    await openAbout(tester);
  }

  Future<void> choose(WidgetTester tester, String button, Finder what) async {
    await tester.ensureVisible(inAbout(find.text(button)));
    await tester.tap(inAbout(find.text(button)));
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('one tap answers, and the answer can be undone', (tester) async {
    await open(tester);
    expect(inAbout(find.text('sambal badjak')), findsOne);
    await choose(tester, sv.foodSayWhat, _answerRow(_oelek));

    expect(meanings.writes, [(key, _oelek.id)]);
    expect(inAbout(find.text(sv.foodHouseholdSays('sambal oelek'))), findsOne);
    expect(
      _notice(sv.foodAnswerSaved('sambal badjak', 'sambal oelek')),
      findsOne,
    );

    await tester.tap(_notice(sv.commonUndo));
    await tester.pumpAndSettle();
    expect(meanings.writes.last, (key, null));
    expect(inAbout(find.text(sv.foodSayWhat)), findsOne);
  });

  testWidgets('a food says what it contains before it is chosen', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(inAbout(find.text(sv.foodSayWhat)));
    await tester.pumpAndSettle();
    expect(find.text(sv.foodAppliesTo), findsOne);
    expect(
      find.descendant(
        of: _answerRow(_shrimp),
        matching: find.textContaining(sv.recipeAllergenRowContains('')),
      ),
      findsOne,
    );
    // Nothing is promised about a food without a known allergen.
    expect(
      find.descendant(of: _answerRow(_oelek), matching: find.byType(Text)),
      findsOne,
    );
  });

  testWidgets('a search without a hit says so', (tester) async {
    await open(tester);
    await tester.tap(inAbout(find.text(sv.foodSayWhat)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'pasta');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(sv.foodNoHits('pasta')), findsNothing);
    await tester.pump(AppDimensions.inputDebounce);
    await tester.pump();
    expect(find.text(sv.foodNoHits('pasta')), findsOne);
  });

  testWidgets('an answer can be changed and taken away', (tester) async {
    meanings.answers[key] = _oelek;
    await open(tester);
    await choose(tester, sv.nutritionChange, find.text(sv.foodRemoveAnswer));
    expect(meanings.writes, [(key, null)]);
    expect(_notice(sv.foodAnswerRemoved), findsOne);
    expect(inAbout(find.text(sv.foodUnknown)), findsWidgets);
  });

  testWidgets('the food chosen already changes nothing', (tester) async {
    meanings.answers[key] = _oelek;
    await open(tester);
    await choose(tester, sv.nutritionChange, _answerRow(_oelek));
    expect(meanings.writes, isEmpty);
  });

  for (final (failure, words) in [
    (HouseholdMeaningFailure.offline, sv.foodSaveOffline),
    (HouseholdMeaningFailure.full, sv.foodSaveFull),
    (HouseholdMeaningFailure.unknown, sv.foodSaveFailed),
  ]) {
    testWidgets('${failure.name} is said, and nothing looks saved', (
      tester,
    ) async {
      meanings.failure = failure;
      await open(tester);
      await choose(tester, sv.foodSayWhat, _answerRow(_oelek));
      expect(_notice(words), findsOne);
      expect(
        inAbout(find.text(sv.foodHouseholdSays('sambal oelek'))),
        findsNothing,
      );
      expect(inAbout(find.text(sv.foodSayWhat)), findsOne);
      await tester.tap(_notice(sv.commonClose));
      await tester.pump();
    });
  }

  testWidgets('a teenager sees the food and no button', (tester) async {
    await open(tester, adult: false);
    expect(inAbout(find.text('sambal badjak')), findsOne);
    expect(inAbout(find.text(sv.foodSayWhat)), findsNothing);
  });

  testWidgets('a recipe only shown to the reader asks nothing', (tester) async {
    await open(tester, canAnswer: false);
    expect(inAbout(find.text('sambal badjak')), findsOne);
    expect(inAbout(find.text(sv.foodSayWhat)), findsNothing);
  });

  testWidgets('a food on a line with a choice is listed without a button', (
    tester,
  ) async {
    await open(
      tester,
      recipe: _recipe(unknown: ['sambal badjak', 'garam']),
    );
    expect(inAbout(find.text('garam')), findsOne);
    expect(inAbout(find.text(sv.foodSayWhat)), findsOne);
  });

  testWidgets('a food whose name is part of another unknown one is listed', (
    tester,
  ) async {
    meanings.unknown.add('chiliolja');
    await open(
      tester,
      recipe: _recipe(unknown: ['chiliolja', 'olja'], line: '1 msk chiliolja'),
    );
    expect(inAbout(find.text('chiliolja')), findsOne);
    expect(inAbout(find.text('olja')), findsOne);
    expect(inAbout(find.text(sv.foodSayWhat)), findsOne);
  });

  testWidgets('a food the tagger reads by a shorter name is listed once', (
    tester,
  ) async {
    const line = '1 msk hackad sambalkrydda';
    final name = IngredientLineParts.of(line).single.normalized;
    expect(name, isNot('hackad sambalkrydda'));
    meanings.unknown.add('hackad sambalkrydda');
    await open(
      tester,
      recipe: _recipe(unknown: [name], line: line),
    );
    expect(inAbout(find.text('hackad sambalkrydda')), findsOne);
    expect(inAbout(find.text(name)), findsNothing);
  });

  testWidgets('fits at twice the text size, with a button of 48', (
    tester,
  ) async {
    await open(tester, textScale: 2);
    expect(tester.takeException(), isNull);
    final button = find.bySemanticsLabel(
      sv.a11yFoodSayWhat('sambal badjak'),
    );
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(HouseholdAnswerSheet), findsOne);
    expect(tester.takeException(), isNull);
  });
}
