/// Spår B 3c: under the fact row a red row names the viewer's contained
/// allergens, with the disclaimer under it. That row and the "Om receptet"
/// row under the lists open the same sheet, which holds the full assessment,
/// the description and the tags (Malin 2026-12-20). The page carries the
/// disclaimer only under the head rows; the sheet always carries it, once.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/widgets/recipe/recipe_about_sheet.dart';
import 'package:butlery/widgets/tagging/allergen_status_badge.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';

import '../../infrastructure/helpers/correction_reader.dart';
import 'recipe_about_harness.dart';

void main() {
  group('Om receptet', () {
    final tagged = aboutRecipe(
      tagResult: tagsOf({'gluten': TriState.contains, 'mjölk': TriState.free}),
    );

    testWidgets('is a row that opens a sheet: nothing of the sheet on the '
        'page; the disclaimer at the head', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(tester, tagged);

      expect(aboutRow, findsOneWidget);
      expect(sheet, findsNothing);
      expect(find.text(aboutDescription, skipOffstage: false), findsNothing);
      expect(
        find.byType(TagResultDisplay, skipOffstage: false),
        findsNothing,
      );
      expect(disclaimer, findsOneWidget);
      expect(disclaimerAtHead, findsOneWidget);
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
            .widgetList<AllergenStatusBadge>(
              inAbout(find.byType(AllergenStatusBadge)),
            )
            .map((b) => (b.allergen, b.status)),
        containsAll([
          ('gluten', TriState.contains),
          ('mjölk', TriState.free),
        ]),
      );
      expect(disclaimerInAbout, findsOneWidget);
      expect(disclaimerOnPage, findsOneWidget);
      expect(disclaimerAtHead, findsOneWidget);
      // The sheet's barrier hides the page from a screen reader, so the
      // disclaimer is read once.
      expect(
        find.semantics.byLabel(RegExp(RegExp.escape(sv.allergenDisclaimer))),
        findsOne,
      );

      await closeSheet(tester);
      expect(sheet, findsNothing);
      expect(find.byType(TagResultDisplay, skipOffstage: false), findsNothing);
      expect(disclaimer, findsOneWidget);
      // The head's disclaimer is in the semantics tree again.
      expect(
        find.semantics.byLabel(RegExp(RegExp.escape(sv.allergenDisclaimer))),
        findsOne,
      );
      handle.dispose();
    });

    testWidgets('the red row and the Om receptet row open the same sheet', (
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

    testWidgets('on a wide page, with the row and Om receptet in two '
        'columns, the red row opens the sheet', (tester) async {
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
        'carries the disclaimer; the page carries it once, under the neutral '
        'line', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(tester, aboutRecipe());
      expect(disclaimer, findsOneWidget);
      expect(disclaimerAtHead, findsOneWidget);

      await openAbout(tester);
      expect(inAbout(find.byType(AllergenUncheckedMark)), findsOneWidget);
      expect(inAbout(find.text(sv.allergenUncheckedDetail)), findsOneWidget);
      expect(disclaimerInAbout, findsOneWidget);
      expect(disclaimerOnPage, findsOneWidget);
      // The sheet's barrier hides the page, so the disclaimer is read once.
      expect(
        find.semantics.byLabel(RegExp(RegExp.escape(sv.allergenDisclaimer))),
        findsOne,
      );
      handle.dispose();
    });

    testWidgets('an untagged recipe with a manual "contains": the disclaimer '
        'once on the page, under the line, and once in the sheet', (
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

      expect(inAbout(find.byType(AllergenUncheckedMark)), findsOneWidget);
      expect(disclaimerOnPage, findsOneWidget);
      expect(disclaimerAtHead, findsOneWidget);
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
      expect(find.byType(AllergenUncheckedMark), findsNothing);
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
        inAbout(find.byType(AllergenUncheckedMark)),
        'unchecked mark',
      );
      expectOnScreen(
        tester,
        inAbout(find.text(sv.allergenUncheckedDetail)),
        'unchecked detail',
      );
    });

    testWidgets('an untagged recipe, from the red row: "Ej kontrollerat" and '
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
        inAbout(find.byType(AllergenUncheckedMark)),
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
        inAbout(find.byType(AllergenUncheckedMark)),
        'unchecked mark',
      );
    });
  });

  testWidgets('text at 2.0 on a 320 dp screen: the row and the opened '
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
    expect(disclaimerOnPage, findsOneWidget);
    expect(disclaimerInAbout, findsOneWidget);
    // The row grows with its text instead of cutting it.
    final row = tester.getSize(find.byKey(containsRowKey));
    final label = tester.getSize(
      find.text(
        sv.recipeAllergenRowContains('gluten, mjölk, ägg, nötter, jordnötter'),
      ),
    );
    expect(row.height, greaterThan(label.height));
    // The unchecked allergens are named at the head too, and the sheet says
    // "Ej kontrollerat".
    expect(find.text(uncheckedText('sesam, fisk, selleri')), findsOneWidget);
    expect(rowTexts, findsNWidgets(3));
    expect(inAbout(find.byType(AllergenUncheckedMark)), findsOneWidget);
  });

  testWidgets("someone else's free from keeps the red row until the reader "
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
    expect(find.byKey(containsRowKey), findsOneWidget);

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
    expect(find.byKey(containsRowKey, skipOffstage: false), findsNothing);
  });
}
