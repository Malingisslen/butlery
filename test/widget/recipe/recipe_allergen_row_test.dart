/// Spår B 3c: under the recipe page's fact row, a red line names the
/// viewer's contained allergens, and nothing else stands there (Malin
/// 2026-12-11): "Ej kontrollerat" and the assessment sit in the collapsed
/// "Om receptet".
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/tagging/allergen_status_badge.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';

import 'recipe_about_harness.dart';

void main() {
  group('the contains row', () {
    testWidgets('names the tracked allergens the recipe contains, with an '
        'icon', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.contains,
            'mjölk': TriState.free,
            // Contained but not tracked: not the viewer's concern here.
            'ägg': TriState.contains,
          }),
        ),
      );

      expect(find.byKey(containsRowKey), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(containsRowKey),
          matching: find.text(sv.recipeAllergenRowContains('gluten')),
        ),
        findsOneWidget,
      );
      expect(
        iconIn(containsRowKey, ButleryIcons.triangleAlert),
        findsOneWidget,
      );
      // The line and the disclaimer, nothing else.
      expect(rowTexts, findsNWidgets(2));
    });

    final hidden = <String, (Recipe, UserAllergenPreferences)>{
      'a tracked allergen is free': (
        aboutRecipe(tagResult: tagsOf({'gluten': TriState.free})),
        tracking,
      ),
      'the recipe was never tagged': (aboutRecipe(), tracking),
      'the user marked the found allergen as ok': (
        aboutRecipe(
          tagResult: tagsOf({'gluten': TriState.contains}),
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.free},
          ),
        ),
        tracking,
      ),
      'the contained allergen is not tracked': (
        aboutRecipe(tagResult: tagsOf({'ägg': TriState.contains})),
        tracking,
      ),
    };
    for (final MapEntry(key: name, value: (recipe, prefs)) in hidden.entries) {
      testWidgets('is absent, and the head says nothing, when $name', (
        tester,
      ) async {
        await pumpAbout(tester, recipe, prefs: prefs);
        expect(find.byKey(containsRowKey), findsNothing);
        expect(rowTexts, findsNothing);
      });
    }

    testWidgets('is one button for a screen reader, at least 48 dp tall', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.contains,
            'mjölk': TriState.contains,
          }),
        ),
      );

      expectOneButton(
        tester,
        sv.recipeAllergenRowContains('gluten, mjölk'),
        containsRowKey,
      );
      handle.dispose();
    });

    for (final (mode, theme) in themes) {
      testWidgets('$mode: the danger pair from the theme, readable', (
        tester,
      ) async {
        await pumpAbout(
          tester,
          aboutRecipe(tagResult: tagsOf({'gluten': TriState.contains})),
          theme: theme,
        );

        final context = tester.element(find.byKey(containsRowKey));
        expectPair(
          tester,
          containsRowKey,
          sv.recipeAllergenRowContains('gluten'),
          fill: context.modeColors.surfaceTintDanger,
          ink: theme.colorScheme.onErrorContainer,
        );
      });
    }
  });

  group('"Ej kontrollerat" is in Om receptet, not at the head', () {
    testWidgets('a tracked allergen the tagger has not settled', (
      tester,
    ) async {
      // gluten has no answer at all; mjölk is settled.
      await pumpAbout(
        tester,
        aboutRecipe(tagResult: tagsOf({'mjölk': TriState.free})),
      );

      expect(rowTexts, findsNothing);
      expect(find.text(sv.allergenUncheckedLabel), findsNothing);

      await openAbout(tester);
      expect(inAbout(find.byType(AllergenUncheckedMark)), findsOneWidget);
      expect(inAbout(find.text(sv.allergenUncheckedDetail)), findsOneWidget);
    });

    testWidgets('follows the shared verdict: a FREE on a partly read recipe '
        'is unchecked', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.free,
            'mjölk': TriState.free,
          }, coverage: 0.5),
        ),
      );

      expect(rowTexts, findsNothing);
      await openAbout(tester);
      expect(inAbout(find.byType(AllergenUncheckedMark)), findsOneWidget);
      expect(
        tester
            .widgetList<AllergenStatusBadge>(find.byType(AllergenStatusBadge))
            .map((b) => b.status),
        isNot(contains(TriState.free)),
      );
    });

    testWidgets('a recipe that was never tagged', (tester) async {
      await pumpAbout(tester, aboutRecipe());

      expect(rowTexts, findsNothing);
      expect(find.text(sv.allergenUncheckedLabel), findsNothing);

      await openAbout(tester);
      expect(inAbout(find.byType(AllergenUncheckedMark)), findsOneWidget);
      expect(inAbout(find.text(sv.allergenUncheckedDetail)), findsOneWidget);
    });

    testWidgets('contains and unchecked together: only the red line at the '
        'head, which opens the section holding "Ej kontrollerat"', (
      tester,
    ) async {
      await pumpAbout(
        tester,
        aboutRecipe(tagResult: tagsOf({'gluten': TriState.contains})),
      );

      expect(find.text(sv.recipeAllergenRowContains('gluten')), findsOne);
      expect(rowTexts, findsNWidgets(2));
      expect(find.text(sv.allergenUncheckedLabel), findsNothing);

      await tester.tap(find.byKey(containsRowKey));
      await tester.pumpAndSettle();

      expect(find.byType(TagResultDisplay), findsOneWidget);
      expect(inAbout(find.byType(AllergenUncheckedMark)), findsOneWidget);
      expect(disclaimer, findsOneWidget);
      expect(disclaimerAtHead, findsOneWidget);
    });

    testWidgets('a manual "contains" on an untagged recipe: the red line at '
        'the head, "Ej kontrollerat" in the section', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          overrides: const TagOverrides(
            allergenOverrides: {'mjölk': TriState.contains},
          ),
        ),
      );

      expect(find.text(sv.recipeAllergenRowContains('mjölk')), findsOne);
      expect(rowTexts, findsNWidgets(2));

      await openAbout(tester);
      expect(inAbout(find.byType(AllergenUncheckedMark)), findsOne);
    });

    testWidgets('nothing at the head is a button for a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(tester, aboutRecipe());

      expect(
        find.bySemanticsLabel(
          RegExp(RegExp.escape(sv.a11yRecipeAllergenRowOpen)),
        ),
        findsNothing,
      );
      handle.dispose();
    });
  });

  testWidgets('allergens hidden on recipe pages: no row', (tester) async {
    await pumpAbout(
      tester,
      aboutRecipe(tagResult: tagsOf({'gluten': TriState.contains})),
      prefs: tracking.copyWith(showOnDetail: false),
    );

    expect(find.byKey(containsRowKey), findsNothing);
    expect(rowTexts, findsNothing);
  });
}
