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
  var copied = 0;

  const startKey = ValueKey('test-recipe-detail-start-cooking');
  const writeKey = ValueKey('test-recipe-detail-write-steps');
  const listKey = ValueKey('test-recipe-detail-add-to-list');

  Future<void> pump(
    WidgetTester tester, {
    required bool isOthersRecipe,
    bool allAtHome = false,
    bool hasSteps = true,
    bool canWriteSteps = true,
    bool canSaveCopy = true,
    double width = 400,
    double textScale = 1.0,
  }) async {
    started = listed = written = copied = 0;
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Builder(
          builder: (context) {
            l10n = AppLocalizations.of(context);
            return MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: Align(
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
                    onSaveCopy: canSaveCopy ? () => copied++ : null,
                  ),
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

  testWidgets('LA-10: others recipe without steps offers Spara min kopia', (
    tester,
  ) async {
    await pump(tester, isOthersRecipe: true, hasSteps: false);

    expect(find.byKey(writeKey), findsNothing);
    expect(find.byKey(startKey), findsNothing);
    expect(find.text(l10n.cookingNoStepsSaveCopy), findsOneWidget);
    await tester.tap(find.byKey(RecipeActionBar.saveCopyKey));
    expect([started, written, copied], [0, 0, 1]);
  });

  testWidgets('others recipe with steps, or own without, has no copy button', (
    tester,
  ) async {
    await pump(tester, isOthersRecipe: true);
    expect(find.byKey(RecipeActionBar.saveCopyKey), findsNothing);
    expect(find.byKey(startKey), findsOneWidget);

    await pump(tester, isOthersRecipe: false, hasSteps: false);
    expect(find.byKey(RecipeActionBar.saveCopyKey), findsNothing);
  });

  testWidgets('others recipe without steps and no copy path keeps Börja laga', (
    tester,
  ) async {
    await pump(
      tester,
      isOthersRecipe: true,
      hasSteps: false,
      canSaveCopy: false,
    );

    expect(find.byKey(RecipeActionBar.saveCopyKey), findsNothing);
    expect(find.byKey(startKey), findsOneWidget);
  });

  testWidgets('both buttons are 46 high, the cart a 48 dp target', (
    tester,
  ) async {
    await pump(tester, isOthersRecipe: false, width: 320);

    final size = tester.getSize(find.byKey(listKey));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, 48);
    // R-56: the drawn box is as tall as Börja laga beside it.
    final box = find.descendant(
      of: find.byKey(listKey),
      matching: find.byType(Material),
    );
    expect(tester.getSize(box), const Size(56, 46));
    expect(
      tester
          .getSize(
            find.descendant(
              of: find.byKey(startKey),
              matching: find.byType(Material),
            ),
          )
          .height,
      46,
    );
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

  testWidgets(
    'Allt finns hemma is visible text beside Börja laga, not otherwise',
    (
      tester,
    ) async {
      await pump(tester, isOthersRecipe: false, allAtHome: true);
      final text = find.byKey(RecipeActionBar.allAtHomeTextKey);
      expect(find.text('Allt finns hemma'), findsOneWidget);
      final start = tester.getRect(find.byKey(startKey));
      final note = tester.getRect(text);
      final cart = tester.getRect(find.byKey(RecipeActionBar.allAtHomeKey));
      expect(start.right, lessThanOrEqualTo(note.left));
      expect(note.right, lessThanOrEqualTo(cart.left));

      await pump(tester, isOthersRecipe: false);
      expect(text, findsNothing);
      expect(find.text('Allt finns hemma'), findsNothing);
    },
  );

  for (final scale in [1.15, 2.0]) {
    testWidgets(
      'Allt finns hemma wraps and never overflows at 360 dp, x$scale',
      (
        tester,
      ) async {
        await pump(
          tester,
          isOthersRecipe: false,
          allAtHome: true,
          width: 360,
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        final note = tester.getRect(
          find.byKey(RecipeActionBar.allAtHomeTextKey),
        );
        final bar = tester.getRect(find.byType(RecipeActionBar));
        expect(note.left, greaterThanOrEqualTo(bar.left));
        expect(note.right, lessThanOrEqualTo(bar.right));
        final label = tester.getSize(find.text('Börja laga'));
        final button = tester.getSize(find.byKey(startKey));
        expect(label.width, lessThanOrEqualTo(button.width));
      },
    );
  }

  testWidgets('a remembered step offers to continue; without one nothing', (
    tester,
  ) async {
    var resumed = 0;
    Future<void> bar({int? step}) => tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Builder(
          builder: (context) {
            l10n = AppLocalizations.of(context);
            return RecipeActionBar(
              isOthersRecipe: false,
              onStartCooking: () {},
              onAddToShoppingList: () {},
              addToShoppingListLabel: 'Lägg i inköpslistan',
              resumeStep: step,
              resumeTotal: step == null ? null : 7,
              onResume: step == null ? null : () => resumed++,
            );
          },
        ),
      ),
    );

    await bar();
    expect(
      find.byKey(const ValueKey('test-recipe-detail-resume')),
      findsNothing,
    );

    await bar(step: 3);
    expect(find.text(l10n.recipeResumeStep(3, 7)), findsOneWidget);
    expect(find.text('Du var på steg 3 av 7'), findsOneWidget);
    await tester.tap(find.text(l10n.recipeResumeAction));
    expect(resumed, 1);
  });
}
