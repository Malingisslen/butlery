/// Shared harness for the recipe page's allergen row and "Om receptet"
/// tests (spår B 3c): the row, a stand-in for the lists and the section,
/// inside one scope as the recipe page has them. The head tags and the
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
import 'package:butlery/widgets/recipe/recipe_about_section.dart';
import 'package:butlery/widgets/recipe/recipe_about_sheet.dart';
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart';
import 'package:butlery/widgets/tagging/allergen_correction_line.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';
import 'package:butlery/widgets/tagging/tag_result_display/status_rows.dart';
import 'package:butlery/widgets/tagging/tag_status_badge.dart';

import '../../infrastructure/factories/recipe_factory.dart';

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
  void Function(BuildContext context)? onManageTags,
  bool canAnswerFoods = false,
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
        onManageTags: onManageTags,
        canAnswerFoods: canAnswerFoods,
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
  void Function(BuildContext context)? onManageTags,
  bool canAnswerFoods = false,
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
                  onManageTags: onManageTags,
                  canAnswerFoods: canAnswerFoods,
                )
              : ValueListenableBuilder<Recipe>(
                  valueListenable: recipeListenable,
                  builder: (_, shown, _) => aboutPage(
                    shown,
                    prefs,
                    degraded: degraded,
                    wide: wide,
                    onConfirmAllergen: onConfirmAllergen,
                    onManageTags: onManageTags,
                    canAnswerFoods: canAnswerFoods,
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

/// Taps the allergen tags at the head, which opens the sheet.
Future<void> openFromHead(WidgetTester tester) async {
  await tester.tap(find.byType(RecipeAllergenRow));
  await tester.pumpAndSettle();
}

/// The tag for one allergen at the head, also behind a sheet.
Finder headTag(String allergen) =>
    find.byKey(RecipeAllergenRow.tagKey(allergen), skipOffstage: false);

/// The words on the tags at the head, in order: "Gluten" for a contained
/// allergen, "Mjölk ej kontrollerat" for one that is not checked.
List<String> headTags(WidgetTester tester) => [
  for (final tag in tester.widgetList<TagStatusBadge>(
    find.descendant(
      of: find.byType(RecipeAllergenRow, skipOffstage: false),
      matching: find.byType(TagStatusBadge, skipOffstage: false),
      skipOffstage: false,
    ),
  ))
    tag.label,
];

/// The sheet's "Ej kontrollerat" row.
Finder get uncheckedInAbout => inAbout(find.byKey(StatusRows.uncheckedKey));

/// The sheet has no × (U-13): a tap on the dimmed page closes it.
Future<void> closeSheet(WidgetTester tester) async {
  await tester.tapAt(const Offset(10, 10));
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

/// The short note under the allergen tags at the head of the page, also behind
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

/// Every text the allergen tags at the head of the page draws; none when it draws
/// nothing.
Finder get rowTexts => find.descendant(
  of: find.byType(RecipeAllergenRow),
  matching: find.byType(Text),
);

/// [finder] inside the "Om receptet" sheet.
Finder inAbout(Finder finder) =>
    find.descendant(of: find.byType(RecipeAboutSheet), matching: finder);

final themes = [('light', AppTheme.lightTheme), ('dark', AppTheme.darkTheme)];

/// The tags, their note and the action are read as ONE button node, at least
/// 48 dp tall, that says each of [texts].
void expectOneButton(WidgetTester tester, List<String> texts) {
  final finder = find.bySemanticsLabel(
    RegExp(RegExp.escape(sv.a11yRecipeAllergenRowOpen)),
  );
  expect(finder, findsOne);
  final node = tester.getSemantics(finder);
  for (final text in texts) {
    expect(node.label, contains(text));
  }
  expect(node, isSemantics(isButton: true, hasTapAction: true));
  expect(
    tester
        .getSize(
          find.descendant(
            of: find.byType(RecipeAllergenRow),
            matching: find.byType(ButleryTapTarget),
          ),
        )
        .height,
    greaterThanOrEqualTo(48),
  );
}

/// The tag for [allergen] is drawn in [fill] with its words in [ink],
/// readable at 4.5:1.
void expectPair(
  WidgetTester tester,
  String allergen, {
  required Color fill,
  required Color ink,
}) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(of: headTag(allergen), matching: find.byType(DecoratedBox))
        .first,
  );
  expect((box.decoration as BoxDecoration).color, fill);
  final label = tester.widget<Text>(
    find.descendant(of: headTag(allergen), matching: find.byType(Text)),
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
