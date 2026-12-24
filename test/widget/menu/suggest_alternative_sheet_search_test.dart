import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/menu/suggest_alternative_sheet.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  testWidgets(
    'the shared search box narrows the dishes and its clear restores them',
    (
      tester,
    ) async {
      final recipes = [
        RecipeFactory.build(id: 'a', title: 'Ärtsoppa', imageUrls: const []),
        RecipeFactory.build(id: 'b', title: 'Lasagne', imageUrls: const []),
      ];
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => SuggestAlternativeSheet.show(
                context,
                availableRecipes: recipes,
              ),
              child: const Text('öppna'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('öppna'));
      await tester.pumpAndSettle();

      // The card hugs its two hits instead of filling the sheet.
      final card = tester.getSize(find.byType(ButlerySheetListCard));
      final row = tester.getSize(find.byType(ButleryItemRow).first).height;
      expect(card.height, lessThan(row * 3));
      expect(find.byType(ButlerySearchBox), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'lasa');
      await tester.pump();
      expect(find.text('Ärtsoppa'), findsNothing);
      expect(find.text('Lasagne'), findsOneWidget);

      await tester.tap(find.byIcon(ButleryIcons.x));
      await tester.pump();
      expect(find.text('Ärtsoppa'), findsOneWidget);
    },
  );

  testWidgets(
    'typing an auto-tag word finds a dish whose title does not contain it',
    (tester) async {
      final recipes = [
        RecipeFactory.build(
          id: 'a',
          title: 'Mammas special',
          imageUrls: const [],
          personalTagIds: const [],
        ).copyWith(
          tagResult: TagResult(
            tags: const {'noodle-dish'},
            allergenStatus: const {},
            dietaryStatus: const {},
            coverage: 1.0,
            generatedAt: DateTime(2026, 1, 1),
          ),
        ),
        RecipeFactory.build(
          id: 'b',
          title: 'Ärtsoppa',
          imageUrls: const [],
          personalTagIds: const [],
        ),
      ];
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => SuggestAlternativeSheet.show(
                context,
                availableRecipes: recipes,
              ),
              child: const Text('öppna'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('öppna'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'nudlar');
      await tester.pump();

      expect(find.text('Mammas special'), findsOneWidget);
      expect(find.text('Ärtsoppa'), findsNothing);
    },
  );

  testWidgets('a no the search cannot read is asked about', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => SuggestAlternativeSheet.show(
              context,
              availableRecipes: [
                RecipeFactory.build(id: 'a', title: 'Ärtsoppa'),
              ],
            ),
            child: const Text('öppna'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('öppna'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'räkor kliar');
    await tester.pumpAndSettle();

    expect(find.textContaining('Vi är osäkra på ”kliar”'), findsOneWidget);
  });

  group('with no dish to offer', () {
    Future<void> open(
      WidgetTester tester,
      List<Recipe> recipes, {
      List<String> exclude = const [],
    }) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => SuggestAlternativeSheet.show(
                context,
                availableRecipes: recipes,
                excludeRecipeIds: exclude,
              ),
              child: const Text('öppna'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('öppna'));
      await tester.pumpAndSettle();
    }

    bool fieldEnabled(WidgetTester tester) =>
        tester.widget<TextField>(find.byType(TextField)).enabled ?? true;

    testWidgets('an empty library turns the search off and says so', (
      tester,
    ) async {
      await open(tester, const []);
      expect(fieldEnabled(tester), isFalse);
      expect(find.text('Inget att söka i ännu'), findsOneWidget);
      expect(
        find.text(AppLocalizationsSv().menuVoteNoAlternatives),
        findsOneWidget,
      );
    });

    testWidgets('every dish already on the menu counts as none to offer', (
      tester,
    ) async {
      await open(
        tester,
        [
          RecipeFactory.build(id: 'a', title: 'Ärtsoppa', imageUrls: const []),
        ],
        exclude: const ['a'],
      );
      expect(fieldEnabled(tester), isFalse);
      expect(find.text('Inget att söka i ännu'), findsOneWidget);
    });

    testWidgets('a dish to offer keeps the search on', (tester) async {
      await open(tester, [
        RecipeFactory.build(id: 'a', title: 'Ärtsoppa', imageUrls: const []),
      ]);
      expect(fieldEnabled(tester), isTrue);
      expect(find.text('Inget att söka i ännu'), findsNothing);
    });
  });
}
