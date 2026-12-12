// "Visa recept" in the pantry: recipes that use something at home are listed,
// the ones missing the fewest ingredients first; recipes with nothing at home
// are left out.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/pantry/pantry_recipes_sheet.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';

PantryItem _item(String name, double qty, String unit) => PantryItem(
  id: name,
  ingredientName: name,
  quantity: qty,
  unit: unit,
  location: PantryLocation.pantry,
  addedAt: DateTime(2026, 1, 1),
);

void main() {
  final beans = _item('bönor', 5, 'burk');
  final onion = _item('lök', 5, 'st');

  final all = RecipeFactory.build(
    id: 'all',
    title: 'Örtchili',
    ingredients: ['1 burk bönor', '1 st lök'],
  );
  final some = RecipeFactory.build(
    id: 'some',
    title: 'Bönsoppa',
    ingredients: ['1 burk bönor', '2 dl grädde'],
  );
  final tieB = RecipeFactory.build(
    id: 'tieB',
    title: 'Bönstuvning',
    ingredients: ['1 burk bönor', '2 dl grädde'],
  );
  final tieA = RecipeFactory.build(
    id: 'tieA',
    title: 'Aubergineröra',
    ingredients: ['1 st lök', '2 dl grädde'],
  );
  final none = RecipeFactory.build(
    id: 'none',
    title: 'Pannkakor',
    ingredients: ['3 dl mjöl'],
  );

  test('fewest missing first, recipes with nothing at home left out', () {
    final matches = matchRecipesToPantry(
      [none, some, all],
      [beans, onion],
    );

    // 'Örtchili' sorts last by title, so only the missing count puts it first.
    expect(matches.map((m) => m.recipe.id), ['all', 'some']);
    expect(matches.map((m) => m.missing), [0, 1]);
  });

  test('recipes missing the same number keep the title order', () {
    final matches = matchRecipesToPantry(
      [some, tieB, tieA],
      [beans, onion],
    );

    expect(matches.map((m) => m.recipe.id), ['tieA', 'some', 'tieB']);
  });

  test('an empty pantry matches nothing', () {
    expect(matchRecipesToPantry([all, some], const []), isEmpty);
  });

  testWidgets('the sheet says what is missing', (tester) async {
    final matches = matchRecipesToPantry([some, all], [beans, onion]);
    await tester.pumpWidget(
      createLocalizedTestApp(child: PantryRecipesSheet(matches: matches)),
    );

    expect(find.text('Recept med det du har'), findsOneWidget);
    expect(find.text('Allt finns hemma'), findsOneWidget);
    expect(find.text('1 vara saknas'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Örtchili')).dy,
      lessThan(tester.getTopLeft(find.text('Bönsoppa')).dy),
    );
  });

  testWidgets('an empty list says so', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(child: const PantryRecipesSheet(matches: [])),
    );

    expect(find.byType(ButleryListRow), findsNothing);
    expect(
      find.text('Inga av dina recept använder något du har hemma ännu.'),
      findsOneWidget,
    );
  });

  test('a recipe the pantry covers only in part is still listed', () {
    final partial = RecipeFactory.build(
      id: 'partial',
      title: 'Bönstek',
      ingredients: ['3 burk bönor'],
    );

    final matches = matchRecipesToPantry(
      [partial],
      [_item('bönor', 1, 'burk')],
    );

    expect(matches.map((m) => m.recipe.id), ['partial']);
    expect(matches.single.missing, 1);
  });

  testWidgets('two or more missing is counted in the plural', (tester) async {
    final two = RecipeFactory.build(
      id: 'two',
      title: 'Bönpaj',
      ingredients: ['1 burk bönor', '2 dl grädde', '1 st ägg'],
    );
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: PantryRecipesSheet(
          matches: matchRecipesToPantry([two], [beans]),
        ),
      ),
    );

    expect(find.text('2 varor saknas'), findsOneWidget);
  });

  testWidgets('tapping a recipe closes the sheet and opens that recipe', (
    tester,
  ) async {
    RouteSettings? pushed;
    final matches = matchRecipesToPantry([some], [beans]);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        onGenerateRoute: (settings) {
          if (settings.name == Routes.recipeDetail) pushed = settings;
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => settings.name == Routes.recipeDetail
                ? const Text('detail')
                : Scaffold(
                    body: Builder(
                      builder: (context) => TextButton(
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          builder: (_) => PantryRecipesSheet(matches: matches),
                        ),
                        child: const Text('open'),
                      ),
                    ),
                  ),
          );
        },
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('pantry-recipe-some')));
    await tester.pumpAndSettle();

    expect(pushed?.arguments, some);
    expect(find.text('detail'), findsOneWidget);
    expect(
      find.byType(PantryRecipesSheet, skipOffstage: false),
      findsNothing,
    );
  });
}
