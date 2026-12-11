/// Spår B 3c: under the fact row a red row names the viewer's contained
/// allergens, with the disclaimer under it; the full assessment lives in the
/// collapsed "Om receptet" section, which the row opens. With no red row the
/// disclaimer is inside the section (Malin 2026-12-11). It is on the page at
/// most once.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/widgets/tagging/allergen_status_badge.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';

import 'recipe_about_harness.dart';

void main() {
  group('Om receptet', () {
    final tagged = aboutRecipe(
      tagResult: tagsOf({'gluten': TriState.contains, 'mjölk': TriState.free}),
    );

    testWidgets('starts collapsed: the heading, nothing under it; the '
        'disclaimer at the head', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(tester, tagged);

      expect(find.text(sv.recipeAboutTitle), findsOneWidget);
      expect(find.text(aboutDescription, skipOffstage: false), findsNothing);
      expect(
        find.byType(TagResultDisplay, skipOffstage: false),
        findsNothing,
      );
      expect(disclaimer, findsOneWidget);
      expect(disclaimerAtHead, findsOneWidget);
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(RegExp(sv.a11yRecipeAboutToggle)),
        ),
        isSemantics(
          isButton: true,
          hasExpandedState: true,
          isExpanded: false,
          isHeader: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('opened, it holds the description and the whole assessment, '
        'and the disclaimer is still once on the page, at the head; closed '
        'again, they go', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(tester, tagged);
      await openAbout(tester);

      expect(find.text(aboutDescription), findsOneWidget);
      expect(find.byType(TagResultDisplay), findsOneWidget);
      expect(
        tester
            .widgetList<AllergenStatusBadge>(find.byType(AllergenStatusBadge))
            .map((b) => (b.allergen, b.status)),
        containsAll([
          ('gluten', TriState.contains),
          ('mjölk', TriState.free),
        ]),
      );
      expect(disclaimer, findsOneWidget);
      expect(disclaimerInAbout, findsNothing);
      // Read once by a screen reader too.
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(sv.allergenDisclaimer))),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(RegExp(sv.a11yRecipeAboutToggle)),
        ),
        isSemantics(hasExpandedState: true, isExpanded: true),
      );

      await openAbout(tester);
      expect(find.byType(TagResultDisplay, skipOffstage: false), findsNothing);
      expect(disclaimer, findsOneWidget);
      expect(find.text(aboutDescription, skipOffstage: false), findsNothing);
      handle.dispose();
    });

    testWidgets('the row opens it and brings it into view', (tester) async {
      await pumpAbout(tester, tagged);
      final viewport = tester.getRect(find.byType(Scaffold));
      // Premise: the section starts below the screen.
      expect(
        tester.getRect(find.text(sv.recipeAboutTitle)).top,
        greaterThan(viewport.bottom),
      );

      await tester.tap(find.byKey(containsRowKey));
      await tester.pumpAndSettle();

      expect(find.byType(TagResultDisplay), findsOneWidget);
      expect(disclaimer, findsOneWidget);
      final heading = tester.getRect(find.text(sv.recipeAboutTitle));
      expect(heading.top, greaterThanOrEqualTo(viewport.top));
      expect(heading.bottom, lessThanOrEqualTo(viewport.bottom));
    });

    testWidgets('an untagged recipe says it is unchecked, and the page '
        'carries no disclaimer when no "contains" line is shown', (
      tester,
    ) async {
      await pumpAbout(tester, aboutRecipe());
      await openAbout(tester);

      expect(find.byType(AllergenUncheckedMark), findsOneWidget);
      expect(find.text(sv.allergenUncheckedDetail), findsOneWidget);
      expect(disclaimer, findsNothing);
    });

    testWidgets('an untagged recipe with a manual "contains": the disclaimer '
        'once, at the head under the line', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.contains},
          ),
        ),
      );
      await openAbout(tester);

      expect(find.byType(AllergenUncheckedMark), findsOneWidget);
      expect(disclaimer, findsOneWidget);
      expect(disclaimerAtHead, findsOneWidget);
    });

    testWidgets('a tagged recipe with nothing contained: no row, and the '
        'disclaimer once, inside the opened section', (tester) async {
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

    testWidgets('with allergens hidden on recipe pages it holds only the '
        'description', (tester) async {
      await pumpAbout(
        tester,
        tagged,
        prefs: tracking.copyWith(showOnDetail: false),
      );
      await openAbout(tester);

      expect(find.text(aboutDescription), findsOneWidget);
      expect(find.byType(TagResultDisplay), findsNothing);
      expect(disclaimer, findsNothing);
    });

    testWidgets('is not drawn when it would be empty', (tester) async {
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
  });

  testWidgets('text at 2.0 on a 320 dp screen: the row and the opened '
      'section fit', (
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
        // No answer from the tagger: "Ej kontrollerat" in the section.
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
    await tester.tap(find.byKey(containsRowKey));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(disclaimer, findsOneWidget);
    // The row grows with its text instead of cutting it.
    final row = tester.getSize(find.byKey(containsRowKey));
    final label = tester.getSize(
      find.text(
        sv.recipeAllergenRowContains('gluten, mjölk, ägg, nötter, jordnötter'),
      ),
    );
    expect(row.height, greaterThan(label.height));
    // The unchecked allergens are not named at the head; the opened section
    // says "Ej kontrollerat".
    expect(rowTexts, findsNWidgets(2));
    expect(inAbout(find.byType(AllergenUncheckedMark)), findsOneWidget);
  });
}
