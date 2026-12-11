/// Spår B 3c: what the head of the recipe page said about how far its
/// allergen information can be trusted stays at the head when the assessment
/// moves into the collapsed "Om receptet": a degraded tagger, outdated tags
/// and unverified ingredient data each get a line there.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';

import 'recipe_about_harness.dart';

const _allKeys = [
  RecipeAllergenRow.containsKey,
  RecipeAllergenRow.degradedKey,
  RecipeAllergenRow.uncheckedKey,
  RecipeAllergenRow.outdatedKey,
  RecipeAllergenRow.draftKey,
];

void main() {
  group('reliability lines', () {
    final allFree = tagsOf({'gluten': TriState.free, 'mjölk': TriState.free});

    testWidgets('a settled FREE recipe with a working tagger: no line, and '
        'the disclaimer at the head', (tester) async {
      await pumpAbout(tester, aboutRecipe(tagResult: allFree));

      for (final key in _allKeys) {
        expect(find.byKey(key), findsNothing, reason: '$key');
      }
      expect(disclaimerAtHead, findsOne);
      expect(disclaimer, findsOne);
    });

    testWidgets('a degraded tagger is said at the head of a FREE recipe, '
        'before anything is opened', (tester) async {
      await pumpAbout(tester, aboutRecipe(tagResult: allFree), degraded: true);

      expect(
        find.descendant(
          of: find.byKey(RecipeAllergenRow.degradedKey),
          matching: find.text(sv.taggingDegradedWarning),
        ),
        findsOne,
      );
      expect(
        iconIn(RecipeAllergenRow.degradedKey, ButleryIcons.triangleAlert),
        findsOne,
      );
      // The disclaimer stands under the lines, once.
      expect(disclaimer, findsOne);
      expect(
        tester.getRect(disclaimerAtHead).top,
        greaterThanOrEqualTo(
          tester.getRect(find.byKey(RecipeAllergenRow.degradedKey)).bottom,
        ),
      );
    });

    testWidgets('a degraded tagger is said for a recipe never tagged too', (
      tester,
    ) async {
      await pumpAbout(tester, aboutRecipe(), degraded: true);

      expect(find.byKey(RecipeAllergenRow.degradedKey), findsOne);
      expect(find.byKey(uncheckedRowKey), findsOne);
    });

    testWidgets('the degraded line opens Om receptet', (tester) async {
      await pumpAbout(tester, aboutRecipe(tagResult: allFree), degraded: true);

      await tester.tap(find.byKey(RecipeAllergenRow.degradedKey));
      await tester.pumpAndSettle();

      expect(find.byType(TagResultDisplay), findsOne);
      expect(disclaimer, findsOne);
    });

    testWidgets('the degraded line is one button, at least 48 dp tall', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(tester, aboutRecipe(tagResult: allFree), degraded: true);

      expectOneButton(
        tester,
        sv.taggingDegradedWarning,
        RecipeAllergenRow.degradedKey,
      );
      handle.dispose();
    });

    testWidgets('unverified ingredient data is said at the head', (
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

      expect(
        find.descendant(
          of: find.byKey(RecipeAllergenRow.draftKey),
          matching: find.text(sv.ingredientDataUnverified),
        ),
        findsOne,
      );
    });

    testWidgets('outdated tags whose allergens all read CONTAINS: the outdated '
        'line, since no unchecked line says it', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.contains,
            'mjölk': TriState.contains,
          }, generatorVersion: '0.0.1'),
        ),
      );

      expect(find.byKey(uncheckedRowKey), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(RecipeAllergenRow.outdatedKey),
          matching: find.text(sv.tagResultOutdated),
        ),
        findsOne,
      );
    });

    testWidgets('outdated tags with a stale FREE: the unchecked line carries '
        'it', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.free,
            'mjölk': TriState.free,
          }, generatorVersion: '0.0.1'),
        ),
      );

      expect(
        find.text(sv.recipeAllergenRowUnchecked('gluten, mjölk')),
        findsOne,
      );
      expect(find.byKey(RecipeAllergenRow.outdatedKey), findsNothing);
    });

    testWidgets('a failed tagging is not called outdated, as in the '
        'assessment', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.contains,
            'mjölk': TriState.contains,
          }, generatorVersion: 'failed'),
        ),
      );

      expect(find.byKey(RecipeAllergenRow.outdatedKey), findsNothing);
    });

    for (final (mode, theme) in themes) {
      testWidgets('$mode: the warning pair from the theme, readable', (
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
          theme: theme,
        );

        final context = tester.element(find.byKey(RecipeAllergenRow.draftKey));
        expectPair(
          tester,
          RecipeAllergenRow.draftKey,
          sv.ingredientDataUnverified,
          fill: context.modeColors.surfaceTintWarning,
          ink: AppModeColors.textWarning(theme.colorScheme.brightness),
        );
      });

      testWidgets('$mode: the degraded line in the danger pair, readable', (
        tester,
      ) async {
        await pumpAbout(
          tester,
          aboutRecipe(tagResult: allFree),
          theme: theme,
          degraded: true,
        );

        final context = tester.element(
          find.byKey(RecipeAllergenRow.degradedKey),
        );
        expectPair(
          tester,
          RecipeAllergenRow.degradedKey,
          sv.taggingDegradedWarning,
          fill: context.modeColors.surfaceTintDanger,
          ink: theme.colorScheme.onErrorContainer,
        );
      });
    }

    testWidgets('allergens hidden on recipe pages: no reliability line '
        'either', (tester) async {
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

      for (final key in _allKeys) {
        expect(find.byKey(key), findsNothing, reason: '$key');
      }
    });

    testWidgets('text at 2.0 on 320 dp: every line fits', (tester) async {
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
      for (final key in [
        containsRowKey,
        RecipeAllergenRow.degradedKey,
        uncheckedRowKey,
        RecipeAllergenRow.draftKey,
      ]) {
        expect(find.byKey(key), findsOne, reason: '$key');
      }
    });
  });
}
