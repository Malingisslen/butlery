/// Spår B 3c: under the recipe page's fact row, a red line names the
/// viewer's contained allergens (Malin 2026-12-11) and a neutral line names
/// the tracked allergens whose verdict is not known, so an unchecked allergen
/// is never found only behind "Om receptet" (Malin's standing safety rule,
/// restated 2026-12-21). Both lines open the "Om receptet" sheet (Malin
/// 2026-12-20), which holds the rest of the assessment and the full
/// disclaimer; the page says "Automatiskt bedömt, läs förpackningen" once
/// (Malin 2026-12-22).
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart'
    show ButleryChevron;
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart';
import 'package:butlery/widgets/tagging/allergen_status_badge.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';

import 'recipe_about_harness.dart';

import '../../infrastructure/helpers/correction_reader.dart';

void main() {
  setUp(() => readRecipesAs(kViewerId));

  final allFree = {'gluten': TriState.free, 'mjölk': TriState.free};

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
      // The line and its note, nothing else.
      expect(rowTexts, findsNWidgets(2));
    });

    // Every tracked allergen is settled in these, so the head says nothing.
    final hidden = <String, (Recipe, UserAllergenPreferences)>{
      'every tracked allergen is free': (
        aboutRecipe(tagResult: tagsOf(allFree)),
        tracking,
      ),
      'the user marked the found allergen as ok': (
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.contains,
            'mjölk': TriState.free,
          }),
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.free},
          ),
        ).correctedBy(),
        tracking,
      ),
      'the contained allergen is not tracked': (
        aboutRecipe(tagResult: tagsOf({...allFree, 'ägg': TriState.contains})),
        tracking,
      ),
    };
    for (final MapEntry(key: name, value: (recipe, prefs)) in hidden.entries) {
      testWidgets('is absent, and the head says nothing, when $name', (
        tester,
      ) async {
        await pumpAbout(tester, recipe, prefs: prefs);
        expect(find.byKey(containsRowKey), findsNothing);
        expect(find.byKey(uncheckedRowKey), findsNothing);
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
          aboutRecipe(
            tagResult: tagsOf({
              'gluten': TriState.contains,
              'mjölk': TriState.free,
            }),
          ),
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
    /// Each way a tracked allergen's verdict ends up not known, with the
    /// names the row must give. gluten and mjölk are tracked, in that order.
    final unchecked = <String, (Recipe, bool, String)>{
      'the recipe was never tagged': (aboutRecipe(), false, 'gluten, mjölk'),
      'the tagger gave a tracked allergen no answer': (
        aboutRecipe(tagResult: tagsOf({'mjölk': TriState.free})),
        false,
        'gluten',
      ),
      'the tagger answered UNKNOWN for a tracked allergen': (
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.free,
            'mjölk': TriState.unknown,
          }),
        ),
        false,
        'mjölk',
      ),
      'a FREE on a partly read recipe': (
        aboutRecipe(tagResult: tagsOf(allFree, coverage: 0.5)),
        false,
        'gluten, mjölk',
      ),
      'a FREE from an outdated tag generator': (
        aboutRecipe(tagResult: tagsOf(allFree, generatorVersion: '0.0.1')),
        false,
        'gluten, mjölk',
      ),
      'a FREE under a baked-in part that is still missing': (
        aboutRecipe(tagResult: tagsOf(allFree), missingPart: true),
        false,
        'gluten, mjölk',
      ),
      'a degraded tagger and a recipe never tagged': (
        aboutRecipe(),
        true,
        'gluten, mjölk',
      ),
      'unverified ingredient data with a tracked allergen not settled': (
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.unknown,
            'mjölk': TriState.free,
          }, hasDraftIngredients: true),
        ),
        false,
        'gluten',
      ),
    };

    for (final MapEntry(key: name, value: (recipe, degraded, names))
        in unchecked.entries) {
      testWidgets('shows on the page when $name, names "$names", opens the '
          'sheet that says "Ej kontrollerat"; the short note once on the '
          'page and the full disclaimer once in the sheet', (tester) async {
        await pumpAbout(tester, recipe, degraded: degraded);

        expect(find.byKey(containsRowKey), findsNothing);
        expect(find.byKey(uncheckedRowKey), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(uncheckedRowKey),
            matching: find.text(uncheckedText(names)),
          ),
          findsOneWidget,
        );
        expect(iconIn(uncheckedRowKey, ButleryIcons.info), findsOneWidget);
        expect(disclaimerOnPage, findsNothing);
        expect(
          find.descendant(
            of: find.byKey(uncheckedRowKey),
            matching: noteAtHead,
          ),
          findsOneWidget,
        );
        expect(noteAtHead, findsOneWidget);

        await openFromUnchecked(tester);
        expect(sheet, findsOneWidget);
        expect(inAbout(find.byType(AllergenUncheckedMark)), findsOneWidget);
        expect(disclaimerInAbout, findsOneWidget);
      });
    }

    testWidgets('with a contained allergen: the red row stays, and the neutral '
        'row sits under it; the short note once, in the red row; each opens '
        'the sheet', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(tagResult: tagsOf({'gluten': TriState.contains})),
      );

      expect(find.text(sv.recipeAllergenRowContains('gluten')), findsOne);
      expect(find.text(uncheckedText('mjölk')), findsOne);
      final red = tester.getRect(find.byKey(containsRowKey));
      final neutral = tester.getRect(find.byKey(uncheckedRowKey));
      expect(neutral.top, greaterThanOrEqualTo(red.bottom));
      expect(disclaimerOnPage, findsNothing);
      expect(
        find.descendant(of: find.byKey(containsRowKey), matching: noteAtHead),
        findsOneWidget,
      );
      // The two lines and the note.
      expect(rowTexts, findsNWidgets(3));

      await openFromHead(tester);
      expect(inAbout(find.byType(AllergenUncheckedMark)), findsOneWidget);
      await closeSheet(tester);
      await openFromUnchecked(tester);
      expect(inAbout(find.byType(TagResultDisplay)), findsOneWidget);
      expect(inAbout(find.byType(AllergenUncheckedMark)), findsOneWidget);
    });

    testWidgets('a manual "contains" on an untagged recipe: the red line for '
        'it, the neutral line for the rest', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          overrides: const TagOverrides(
            allergenOverrides: {'mjölk': TriState.contains},
          ),
        ),
      );

      expect(find.text(sv.recipeAllergenRowContains('mjölk')), findsOne);
      expect(find.text(uncheckedText('gluten')), findsOne);
      expect(rowTexts, findsNWidgets(3));
    });

    testWidgets('names the allergens by their localized names, in tracking '
        'order', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(),
        prefs: const UserAllergenPreferences(
          trackedDietary: {},
          trackedAllergens: {'jordnötter', 'gluten'},
        ),
      );

      expect(find.text(uncheckedText('jordnötter, gluten')), findsOne);
    });

    testWidgets('is one button for a screen reader that names the action, at '
        'least 48 dp tall', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(tester, aboutRecipe());

      expectOneButton(tester, uncheckedText('gluten, mjölk'), uncheckedRowKey);
      handle.dispose();
    });

    for (final (mode, theme) in themes) {
      testWidgets('$mode: the neutral pair from the theme, readable', (
        tester,
      ) async {
        await pumpAbout(tester, aboutRecipe(), theme: theme);

        final cs = theme.colorScheme;
        expectPair(
          tester,
          uncheckedRowKey,
          uncheckedText('gluten, mjölk'),
          fill: cs.surfaceContainerHighest,
          ink: cs.onSurfaceVariant,
        );
      });
    }

    final absent = <String, (Recipe, UserAllergenPreferences)>{
      'allergens are hidden on recipe pages': (
        aboutRecipe(),
        tracking.copyWith(showOnDetail: false),
      ),
      'nothing is tracked': (
        aboutRecipe(),
        const UserAllergenPreferences(
          trackedDietary: {},
          trackedAllergens: {},
        ),
      ),
      'every tracked allergen is contained': (
        aboutRecipe(
          tagResult: tagsOf({
            'gluten': TriState.contains,
            'mjölk': TriState.contains,
          }),
        ),
        tracking,
      ),
    };
    for (final MapEntry(key: name, value: (recipe, prefs)) in absent.entries) {
      testWidgets('is absent when $name', (tester) async {
        await pumpAbout(tester, recipe, prefs: prefs);
        expect(find.byKey(uncheckedRowKey), findsNothing);
        expect(find.text(sv.allergenUncheckedLabel), findsNothing);
      });
    }

    /// The row follows the sheet: it shows exactly when the sheet the row
    /// opens says "Ej kontrollerat". Unverified ingredient data and a
    /// degraded tagger do not make a settled verdict unchecked in the sheet
    /// (draft data keeps its FREE, accepted deviation 2026-07-01), so they do
    /// not on the page either; the sheet says them in their own lines.
    final parity = <String, (Recipe, bool)>{
      'all free': (aboutRecipe(tagResult: tagsOf(allFree)), false),
      'all free, unverified ingredient data': (
        aboutRecipe(tagResult: tagsOf(allFree, hasDraftIngredients: true)),
        false,
      ),
      'all free, degraded tagger': (
        aboutRecipe(tagResult: tagsOf(allFree)),
        true,
      ),
      'never tagged': (aboutRecipe(), false),
      'partly read': (
        aboutRecipe(tagResult: tagsOf(allFree, coverage: 0.99)),
        false,
      ),
      'missing part': (
        aboutRecipe(tagResult: tagsOf(allFree), missingPart: true),
        false,
      ),
    };
    for (final MapEntry(key: name, value: (recipe, degraded))
        in parity.entries) {
      testWidgets('$name: on the page exactly when the sheet says "Ej '
          'kontrollerat"', (tester) async {
        await pumpAbout(tester, recipe, degraded: degraded);
        final onPage = find.byKey(uncheckedRowKey).evaluate().length;

        await openAbout(tester);
        final inSheet = inAbout(
          find.byType(AllergenUncheckedMark),
        ).evaluate().length;
        expect(onPage, inSheet);
        expect(
          uncheckedTrackedAllergens(recipe, tracking.trackedAllergens).length,
          inSheet == 0 ? 0 : greaterThan(0),
        );
      });
    }
  });

  group('with a choice that frees the recipe', () {
    /// mjölk is contained and free with margarin, as the page reads it.
    ChoiceDisplay? choiceOf(ChoiceKeyKind kind, String key) => key == 'mjölk'
        ? const ChoiceDisplay(
            picks: ['margarin'],
            lines: ['smör eller margarin'],
          )
        : null;

    Future<List<String>> pumpRow(
      WidgetTester tester,
      Map<String, TriState> status, {
      bool canOpen = true,
      double textScale = 1.0,
    }) async {
      final opened = <String>[];
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final row = RecipeAllergenRow(
        recipe: aboutRecipe(tagResult: tagsOf(status)),
        prefs: tracking,
        onOpenAssessment: canOpen ? () => opened.add('sheet') : null,
        freeWithChoice: const {'mjölk'},
        choiceOf: choiceOf,
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('sv'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme,
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: app!,
          ),
          home: Scaffold(body: SingleChildScrollView(child: row)),
        ),
      );
      return opened;
    }

    final becomes = find.textContaining('om du väljer margarin');
    final mjolk = {'gluten': TriState.free, 'mjölk': TriState.contains};

    testWidgets('alone: the choice row stays, and the short note under it is '
        'a button to the sheet', (tester) async {
      final handle = tester.ensureSemantics();
      final opened = await pumpRow(tester, mjolk);

      expect(becomes, findsOneWidget);
      expect(find.byKey(containsRowKey), findsNothing);
      expect(find.byKey(uncheckedRowKey), findsNothing);
      expect(noteAtHead, findsOneWidget);
      expect(find.byType(AllergenDisclaimer), findsNothing);
      expectOneButton(
        tester,
        sv.recipeAllergenRowNote,
        RecipeAllergenRow.noteKey,
      );
      await tester.tap(find.byKey(RecipeAllergenRow.noteKey));
      expect(opened, ['sheet']);
      handle.dispose();
    });

    for (final (other, key) in [
      (TriState.contains, containsRowKey),
      (TriState.unknown, uncheckedRowKey),
    ]) {
      testWidgets('beside a ${other.name} allergen: both rows, and the note '
          'once, in the row that opens the sheet', (tester) async {
        final opened = await pumpRow(tester, {...mjolk, 'gluten': other});

        expect(becomes, findsOneWidget);
        expect(find.byKey(RecipeAllergenRow.noteKey), findsNothing);
        expect(noteAtHead, findsOneWidget);
        await tester.tap(noteAtHead);
        expect(opened, ['sheet']);
        expect(
          find.descendant(of: find.byKey(key), matching: noteAtHead),
          findsOneWidget,
        );
      });

      testWidgets('beside a ${other.name} allergen, text at 2.0 on 320 dp: '
          'nothing overflows or is cut', (tester) async {
        await pumpRow(tester, {...mjolk, 'gluten': other}, textScale: 2.0);

        expect(tester.takeException(), isNull);
        final row = tester.getRect(find.byKey(key));
        final note = tester.getRect(noteAtHead);
        expect(row.contains(note.topLeft), isTrue);
        expect(row.bottom, greaterThanOrEqualTo(note.bottom));
        expect(
          tester.renderObject<RenderParagraph>(noteAtHead).didExceedMaxLines,
          isFalse,
        );
      });
    }

    for (final (name, status) in [
      ('a choice row alone', mjolk),
      ('a red row', {...mjolk, 'gluten': TriState.contains}),
      ('a neutral row', {...mjolk, 'gluten': TriState.unknown}),
    ]) {
      testWidgets('without a way to the sheet, $name keeps the full '
          'disclaimer on the page', (tester) async {
        await pumpRow(tester, status, canOpen: false);

        expect(becomes, findsOneWidget);
        expect(find.byType(AllergenDisclaimer), findsOneWidget);
        expect(noteAtHead, findsNothing);
        expect(find.byType(ButleryChevron), findsNothing);
      });
    }
  });

  testWidgets('the lines run edge to edge from the top, for the card around '
      'them', (tester) async {
    await pumpAbout(
      tester,
      aboutRecipe(tagResult: tagsOf({'gluten': TriState.contains})),
    );

    final card = tester.getRect(find.byType(RecipeAllergenRow));
    final red = tester.getRect(find.byKey(containsRowKey));
    final neutral = tester.getRect(find.byKey(uncheckedRowKey));
    expect(red.topLeft, card.topLeft);
    expect(red.right, card.right);
    expect(neutral.left, card.left);
    expect(neutral.bottomRight, card.bottomRight);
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
