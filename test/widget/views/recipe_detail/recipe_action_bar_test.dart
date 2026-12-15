import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/views/recipe_detail/recipe_action_bar.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

void main() {
  late AppLocalizations l10n;
  var started = 0;
  var listed = 0;
  var written = 0;

  const startKey = ValueKey('test-recipe-detail-start-cooking');
  const writeKey = ValueKey('test-recipe-detail-write-steps');
  const listKey = ValueKey('test-recipe-detail-add-to-list');

  Future<void> pump(
    WidgetTester tester, {
    required bool isOthersRecipe,
    bool allAtHome = false,
    bool hasSteps = true,
    bool canWriteSteps = true,
    double width = 400,
  }) async {
    started = listed = written = 0;
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Builder(
          builder: (context) {
            l10n = AppLocalizations.of(context);
            return Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                width: width,
                child: RecipeActionBar(
                  isOthersRecipe: isOthersRecipe,
                  onStartCooking: () => started++,
                  onAddToShoppingList: () => listed++,
                  addToShoppingListLabel: 'Lägg 2 varor i inköpslistan',
                  allAtHome: allAtHome,
                  hasSteps: hasSteps,
                  onWriteSteps: canWriteSteps ? () => written++ : null,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  for (final others in [false, true]) {
    final who = others ? "someone else's recipe" : 'own recipe';

    testWidgets('$who: start cooking and add to the list', (tester) async {
      await pump(tester, isOthersRecipe: others);

      await tester.tap(find.byKey(startKey));
      await tester.tap(find.byKey(listKey));
      expect([started, listed], [1, 1]);
      expect(
        find.byKey(const ValueKey('test-recipe-detail-save-copy')),
        findsNothing,
      );
    });

    testWidgets('$who: Börja laga leads, the cart button follows', (
      tester,
    ) async {
      await pump(tester, isOthersRecipe: others);

      final start = tester.getTopLeft(find.byKey(startKey));
      final cart = tester.getTopLeft(find.byKey(listKey));
      expect(start.dx, lessThan(cart.dx));
      expect(cart.dy, closeTo(start.dy, 8));
    });

    testWidgets('$who: the cart button is named by the list label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, isOthersRecipe: others);

      expect(find.bySemanticsLabel('Lägg 2 varor i inköpslistan'), findsOne);
      handle.dispose();
    });
  }

  testWidgets('own recipe without steps: Skriv stegen replaces Börja laga', (
    tester,
  ) async {
    await pump(tester, isOthersRecipe: false, hasSteps: false);

    expect(find.byKey(startKey), findsNothing);
    await tester.tap(find.byKey(writeKey));
    expect([started, written], [0, 1]);
    expect(find.text(l10n.cookingNoStepsWrite), findsOneWidget);
  });

  testWidgets('no editor to open: Börja laga stays without steps', (
    tester,
  ) async {
    await pump(
      tester,
      isOthersRecipe: false,
      hasSteps: false,
      canWriteSteps: false,
    );

    expect(find.byKey(writeKey), findsNothing);
    expect(find.byKey(startKey), findsOneWidget);
  });

  testWidgets('others recipe without steps keeps Börja laga', (tester) async {
    await pump(tester, isOthersRecipe: true, hasSteps: false);

    expect(find.byKey(writeKey), findsNothing);
    expect(find.byKey(startKey), findsOneWidget);
  });

  testWidgets('the cart button is a 48 dp square-sized target', (
    tester,
  ) async {
    await pump(tester, isOthersRecipe: false, width: 320);

    final size = tester.getSize(find.byKey(listKey));
    expect(size.width, 48);
    expect(size.height, 48);
    expect(
      tester.getTopLeft(find.byKey(startKey)).dx,
      lessThan(tester.getTopLeft(find.byKey(listKey)).dx),
    );
  });

  testWidgets(
    'pantry covers everything: an inert cart named Allt finns hemma',
    (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, isOthersRecipe: false, allAtHome: true);

      expect(find.byKey(RecipeActionBar.allAtHomeKey), findsOneWidget);
      expect(find.bySemanticsLabel(l10n.recipeAllAtHome), findsOne);
      expect(find.byKey(listKey), findsNothing);

      await tester.tap(find.byKey(RecipeActionBar.allAtHomeKey));
      expect(listed, 0);
      handle.dispose();
    },
  );
}
