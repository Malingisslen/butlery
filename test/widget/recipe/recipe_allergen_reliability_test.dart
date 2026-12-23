/// Spår B 3c: how far the recipe page's allergen information can be trusted
/// (a degraded tagger, outdated tags, unverified ingredient data) is said in
/// the "Om receptet" sheet. The head of the page carries the red
/// "Innehåller" line (Malin 2026-12-11), the neutral "Ej kontrollerat" line
/// when a tracked allergen's verdict is not known, and a short note in the
/// first of them (Malin 2026-12-22); the sheet always carries the full
/// disclaimer (Malin 2026-12-20).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/widgets/common/feedback/inline_warning.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/tagging/allergen_status_badge.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';

import 'recipe_about_harness.dart';

void main() {
  group('reliability lines', () {
    final allFree = tagsOf({'gluten': TriState.free, 'mjölk': TriState.free});

    testWidgets('a settled FREE recipe with a working tagger: nothing at the '
        'head; the disclaimer once, inside the opened sheet', (
      tester,
    ) async {
      await pumpAbout(tester, aboutRecipe(tagResult: allFree));

      expect(rowTexts, findsNothing);
      // With no red line the page shows no disclaimer; the sheet does.
      expect(disclaimer, findsNothing);

      await openAbout(tester);
      expect(disclaimerInAbout, findsOne);
      expect(disclaimer, findsOne);
    });

    testWidgets('a degraded tagger on a FREE recipe: said in the opened '
        'sheet, not at the head', (tester) async {
      await pumpAbout(tester, aboutRecipe(tagResult: allFree), degraded: true);

      expect(rowTexts, findsNothing);
      expect(find.text(sv.taggingDegradedWarning), findsNothing);

      await openAbout(tester);
      expect(inAbout(find.text(sv.taggingDegradedWarning)), findsOne);
      expect(
        inAbout(
          find.byWidgetPredicate(
            (w) => w is ButleryIcon && w.icon == ButleryIcons.triangleAlert,
          ),
        ),
        findsOne,
      );
      expect(disclaimer, findsOne);
      expect(disclaimerInAbout, findsOne);
    });

    testWidgets('a degraded tagger is said for a recipe never tagged too; '
        'the page names the unchecked allergens', (tester) async {
      await pumpAbout(tester, aboutRecipe(), degraded: true);

      expect(find.text(uncheckedText('gluten, mjölk')), findsOne);
      expect(find.text(sv.taggingDegradedWarning), findsNothing);
      expect(disclaimerOnPage, findsNothing);

      await openFromUnchecked(tester);
      expect(inAbout(find.text(sv.taggingDegradedWarning)), findsOne);
      expect(inAbout(find.byType(AllergenUncheckedMark)), findsOne);
      expect(disclaimerInAbout, findsOne);
      expect(disclaimerOnPage, findsNothing);
    });

    testWidgets('a degraded tagger with a contained allergen: the red line at '
        'the head opens the sheet that says it', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.contains,
            'mjölk': TriState.free,
          }),
        ),
        degraded: true,
      );

      expect(rowTexts, findsNWidgets(2));
      expect(find.text(sv.taggingDegradedWarning), findsNothing);

      await openFromHead(tester);

      expect(inAbout(find.byType(TagResultDisplay)), findsOne);
      expect(inAbout(find.text(sv.taggingDegradedWarning)), findsOne);
      expect(disclaimerOnPage, findsNothing);
      expect(noteAtHead, findsOne);
      expect(disclaimerInAbout, findsOne);
    });

    testWidgets('unverified ingredient data is said in the opened sheet', (
      tester,
    ) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.free,
            'mjölk': TriState.free,
          }, hasDraftIngredients: true),
        ),
      );

      expect(rowTexts, findsNothing);
      expect(find.text(sv.ingredientDataUnverified), findsNothing);

      await openAbout(tester);
      expect(inAbout(find.text(sv.ingredientDataUnverified)), findsOne);
    });

    testWidgets('outdated tags whose allergens all read CONTAINS: the red '
        'line at the head, the outdated line in the sheet', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.contains,
            'mjölk': TriState.contains,
          }, generatorVersion: '0.0.1'),
        ),
      );

      expect(rowTexts, findsNWidgets(2));
      expect(find.text(sv.tagResultOutdated), findsNothing);

      await openAbout(tester);
      expect(inAbout(find.text(sv.tagResultOutdated)), findsOne);
    });

    testWidgets('outdated tags with a stale FREE: the neutral line at the '
        'head; the sheet says both unchecked and outdated', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.free,
            'mjölk': TriState.free,
          }, generatorVersion: '0.0.1'),
        ),
      );

      expect(find.byKey(containsRowKey), findsNothing);
      expect(find.text(uncheckedText('gluten, mjölk')), findsOne);
      expect(find.text(sv.tagResultOutdated), findsNothing);

      await openFromUnchecked(tester);
      expect(inAbout(find.byType(AllergenUncheckedMark)), findsOne);
      expect(inAbout(find.text(sv.tagResultOutdated)), findsOne);
    });

    testWidgets('a failed tagging is not called outdated', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.contains,
            'mjölk': TriState.contains,
          }, generatorVersion: 'failed'),
        ),
      );

      await openAbout(tester);
      expect(find.byType(TagResultDisplay), findsOne);
      expect(find.text(sv.tagResultOutdated), findsNothing);
    });

    for (final (mode, theme) in themes) {
      testWidgets('$mode: an untagged recipe\'s degraded warning is in the '
          'theme\'s error colour, as in the assessment', (tester) async {
        await pumpAbout(tester, aboutRecipe(), theme: theme, degraded: true);
        await openAbout(tester);

        final warning = tester.widget<InlineWarning>(
          inAbout(find.byType(InlineWarning)),
        );
        expect(inAbout(find.text(sv.taggingDegradedWarning)), findsOneWidget);
        expect(warning.text, sv.taggingDegradedWarning);
        expect(warning.color, theme.colorScheme.error);
      });
    }

    testWidgets('allergens hidden on recipe pages: no reliability line '
        'anywhere', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.contains,
          }, hasDraftIngredients: true),
        ),
        prefs: tracking.copyWith(showOnDetail: false),
        degraded: true,
      );

      expect(rowTexts, findsNothing);
      await openAbout(tester);
      expect(find.text(aboutDescription), findsOne);
      expect(find.text(sv.taggingDegradedWarning), findsNothing);
      expect(find.text(sv.ingredientDataUnverified), findsNothing);
    });

    testWidgets('text at 2.0 on 320 dp: the head and the opened sheet '
        'fit', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.contains,
          }, hasDraftIngredients: true),
        ),
        degraded: true,
        textScale: 2.0,
        size: const Size(320, 900),
      );

      expect(tester.takeException(), isNull);
      expect(find.byKey(containsRowKey), findsOne);
      expect(find.text(uncheckedText('mjölk')), findsOne);

      await openFromHead(tester);

      expect(tester.takeException(), isNull);
      for (final text in [
        sv.taggingDegradedWarning,
        sv.ingredientDataUnverified,
      ]) {
        expect(inAbout(find.text(text)), findsOne, reason: text);
      }
      expect(inAbout(find.byType(AllergenUncheckedMark)), findsOne);
    });
  });
}
