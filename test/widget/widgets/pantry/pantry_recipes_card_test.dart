// "Visa recept" in the pantry: recipes that use something at home are listed,
// the ones missing the fewest ingredients first (V-165).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/pantry/pantry_recipes_card.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';

PantryItem _soon(String name, {int days = 2}) => PantryItem(
  id: name,
  ingredientName: name,
  quantity: 5,
  unit: 'st',
  location: PantryLocation.fridge,
  addedAt: DateTime.now(),
  expiryDate: DateTime.now().add(Duration(days: days)),
);

Widget _card(List<PantryRecipeMatch> matches, {int expiring = 0}) =>
    createLocalizedTestApp(
      child: SingleChildScrollView(
        child: PantryRecipesCard(matches: matches, expiringCount: expiring),
      ),
    );

PantryItem _item(String name, double qty, String unit) => PantryItem(
  id: name,
  ingredientName: name,
  quantity: qty,
  unit: unit,
  location: PantryLocation.pantry,
  addedAt: DateTime.now(),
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

  testWidgets('a row says what is missing', (tester) async {
    final matches = matchRecipesToPantry([some, all], [beans, onion]);
    await tester.pumpWidget(_card(matches));

    expect(find.text('Allt finns hemma'), findsOneWidget);
    expect(find.text('1 vara saknas'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Örtchili')).dy,
      lessThan(tester.getTopLeft(find.text('Bönsoppa')).dy),
    );
  });

  testWidgets('an empty list says so', (tester) async {
    await tester.pumpWidget(_card(const []));

    expect(find.byType(ButleryItemRow), findsNothing);
    expect(
      find.text('Inga av dina recept använder något du har hemma ännu.'),
      findsOneWidget,
    );
  });

  test('with something expiring the recipes that use it come first, the most '
      'used first, then the others with something at home', () {
    final milk = _soon('mjölk');
    final lentils = _soon('linser', days: 1);
    final both = RecipeFactory.build(
      id: 'both',
      title: 'Ö-gryta',
      ingredients: ['1 st mjölk', '1 st linser'],
    );
    final one = RecipeFactory.build(
      id: 'one',
      title: 'Gröt',
      ingredients: ['1 st mjölk'],
    );

    final matches = matchRecipesToPantry(
      [all, none, some, one, both],
      [milk, lentils, beans, onion],
      expiring: [lentils, milk],
    );

    // 'none' uses nothing at home and stays out.
    expect(matches.map((m) => m.recipe.id), ['both', 'one', 'all', 'some']);
    expect(matches.skip(2).expand((m) => m.uses), isEmpty);
    expect(matches.first.uses.map((i) => i.id), ['linser', 'mjölk']);
  });

  test('a recipe using what expires comes before one that misses less', () {
    final milk = _soon('mjölk');
    final porridge = RecipeFactory.build(
      id: 'porridge',
      title: 'Gröt',
      ingredients: ['1 st mjölk', '2 dl grädde'],
    );

    final matches = matchRecipesToPantry(
      [all, porridge],
      [milk, beans, onion],
      expiring: [milk],
    );

    expect(matches.map((m) => m.recipe.id), ['porridge', 'all']);
    expect(matches.map((m) => m.missing), [1, 0]);
  });

  test('food past its date is never a reason to cook', () {
    final old = _soon('mjölk', days: -2);
    final one = RecipeFactory.build(
      id: 'one',
      title: 'Gröt',
      ingredients: ['1 st mjölk'],
    );

    final soon = _soon('linser');
    expect(
      matchRecipesToPantry([one], [old, soon], expiring: [old, soon]),
      isEmpty,
    );
  });

  test('with only expired food the recipes with something at home are still '
      'listed', () {
    final old = _soon('mjölk', days: -2);

    final matches = matchRecipesToPantry(
      [some],
      [old, beans],
      expiring: [old],
    );

    expect(matches.map((m) => m.recipe.id), ['some']);
    expect(matches.single.uses, isEmpty);
  });

  test('two rows of one food count once, among what expires and in what a '
      'recipe uses', () {
    final first = _soon('mjölk', days: 1);
    final second = _soon('Mjölk ', days: 2);
    final lentils = _soon('linser');
    final expiring = [first, second, lentils, _soon('lök', days: -2)];
    final porridge = RecipeFactory.build(
      id: 'porridge',
      title: 'Gröt',
      ingredients: ['1 st mjölk'],
    );

    final matches = matchRecipesToPantry(
      [porridge],
      expiring,
      expiring: expiring,
    );

    expect(matches.single.uses, hasLength(1));
    // Mjölk once and linser; the lök is past its date.
    expect(cookableCount(expiring), 2);
  });

  testWidgets('a row names what it uses: one item by name, both, or some of '
      'several', (tester) async {
    final a = _soon('Mjölk');
    final b = _soon('Linser');
    final c = _soon('Lök');
    Future<void> show(List<PantryItem> uses, int expiring) => tester.pumpWidget(
      _card([PantryRecipeMatch(some, 0, uses)], expiring: expiring),
    );

    await show([a], 2);
    expect(find.text('Använder mjölk'), findsOneWidget);
    await show([a, b], 2);
    expect(find.text('Använder båda varorna'), findsOneWidget);
    await show([a, b, c], 3);
    expect(find.text('Använder alla 3 varorna'), findsOneWidget);
    await show([a, b], 3);
    expect(find.text('Använder mjölk och linser'), findsOneWidget);
  });

  testWidgets('a long list stops at ten until Visa alla', (tester) async {
    await tester.pumpWidget(
      _card([
        for (var i = 0; i < 12; i++)
          PantryRecipeMatch(
            RecipeFactory.build(id: 'r$i', title: 'Rätt $i'),
            0,
          ),
      ]),
    );
    expect(find.byType(ButleryItemRow), findsNWidgets(10));

    final showAll = find.byKey(const ValueKey('pantry-recipes-show-all'));
    await tester.ensureVisible(showAll);
    await tester.tap(showAll);
    await tester.pump();

    expect(find.byType(ButleryItemRow), findsNWidgets(12));
    expect(showAll, findsNothing);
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
    await tester.pumpWidget(_card(matchRecipesToPantry([two], [beans])));

    expect(find.text('2 varor saknas'), findsOneWidget);
  });

  testWidgets('tapping a row opens that recipe', (tester) async {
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
                : Scaffold(body: PantryRecipesCard(matches: matches)),
          );
        },
      ),
    );

    await tester.tap(find.byKey(const ValueKey('pantry-recipe-some')));
    await tester.pumpAndSettle();

    expect(pushed?.arguments, some);
    expect(find.text('detail'), findsOneWidget);
  });
}
