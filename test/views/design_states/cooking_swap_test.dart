/// BUT-2557: swapping from cooking mode shows the new line with its amount,
/// Ångra brings the old one back, and another account's recipe gets no replace
/// button.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/views/cooking_mode_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/ingredient_swap_service.dart';
import '../../unit/services/menu/entry_choice_fixtures.dart';
import 'state_harness.dart';
import 'state_runner.dart';

class _OneSwap extends Fake implements SubstitutionSuggestionService {
  @override
  Future<List<IngredientSubstitution>> suggestFor(
    String ingredientName,
  ) async => const [IngredientSubstitution(name: 'havregrädde', ratio: 0.75)];
}

void main() {
  final row = StateFixture.load().rows.firstWhere(
    (r) => r.view == 'matlagningsläge' && r.state == 'DEFAULT',
  );

  Future<(StateRun, InMemorySwapRecipeService)> openSheet(
    WidgetTester tester, {
    required String userId,
    String? line,
  }) async {
    final run = await pumpState(tester, row, Brightness.light);
    final recipe = tester
        .widget<CookingModeView>(find.byType(CookingModeView))
        .recipe;
    // A line a swap would garble, in the place of the one long-pressed.
    if (line != null) recipe.core.ingredients[1] = line;
    final service = InMemorySwapRecipeService(recipe);
    TestServiceLocator.registerMock<UnifiedRecipeService>(service);
    TestServiceLocator.registerMock<SubstitutionSuggestionService>(_OneSwap());
    TestServiceLocator.registerMock<PermissionService>(
      MockFactory.createPermissionService(currentUserId: userId),
    );

    await tester.longPress(find.text('grädde').first);
    await tester.pumpAndSettle();
    expect(find.text('havregrädde'), findsOneWidget);
    return (run, service);
  }

  testWidgets('the swapped line is shown and Ångra brings the old one back', (
    tester,
  ) async {
    final (run, service) = await openSheet(tester, userId: 'test_user');

    await tester.tap(find.text('Byt i receptet'));
    await tester.pumpAndSettle();

    expect(service.stored.ingredients[1], '2 ¼ dl havregrädde');
    expect(find.text('havregrädde'), findsOneWidget);
    expect(find.text('2 ¼ dl'), findsOneWidget);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    expect(service.stored.ingredients[1], '3 dl grädde');
    expect(find.text('havregrädde'), findsNothing);
    expect(find.text('3 dl'), findsOneWidget);
    await finishState(tester, run);
  });

  testWidgets('another account\'s recipe has no replace button', (
    tester,
  ) async {
    final (run, _) = await openSheet(tester, userId: 'someone-else');

    expect(find.text('Byt i receptet'), findsNothing);
    expect(
      find.text(
        'Du kan inte ändra det här receptet, så bytet kan inte sparas.',
      ),
      findsOneWidget,
    );
    await finishState(tester, run);
  });

  testWidgets('a line a swap would garble has no replace button', (
    tester,
  ) async {
    final (run, _) = await openSheet(
      tester,
      userId: 'test_user',
      line: 'grädde av 1 paket',
    );

    expect(find.text('Byt i receptet'), findsNothing);
    expect(
      find.text(
        'Den här raden kan inte bytas automatiskt. Ändra den i receptet.',
      ),
      findsOneWidget,
    );
    await finishState(tester, run);
  });
  // BUT-2488: changing the recipe would not change what this week cooks.
  testWidgets('a line swapped for the week has no replace button', (
    tester,
  ) async {
    final run = await pumpState(tester, row, Brightness.light);
    final recipe = tester
        .widget<CookingModeView>(find.byType(CookingModeView))
        .recipe;
    TestServiceLocator.registerMock<UnifiedRecipeService>(
      InMemorySwapRecipeService(recipe),
    );
    TestServiceLocator.registerMock<SubstitutionSuggestionService>(_OneSwap());
    TestServiceLocator.registerMock<PermissionService>(
      MockFactory.createPermissionService(currentUserId: 'test_user'),
    );
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: CookingModeView(
          key: const ValueKey('from-the-week'),
          recipe: recipe,
          weekVariants: [
            EntryVariant(
              kind: EntryVariantKind.swap,
              ingredientIndex: 1,
              lineHash: LineChoices.hashOf(recipe.ingredients[1]),
              chosen: '3 dl havregrädde',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The row and the step naming the food say what was swapped.
    expect(find.text('i stället för grädde'), findsOneWidget);
    expect(find.text('Havregrädde i stället för grädde'), findsNothing);
    await tester.tap(find.text('Nästa steg'));
    await tester.pumpAndSettle();
    expect(find.text('Havregrädde i stället för grädde'), findsOneWidget);

    await tester.longPress(find.text('havregrädde').first);
    await tester.pumpAndSettle();

    expect(find.text('Byt i receptet'), findsNothing);
    expect(
      find.text('Raden är utbytt i veckans rätt. Ändra bytet där.'),
      findsOneWidget,
    );
    await finishState(tester, run);
  });

  // BUT-2712: the cook may avoid nothing; the choice was made for a guest.
  testWidgets('a line offering a choice says what the week chose, on screen '
      'and to a screen reader', (tester) async {
    final run = await pumpState(tester, row, Brightness.light);
    final recipe = butterOrMargarine();
    Future<void> cook(List<EntryVariant> variants) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: CookingModeView(
            key: ValueKey('choices-${variants.length}'),
            recipe: recipe,
            weekVariants: variants,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await cook(const []);
    expect(find.textContaining('Valt för veckan'), findsNothing);

    await cook([
      EntryVariant(
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf(smorEllerMargarin),
        chosen: 'margarin',
        reasonKey: 'mjölk',
        auto: true,
      ),
    ]);
    expect(find.text('Valt för veckan: margarin'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp('smör eller margarin, Valt för veckan: margarin'),
      ),
      findsOneWidget,
    );
    await finishState(tester, run);
  });
}
