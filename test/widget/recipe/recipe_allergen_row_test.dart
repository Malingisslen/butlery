/// Under the recipe page's fact row, a red tag names each allergen the viewer
/// tracks that the recipe contains, and a neutral tag each one whose verdict is
/// not known (Malin 2026-12-24), so an unchecked allergen is never found only
/// behind "Om receptet" (Malin's standing safety rule, restated 2026-12-21).
/// The whole area opens the "Om receptet" sheet, which holds the rest of the
/// assessment and the full disclaimer; the page says "Automatiskt bedömt, läs
/// förpackningen" once (Malin 2026-12-22).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';
import 'package:butlery/widgets/tagging/tag_status_badge.dart';

import 'recipe_about_harness.dart';

import '../../infrastructure/helpers/correction_reader.dart';

void main() {
  setUp(() => readRecipesAs(kViewerId));

  final allFree = {'gluten': TriState.free, 'mjölk': TriState.free};

  group('the contains tag', () {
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

      expect(headTags(tester), ['Gluten']);
      final tag = tester.widget<TagStatusBadge>(headTag('gluten'));
      expect(tag.icon, ButleryIcons.triangleAlert);
      expect(tag.semanticLabel, 'Innehåller gluten');
      // The tag and the note, nothing else.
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

      expectOneButton(tester, [
        'Innehåller gluten',
        'Innehåller mjölk',
        sv.recipeAllergenRowNote,
      ]);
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

        final context = tester.element(headTag('gluten'));
        expectPair(
          tester,
          'gluten',
          fill: context.modeColors.surfaceTintDanger,
          ink: theme.colorScheme.onErrorContainer,
        );
      });
    }
  });

  group('the unchecked tag', () {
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

        expect(headTags(tester), [
          for (final name in names.split(', '))
            '${name[0].toUpperCase()}${name.substring(1)} ej kontrollerat',
        ]);
        for (final name in names.split(', ')) {
          final tag = tester.widget<TagStatusBadge>(headTag(name));
          expect(tag.icon, ButleryIcons.info);
          expect(tag.tone, TagStatusTone.neutral);
        }
        expect(disclaimerOnPage, findsNothing);
        expect(noteAtHead, findsOneWidget);

        await openFromHead(tester);
        expect(sheet, findsOneWidget);
        expect(uncheckedInAbout, findsOneWidget);
        expect(disclaimerInAbout, findsOneWidget);
      });
    }

    testWidgets('comes after the contained ones, with the short note once', (
      tester,
    ) async {
      await pumpAbout(
        tester,
        // mjölk has no answer.
        aboutRecipe(tagResult: tagsOf({'gluten': TriState.contains})),
        prefs: const UserAllergenPreferences(
          trackedDietary: {},
          trackedAllergens: {'mjölk', 'gluten'},
        ),
      );

      expect(headTags(tester), ['Gluten', 'Mjölk ej kontrollerat']);
      expect(disclaimerOnPage, findsNothing);
      expect(noteAtHead, findsOneWidget);
      // The two tags and the note.
      expect(rowTexts, findsNWidgets(3));

      await openFromHead(tester);
      expect(uncheckedInAbout, findsOneWidget);
    });

    testWidgets('a manual "contains" on an untagged recipe: a red tag for '
        'it, a neutral one for the rest', (tester) async {
      await pumpAbout(
        tester,
        aboutRecipe(
          overrides: const TagOverrides(
            allergenOverrides: {'mjölk': TriState.contains},
          ),
        ),
      );

      expect(headTags(tester), ['Mjölk', 'Gluten ej kontrollerat']);
    });

    testWidgets('is one button for a screen reader that names the action, at '
        'least 48 dp tall', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpAbout(tester, aboutRecipe());

      expectOneButton(tester, [
        'Gluten ej kontrollerat',
        'Mjölk ej kontrollerat',
      ]);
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
          'gluten',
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
        expect(find.textContaining('ej kontrollerat'), findsNothing);
      });
    }

    /// The tags follow the sheet: they show exactly when the sheet they
    /// open says "Ej kontrollerat". Unverified ingredient data and a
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
        final onPage = headTags(tester).isNotEmpty;

        await openAbout(tester);
        final inSheet = uncheckedInAbout.evaluate().isNotEmpty;
        expect(onPage, inSheet);
        expect(
          uncheckedTrackedAllergens(
            recipe,
            tracking.trackedAllergens,
          ).isNotEmpty,
          inSheet,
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

    testWidgets('alone: the choice row stays, and the area with the short '
        'note under it is a button to the sheet', (tester) async {
      final handle = tester.ensureSemantics();
      final opened = await pumpRow(tester, mjolk);

      expect(becomes, findsOneWidget);
      expect(headTags(tester), isEmpty);
      expect(noteAtHead, findsOneWidget);
      expect(find.byType(AllergenDisclaimer), findsNothing);
      expectOneButton(tester, [sv.recipeAllergenRowNote]);
      await tester.tap(noteAtHead);
      await tester.tap(becomes);
      expect(opened, ['sheet', 'sheet']);
      handle.dispose();
    });

    for (final (other, label) in [
      (TriState.contains, 'Gluten'),
      (TriState.unknown, 'Gluten ej kontrollerat'),
    ]) {
      for (final textScale in [1.0, 2.0]) {
        testWidgets('beside a ${other.name} allergen at text $textScale on '
            '320 dp: the tag, the choice and the note, all inside', (
          tester,
        ) async {
          final opened = await pumpRow(tester, {
            ...mjolk,
            'gluten': other,
          }, textScale: textScale);

          expect(tester.takeException(), isNull);
          expect(headTags(tester), [label]);
          expect(becomes, findsOneWidget);
          expect(noteAtHead, findsOneWidget);
          final area = tester.getRect(find.byType(RecipeAllergenRow));
          for (final part in [headTag('gluten'), becomes, noteAtHead]) {
            final rect = tester.getRect(part);
            expect(rect.left, greaterThanOrEqualTo(area.left));
            expect(rect.right, lessThanOrEqualTo(320));
            expect(rect.bottom, lessThanOrEqualTo(area.bottom));
          }
          await tester.tap(headTag('gluten'));
          expect(opened, ['sheet']);
        });
      }
    }

    for (final (name, status) in [
      ('a choice row alone', mjolk),
      ('a red tag', {...mjolk, 'gluten': TriState.contains}),
      ('a neutral tag', {...mjolk, 'gluten': TriState.unknown}),
    ]) {
      testWidgets('without a way to the sheet, $name keeps the full '
          'disclaimer on the page', (tester) async {
        await pumpRow(tester, status, canOpen: false);

        expect(becomes, findsOneWidget);
        expect(find.byType(AllergenDisclaimer), findsOneWidget);
        expect(noteAtHead, findsNothing);
        expect(find.byType(ButleryTapTarget), findsNothing);
      });
    }
  });

  testWidgets('allergens hidden on recipe pages: no tags', (tester) async {
    await pumpAbout(
      tester,
      aboutRecipe(tagResult: tagsOf({'gluten': TriState.contains})),
      prefs: tracking.copyWith(showOnDetail: false),
    );

    expect(rowTexts, findsNothing);
  });
}
