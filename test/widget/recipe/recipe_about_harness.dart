/// Shared harness for the recipe page's allergen row and "Om receptet"
/// tests (spår B 3c): the row, a stand-in for the lists and the section,
/// inside one scope as the recipe page has them. The head rows and the
/// "Om receptet" row open the same sheet (Malin 2026-12-20).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/buttons/butlery_close_button.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/recipe/recipe_about_section.dart';
import 'package:butlery/widgets/recipe/recipe_about_sheet.dart';
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart';
import 'package:butlery/widgets/tagging/allergen_correction_line.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';

import '../../infrastructure/factories/recipe_factory.dart';

const containsRowKey = RecipeAllergenRow.containsKey;
const uncheckedRowKey = RecipeAllergenRow.uncheckedKey;
const aboutDescription = 'En varm gryta för kalla kvällar.';
const aboutPageKey = ValueKey('about-page');
final sv = AppLocalizationsSv();

TagResult tagsOf(
  Map<String, TriState> allergens, {
  double coverage = 1.0,
  String generatorVersion = kTagGeneratorVersion,
  bool hasDraftIngredients = false,
}) => TagResult(
  tags: const {},
  allergenStatus: allergens,
  dietaryStatus: const {},
  coverage: coverage,
  generatedAt: DateTime(2026, 1, 1),
  generatorVersion: generatorVersion,
  hasDraftIngredients: hasDraftIngredients,
);

/// [missingPart] gives the recipe a baked-in part that is still missing.
Recipe aboutRecipe({
  TagResult? tagResult,
  TagOverrides? overrides,
  String description = aboutDescription,
  bool missingPart = false,
  List<String> personalTagIds = const [],
}) {
  final recipe = RecipeFactory.build(
    id: 'r1',
    title: 'Gryta',
    description: description,
    imageUrls: [],
    personalTagIds: personalTagIds,
  ).copyWith(tagResult: tagResult, tagOverrides: overrides);
  if (missingPart) {
    recipe.core.embeddedParts = const [
      EmbeddedPart(
        heading: 'Pajdeg',
        sourceTitle: 'Pajdeg',
        status: EmbeddedPartStatus.missing,
      ),
    ];
  }
  return recipe;
}

const tracking = UserAllergenPreferences(
  trackedDietary: {},
  trackedAllergens: {'gluten', 'mjölk'},
);

/// The row at the top, a stand-in for the lists, and the section below, all
/// inside one scope as the recipe page has them. [wide] puts the row and the
/// section in two columns, as the tablet layout can.
Widget aboutPage(
  Recipe recipe,
  UserAllergenPreferences prefs, {
  bool degraded = false,
  bool wide = false,
  ConfirmAllergen? onConfirmAllergen,
}) => RecipeAboutScope(
  child: Builder(
    builder: (context) {
      final row = RecipeAllergenRow(
        recipe: recipe,
        prefs: prefs,
        onOpenAssessment: RecipeAboutScope.maybeOf(context)?.reveal,
      );
      final section = RecipeAboutSection(
        recipe: recipe,
        prefs: prefs,
        onResetAllergenOverride: (_) {},
        onConfirmAllergen: onConfirmAllergen,
        isTaggingDegraded: degraded,
      );
      if (wide) {
        return Row(
          key: aboutPageKey,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: row),
            Expanded(child: section),
          ],
        );
      }
      return Column(
        key: aboutPageKey,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [row, const SizedBox(height: 1400), section],
      );
    },
  ),
);

Future<void> pumpAbout(
  WidgetTester tester,
  Recipe recipe, {
  UserAllergenPreferences prefs = tracking,
  ThemeData? theme,
  double textScale = 1.0,
  Size size = const Size(360, 800),
  bool degraded = false,
  bool wide = false,
  ValueListenable<Recipe>? recipeListenable,
  ConfirmAllergen? onConfirmAllergen,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('sv'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: theme ?? AppTheme.lightTheme,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: app!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: recipeListenable == null
              ? aboutPage(
                  recipe,
                  prefs,
                  degraded: degraded,
                  wide: wide,
                  onConfirmAllergen: onConfirmAllergen,
                )
              : ValueListenableBuilder<Recipe>(
                  valueListenable: recipeListenable,
                  builder: (_, shown, _) => aboutPage(
                    shown,
                    prefs,
                    degraded: degraded,
                    wide: wide,
                    onConfirmAllergen: onConfirmAllergen,
                  ),
                ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The "Om receptet" row on the page; the sheet's head has the same text.
Finder get aboutRow => find.descendant(
  of: find.byType(RecipeAboutSection),
  matching: find.text(sv.recipeAboutTitle),
);

/// Taps the "Om receptet" row, which opens the sheet.
Future<void> openAbout(WidgetTester tester) async {
  await tester.ensureVisible(aboutRow);
  await tester.tap(aboutRow);
  await tester.pumpAndSettle();
}

/// Taps the red row at the head, which opens the sheet.
Future<void> openFromHead(WidgetTester tester) async {
  await tester.tap(find.byKey(containsRowKey));
  await tester.pumpAndSettle();
}

/// Taps the neutral "Ej kontrollerat" row at the head, which opens the sheet.
Future<void> openFromUnchecked(WidgetTester tester) async {
  await tester.tap(find.byKey(uncheckedRowKey));
  await tester.pumpAndSettle();
}

/// The neutral row's text, "Ej kontrollerat: …", naming [allergens].
String uncheckedText(String allergens) =>
    sv.recipeAllergenRowUnchecked(allergens);

Future<void> closeSheet(WidgetTester tester) async {
  await tester.tap(find.byType(ButleryCloseButton));
  await tester.pumpAndSettle();
}

/// The open "Om receptet" sheet.
Finder get sheet => find.byType(RecipeAboutSheet);

Finder get disclaimer => find.byType(AllergenDisclaimer, skipOffstage: false);

/// The disclaimer on the page behind any sheet.
Finder get disclaimerOnPage => find.descendant(
  of: find.byKey(aboutPageKey, skipOffstage: false),
  matching: find.byType(AllergenDisclaimer, skipOffstage: false),
  skipOffstage: false,
);

/// The short note in the allergen lines at the head of the page, also behind
/// a sheet.
Finder get noteAtHead => find.descendant(
  of: find.byType(RecipeAllergenRow, skipOffstage: false),
  matching: find.text(sv.recipeAllergenRowNote, skipOffstage: false),
  skipOffstage: false,
);

/// The disclaimer in the "Om receptet" sheet.
Finder get disclaimerInAbout => find.descendant(
  of: find.byType(RecipeAboutSheet, skipOffstage: false),
  matching: find.byType(AllergenDisclaimer, skipOffstage: false),
  skipOffstage: false,
);

/// Every text the row at the head of the page draws; none when it draws
/// nothing.
Finder get rowTexts => find.descendant(
  of: find.byType(RecipeAllergenRow),
  matching: find.byType(Text),
);

/// [finder] inside the "Om receptet" sheet.
Finder inAbout(Finder finder) =>
    find.descendant(of: find.byType(RecipeAboutSheet), matching: finder);

final themes = [('light', AppTheme.lightTheme), ('dark', AppTheme.darkTheme)];

Finder iconIn(Key row, IconData icon) => find.descendant(
  of: find.byKey(row),
  matching: find.byWidgetPredicate((w) => w is ButleryIcon && w.icon == icon),
);

/// The action and the row's text are read as ONE button node, and the row is
/// at least 48 dp tall.
void expectOneButton(WidgetTester tester, String text, Key row) {
  final finder = find.bySemanticsLabel(RegExp(RegExp.escape(text)));
  expect(finder, findsOne);
  final node = tester.getSemantics(finder);
  expect(node.label, contains(sv.a11yRecipeAllergenRowOpen));
  expect(node, isSemantics(isButton: true, hasTapAction: true));
  expect(
    tester
        .getSize(
          find.descendant(
            of: find.byKey(row),
            matching: find.byType(ButleryTapTarget),
          ),
        )
        .height,
    greaterThanOrEqualTo(48),
  );
}

/// The row is drawn in [fill] with its text in [ink], readable at 4.5:1.
void expectPair(
  WidgetTester tester,
  Key row,
  String text, {
  required Color fill,
  required Color ink,
}) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(of: find.byKey(row), matching: find.byType(DecoratedBox))
        .first,
  );
  expect((box.decoration as BoxDecoration).color, fill);
  final label = tester.widget<Text>(
    find.descendant(of: find.byKey(row), matching: find.text(text)),
  );
  expect(label.style?.color, ink);
  expect(contrast(ink, fill), greaterThanOrEqualTo(4.5));
}

double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
