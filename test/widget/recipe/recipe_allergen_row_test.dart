/// Spår B 3c: under the recipe page's fact row, a red line names the
/// viewer's contained allergens and a neutral one the unchecked, while the
/// assessment itself sits in the collapsed "Om receptet".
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
      // Every tracked allergen is settled: no unchecked row.
      expect(find.byKey(uncheckedRowKey), findsNothing);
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
      testWidgets('is absent when $name', (tester) async {
        await pumpAbout(tester, recipe, prefs: prefs);
        expect(find.byKey(containsRowKey), findsNothing);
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

  group('the unchecked row', () {
    testWidgets('names the tracked allergens the tagger has not settled', (
      tester,
    ) async {
      // gluten has no answer at all; mjölk is settled.
      await pumpAbout(
        tester,
        aboutRecipe(tagResult: tagsOf({'mjölk': TriState.free})),
      );

      expect(
        find.descendant(
          of: find.byKey(uncheckedRowKey),
          matching: find.text(sv.recipeAllergenRowUnchecked('gluten')),
        ),
        findsOneWidget,
      );
      expect(iconIn(uncheckedRowKey, ButleryIcons.info), findsOneWidget);
      expect(find.byKey(containsRowKey), findsNothing);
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

      expect(
        find.text(sv.recipeAllergenRowUnchecked('gluten, mjölk')),
        findsOneWidget,
      );
    });

    testWidgets('a recipe that was never tagged says "Ej kontrollerat"', (
      tester,
    ) async {
      await pumpAbout(tester, aboutRecipe());

      expect(
        find.descendant(
          of: find.byKey(uncheckedRowKey),
          matching: find.text(sv.allergenUncheckedLabel),
        ),
        findsOneWidget,
      );
    });

    testWidgets('contains and unchecked together: both rows, contains first', (
      tester,
    ) async {
      await pumpAbout(
        tester,
        aboutRecipe(tagResult: tagsOf({'gluten': TriState.contains})),
      );

      expect(find.text(sv.recipeAllergenRowContains('gluten')), findsOne);
      expect(find.text(sv.recipeAllergenRowUnchecked('mjölk')), findsOne);
      expect(
        tester.getRect(find.byKey(containsRowKey)).bottom,
        lessThanOrEqualTo(tester.getRect(find.byKey(uncheckedRowKey)).top),
      );
    });

    testWidgets('a manual "contains" on an untagged recipe shows both rows', (
      tester,
    ) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          overrides: const TagOverrides(
            allergenOverrides: {'mjölk': TriState.contains},
          ),
        ),
      );

      expect(find.text(sv.recipeAllergenRowContains('mjölk')), findsOne);
      expect(
        find.descendant(
          of: find.byKey(uncheckedRowKey),
          matching: find.text(sv.allergenUncheckedLabel),
        ),
        findsOne,
      );
    });

    testWidgets('opens Om receptet', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(tagResult: tagsOf({'mjölk': TriState.free})),
      );

      await tester.tap(find.byKey(uncheckedRowKey));
      await tester.pumpAndSettle();

      expect(find.byType(TagResultDisplay), findsOneWidget);
      expect(find.byType(AllergenUncheckedMark), findsOneWidget);
      expect(disclaimer, findsOneWidget);
    });

    testWidgets('is one button for a screen reader, at least 48 dp tall', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(tester, aboutRecipe());

      expectOneButton(tester, sv.allergenUncheckedLabel, uncheckedRowKey);
      handle.dispose();
    });

    for (final (mode, theme) in themes) {
      testWidgets('$mode: the neutral pair from the theme, readable', (
        tester,
      ) async {
        await pumpAbout(tester, aboutRecipe(), theme: theme);

        expectPair(
          tester,
          uncheckedRowKey,
          sv.allergenUncheckedLabel,
          fill: theme.colorScheme.surfaceContainerHighest,
          ink: theme.colorScheme.onSurfaceVariant,
        );
      });
    }
  });

  testWidgets('allergens hidden on recipe pages: neither row', (tester) async {
    await pumpAbout(
      tester,
      aboutRecipe(tagResult: tagsOf({'gluten': TriState.contains})),
      prefs: tracking.copyWith(showOnDetail: false),
    );

    expect(find.byKey(containsRowKey), findsNothing);
    expect(find.byKey(uncheckedRowKey), findsNothing);
  });
}
