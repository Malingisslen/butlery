/// Under the fact row a tag names each allergen the viewer tracks that the
/// recipe contains or that is not checked, with a short note under them
/// (Malin 2026-12-24). They and the "Om receptet" row under the lists open the same sheet, which holds the full assessment,
/// the description and the tags (Malin 2026-12-20). The full disclaimer is in
/// the sheet, always and once; the page has the short note only (Malin
/// 2026-12-22).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/widgets/recipe/recipe_about_sheet.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';
import 'package:butlery/widgets/tagging/tag_result_display/status_rows.dart';

import '../../infrastructure/helpers/correction_reader.dart';
import 'recipe_about_harness.dart';

void main() {
  group('Om receptet', () {
    final tagged = aboutRecipe(
      tagResult: tagsOf({'gluten': TriState.contains, 'mjölk': TriState.free}),
    );

    testWidgets('is a row that opens a sheet: nothing of the sheet on the '
        'page; the short note at the head', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(tester, tagged);

      expect(aboutRow, findsOneWidget);
      expect(sheet, findsNothing);
      expect(find.text(aboutDescription, skipOffstage: false), findsNothing);
      expect(
        find.byType(TagResultDisplay, skipOffstage: false),
        findsNothing,
      );
      expect(disclaimer, findsNothing);
      expect(noteAtHead, findsOneWidget);
      await tester.ensureVisible(aboutRow);
      final node = tester.getSemantics(
        find.bySemanticsLabel(RegExp(RegExp.escape(sv.a11yRecipeAboutOpen))),
      );
      expect(node.label, contains(sv.recipeAboutTitle));
      expect(
        node,
        isSemantics(
          isButton: true,
          hasTapAction: true,
          isHeader: true,
          hasExpandedState: false,
        ),
      );
      handle.dispose();
    });

    testWidgets('opened, the sheet holds the whole assessment and the '
        'description; the disclaimer is once in the sheet and read once; '
        'closed, the sheet goes', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(tester, tagged);
      await openAbout(tester);

      expect(sheet, findsOneWidget);
      expect(inAbout(find.text(aboutDescription)), findsOneWidget);
      expect(inAbout(find.byType(TagResultDisplay)), findsOneWidget);
      expect(
        tester
            .widgetList<StatusRow>(inAbout(find.byType(StatusRow)))
            .map((r) => (r.keyName, r.status)),
        containsAll([
          ('gluten', TriState.contains),
          ('mjölk', TriState.free),
        ]),
      );
      expect(disclaimerInAbout, findsOneWidget);
      expect(disclaimerOnPage, findsNothing);
      expect(
        find.semantics.byLabel(RegExp(RegExp.escape(sv.allergenDisclaimer))),
        findsOne,
      );

      await closeSheet(tester);
      expect(sheet, findsNothing);
      expect(find.byType(TagResultDisplay, skipOffstage: false), findsNothing);
      expect(disclaimer, findsNothing);
      // The head's note is in the semantics tree again.
      expect(
        find.semantics.byLabel(RegExp(RegExp.escape(sv.recipeAllergenRowNote))),
        findsOne,
      );
      handle.dispose();
    });

    testWidgets('the tags and the Om receptet row open the same sheet', (
      tester,
    ) async {
      await pumpAbout(tester, tagged);

      await openFromHead(tester);
      expect(sheet, findsOneWidget);
      final fromHead = tester.widget<RecipeAboutSheet>(sheet);
      expect(inAbout(find.text(aboutDescription)), findsOneWidget);
      expect(inAbout(find.byType(TagResultDisplay)), findsOneWidget);
      expect(disclaimerInAbout, findsOneWidget);
      await closeSheet(tester);

      await openAbout(tester);
      expect(sheet, findsOneWidget);
      final fromRow = tester.widget<RecipeAboutSheet>(sheet);
      expect(identical(fromRow.recipe, fromHead.recipe), isTrue);
      expect(fromRow.prefs, fromHead.prefs);
      expect(fromRow.isTaggingDegraded, fromHead.isTaggingDegraded);
      expect(inAbout(find.text(aboutDescription)), findsOneWidget);
      expect(inAbout(find.byType(TagResultDisplay)), findsOneWidget);
      expect(disclaimerInAbout, findsOneWidget);
    });

    testWidgets('on a wide page, with the tags and Om receptet in two '
        'columns, the tags open the sheet', (tester) async {
      await pumpAbout(tester, tagged, wide: true, size: const Size(900, 800));

      await openFromHead(tester);
      expect(sheet, findsOneWidget);
      expect(inAbout(find.byType(TagResultDisplay)), findsOneWidget);
      expect(disclaimerInAbout, findsOneWidget);
    });

    testWidgets('an open sheet follows the page: a changed recipe reaches '
        'it', (tester) async {
      final shown = ValueNotifier(tagged);
      addTearDown(shown.dispose);
      await pumpAbout(tester, tagged, recipeListenable: shown);
      await openAbout(tester);
      expect(inAbout(find.text(aboutDescription)), findsOneWidget);

      shown.value = aboutRecipe(
        tagResult: tagged.tagResult,
        description: 'Ny beskrivning.',
      );
      await tester.pumpAndSettle();

      expect(sheet, findsOneWidget);
      expect(inAbout(find.text('Ny beskrivning.')), findsOneWidget);
      expect(inAbout(find.text(aboutDescription)), findsNothing);
    });

    testWidgets('an untagged recipe: the sheet says it is unchecked and '
        'carries the disclaimer; the page has the short note in the neutral '
        'line', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(tester, aboutRecipe());
      expect(disclaimer, findsNothing);
      expect(noteAtHead, findsOneWidget);

      await openAbout(tester);
      expect(uncheckedInAbout, findsOneWidget);
      expect(inAbout(find.text(sv.allergenUncheckedDetail)), findsOneWidget);
      expect(disclaimerInAbout, findsOneWidget);
      expect(disclaimerOnPage, findsNothing);
      expect(
        find.semantics.byLabel(RegExp(RegExp.escape(sv.allergenDisclaimer))),
        findsOne,
      );
      handle.dispose();
    });

    testWidgets('an untagged recipe with a manual "contains": the short note '
        'once on the page, and the disclaimer once in the sheet', (
      tester,
    ) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.contains},
          ),
        ),
      );
      await openFromHead(tester);

      expect(uncheckedInAbout, findsOneWidget);
      expect(disclaimerOnPage, findsNothing);
      expect(noteAtHead, findsOneWidget);
      expect(disclaimerInAbout, findsOneWidget);
    });

    testWidgets('a tagged recipe with nothing contained: no row, no '
        'disclaimer on the page, and once in the opened sheet', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({'gluten': TriState.free, 'mjölk': TriState.free}),
        ),
      );

      expect(rowTexts, findsNothing);
      expect(disclaimer, findsNothing);

      await openAbout(tester);
      expect(disclaimer, findsOneWidget);
      expect(disclaimerInAbout, findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(sv.allergenDisclaimer))),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('with allergens hidden on recipe pages the sheet holds only '
        'the description', (tester) async {
      await pumpAbout(
        tester,
        tagged,
        prefs: tracking.copyWith(showOnDetail: false),
      );
      await openAbout(tester);

      expect(inAbout(find.text(aboutDescription)), findsOneWidget);
      expect(find.byType(TagResultDisplay), findsNothing);
      expect(find.byKey(StatusRows.uncheckedKey), findsNothing);
      expect(disclaimer, findsNothing);
    });

    testWidgets('is not drawn when the sheet would be empty', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({'gluten': TriState.contains}),
          description: '',
        ),
        prefs: tracking.copyWith(showOnDetail: false),
      );

      expect(find.text(sv.recipeAboutTitle), findsNothing);
    });

    testWidgets('is drawn for the person\'s own tags alone', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({'gluten': TriState.contains}),
          description: '',
          personalTagIds: const ['a'],
        ),
        prefs: tracking.copyWith(showOnDetail: false),
      );

      expect(find.text(sv.recipeAboutTitle), findsOneWidget);
    });
  });

  group('the first screenful of the sheet', () {
    // Long enough that the sheet scrolls on an 800 dp screen.
    final longDescription = List.filled(
      60,
      'En lång mening om grytan och hur den lagas.',
    ).join(' ');
    const tail = 'SLUT PÅ BESKRIVNINGEN.';

    /// [finder] lies inside the screen without scrolling the sheet.
    void expectOnScreen(WidgetTester tester, Finder finder, String what) {
      final screen = tester.getRect(find.byType(Scaffold));
      final rect = tester.getRect(finder);
      expect(rect.top, greaterThanOrEqualTo(screen.top), reason: what);
      expect(rect.bottom, lessThanOrEqualTo(screen.bottom), reason: what);
    }

    /// Premise: the description runs past the bottom of the screen.
    void expectSheetOverflows(WidgetTester tester) {
      final screen = tester.getRect(find.byType(Scaffold));
      expect(
        tester.getRect(inAbout(find.textContaining(tail))).bottom,
        greaterThan(screen.bottom),
      );
    }

    testWidgets('"Ej kontrollerat" for a tracked allergen the tagger has not '
        'settled, above a long description', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({'mjölk': TriState.free}),
          description: '$longDescription $tail',
        ),
      );
      await openAbout(tester);

      expectSheetOverflows(tester);
      expectOnScreen(
        tester,
        uncheckedInAbout,
        'unchecked mark',
      );
      expectOnScreen(
        tester,
        inAbout(find.text(sv.allergenUncheckedDetail)),
        'unchecked detail',
      );
    });

    testWidgets('an untagged recipe, from the tags: "Ej kontrollerat" and '
        'the degraded tagger on screen', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.contains},
          ),
          description: '$longDescription $tail',
        ),
        degraded: true,
      );
      await openFromHead(tester);

      expectSheetOverflows(tester);
      expectOnScreen(
        tester,
        uncheckedInAbout,
        'unchecked mark',
      );
      expectOnScreen(
        tester,
        inAbout(find.text(sv.taggingDegradedWarning)),
        'degraded tagger',
      );
    });

    testWidgets('outdated tags, unverified ingredient data and the degraded '
        'tagger on screen', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf(
            {'gluten': TriState.contains},
            generatorVersion: '0.0.1',
            hasDraftIngredients: true,
          ),
          description: '$longDescription $tail',
        ),
        degraded: true,
      );
      await openFromHead(tester);

      expectSheetOverflows(tester);
      for (final text in [
        sv.taggingDegradedWarning,
        sv.tagResultOutdated,
        sv.ingredientDataUnverified,
      ]) {
        expectOnScreen(tester, inAbout(find.text(text)), text);
      }
      expectOnScreen(
        tester,
        uncheckedInAbout,
        'unchecked mark',
      );
    });
  });

  testWidgets('text at 2.0 on a 320 dp screen: the tags and the opened '
      'sheet fit', (
    tester,
  ) async {
    const prefs = UserAllergenPreferences(
      trackedDietary: {},
      trackedAllergens: {
        'gluten',
        'mjölk',
        'ägg',
        'nötter',
        'jordnötter',
        // No answer from the tagger: "Ej kontrollerat" in the sheet.
        'sesam',
        'fisk',
        'selleri',
      },
    );
    await pumpAbout(
      tester,
      aboutRecipe(
        tagResult: tagsOf({
          'gluten': TriState.contains,
          'mjölk': TriState.contains,
          'ägg': TriState.contains,
          'nötter': TriState.contains,
          'jordnötter': TriState.contains,
        }),
      ),
      prefs: prefs,
      textScale: 2.0,
      size: const Size(320, 800),
    );
    await openFromHead(tester);

    expect(tester.takeException(), isNull);
    expect(disclaimerOnPage, findsNothing);
    expect(noteAtHead, findsOneWidget);
    expect(disclaimerInAbout, findsOneWidget);
    // Every tag is drawn, and wraps inside the page instead of being cut.
    expect(headTags(tester), hasLength(prefs.trackedAllergens.length));
    for (final allergen in prefs.trackedAllergens) {
      final tag = tester.getRect(headTag(allergen));
      expect(tag.left, greaterThanOrEqualTo(0), reason: allergen);
      expect(tag.right, lessThanOrEqualTo(320), reason: allergen);
    }
    // The sheet names the unchecked ones too.
    expect(
      inAbout(find.text(sv.recipeAllergenRowUnchecked('sesam, fisk, selleri'))),
      findsOneWidget,
    );
    expect(uncheckedInAbout, findsOneWidget);
  });

  testWidgets("someone else's free from keeps the red tag until the reader "
      'confirms it in the open sheet (BUT-2607)', (tester) async {
    final shared = aboutRecipe(
      tagResult: tagsOf({'gluten': TriState.contains, 'mjölk': TriState.free}),
      overrides: const TagOverrides(
        allergenOverrides: {'gluten': TriState.free},
      ),
    ).correctedBy('owner');
    final reader = readRecipesAs('member');
    final shown = ValueNotifier(shared);
    addTearDown(shown.dispose);
    await pumpAbout(
      tester,
      shared,
      recipeListenable: shown,
      onConfirmAllergen: (key, {required confirmed}) {
        reader.confirm(shown.value, key);
        // The recipe page redraws when what counts has changed.
        shown.value = shown.value.copyWith();
      },
    );
    expect(headTags(tester), ['Gluten']);

    await openFromHead(tester);
    const marked =
        'Receptets ägare har markerat gluten som ok. Appen hittade gluten.';
    expect(inAbout(find.text(marked)), findsOneWidget);
    await tester.ensureVisible(find.text('Ja, det stämmer'));
    await tester.tap(find.text('Ja, det stämmer'));
    await tester.pumpAndSettle();

    expect(
      inAbout(find.text('$marked Du har bekräftat det.')),
      findsOneWidget,
    );
    expect(inAbout(find.text('Ja, det stämmer')), findsNothing);
    expect(headTags(tester), isEmpty);
  });

  testWidgets('a recipe a food may be missing from: the own ok counts, and the '
      'sheet says what the app found (BUT-2842)', (tester) async {
    readRecipesAs(kViewerId);
    final own = aboutRecipe(
      tagResult: tagsOf({'gluten': TriState.contains, 'mjölk': TriState.free}),
      overrides: const TagOverrides(
        allergenOverrides: {'gluten': TriState.free},
      ),
    ).correctedBy();
    own.core.embeddedParts = const [EmbeddedPart.unreadFood];
    await pumpAbout(tester, own);
    expect(headTags(tester), isNot(contains('Gluten')));

    await openAbout(tester);
    expect(
      inAbout(
        find.text('Ändrat av dig. Appen: innehåller'),
      ),
      findsOneWidget,
    );
  });
}
