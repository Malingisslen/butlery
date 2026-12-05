/// BUT-2518/2519 del 4: the menu on a baked-in part's heading in the editor,
/// driven against a real [RecipeFormViewModel] holding a real baked-in part.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/recipe/recipe_form/embedded_part_heading_menu.dart';

import '../../infrastructure/builders/recipe_builder.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';

void main() {
  late MockUnifiedRecipeService recipes;
  late RecipeFormViewModel vm;
  late String partId;

  Recipe pot({List<String>? ingredients}) => RecipeBuilder()
      .withId('pot')
      .withTitle('Pot au feu')
      .withIngredients(ingredients ?? ['800 g högrev', '2 morötter'])
      .withInstructions(['Koka köttet'])
      .build();

  /// A dish with one own row, with [original] baked in above it. [loaded] is
  /// what the app has in memory when the menu looks the original up.
  Future<void> buildDish(
    Recipe original, {
    required List<Recipe> loaded,
  }) async {
    recipes.setRecipeState(
      recipes: loaded,
      currentUserId: 'test-user-123',
      isInitialized: true,
    );
    final dish = RecipeBuilder()
        .withId('recipe-test-user-123-001')
        .withCreatedBy('test-user-123')
        .withTitle('Dillkött')
        .withIngredients(['1 dl mjölk'])
        .withInstructions(['Rör ihop'])
        .build();
    vm = RecipeFormViewModel(recipeService: recipes, initialRecipe: dish);
    vm.editParts(
      (p) => p.bakeIn(original, scale: 1, dishHeading: 'Dillkött'),
    );
    partId = vm.state.ingredientSectionState.headingIds.firstWhere(
      (id) => vm.parts.partAt(id) != null,
    );
  }

  List<String> rows() => [
    for (final v in vm.ingredientsManager.values)
      if (v.trim().isNotEmpty) v,
  ];

  Future<void> pumpMenu(WidgetTester tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: EmbeddedPartHeadingMenu(headingId: partId, viewModel: vm),
      ),
    );
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Val för delen'));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await openMenu(tester);
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  /// The editor's draft autosave arms timers on every edit, and the test
  /// binding refuses a test that ends with one pending: dispose the form
  /// inside the test body.
  void menuTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      vm.dispose();
    });
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestServiceLocator.reset();
    await TestServiceLocator.initialize();
    prod_locator.ServiceLocator.initialize(DIContainer());
    recipes = MockUnifiedRecipeService();
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  group('Ta bort delen', () {
    menuTest('cancelling the confirmation keeps the part and its rows', (
      tester,
    ) async {
      await buildDish(pot(), loaded: [pot()]);
      final headingsBefore = vm.state.ingredientSectionState.headingIds.length;
      await pumpMenu(tester);

      await choose(tester, 'Ta bort delen');
      expect(find.text('Ta bort Pot au feu?'), findsOneWidget);
      await tester.tap(find.text('Avbryt'));
      await tester.pumpAndSettle();

      expect(vm.parts.partAt(partId), isNotNull);
      expect(rows(), containsAll(['800 g högrev', '2 morötter', '1 dl mjölk']));
      expect(
        vm.state.ingredientSectionState.headingIds,
        hasLength(headingsBefore),
      );
    });

    menuTest('confirming removes the heading, its rows and the part, '
        'and leaves the dish own rows', (tester) async {
      await buildDish(pot(), loaded: [pot()]);
      final headingsBefore = vm.state.ingredientSectionState.headingIds.length;
      await pumpMenu(tester);

      await choose(tester, 'Ta bort delen');
      await tester.tap(find.text('Ta bort delen'));
      await tester.pumpAndSettle();

      expect(vm.parts.partAt(partId), isNull);
      expect(
        vm.state.ingredientSectionState.headingIds,
        hasLength(headingsBefore - 1),
      );
      expect(
        vm.state.ingredientSectionState.headingIds,
        isNot(contains(partId)),
      );
      expect(rows(), ['1 dl mjölk']);
      expect(vm.hasUnsavedChanges, isTrue);
    });
  });

  menuTest('Gör till vanlig rubrik forgets the part but keeps heading and '
      'rows', (tester) async {
    await buildDish(pot(), loaded: [pot()]);
    final headingsBefore = vm.state.ingredientSectionState.headingIds.length;
    await pumpMenu(tester);

    await choose(tester, 'Gör till vanlig rubrik');

    expect(vm.parts.partAt(partId), isNull);
    expect(vm.state.ingredientSectionState.headingIds, contains(partId));
    expect(
      vm.state.ingredientSectionState.headingIds,
      hasLength(headingsBefore),
    );
    expect(
      vm.state.ingredientSectionState.headingController(partId).text,
      'Pot au feu',
    );
    expect(rows(), containsAll(['800 g högrev', '2 morötter', '1 dl mjölk']));
  });

  group('Ändra mängd', () {
    menuTest('picking 2 satser rescales the part rows and its scale, '
        'not the dish rows', (tester) async {
      await buildDish(pot(), loaded: [pot()]);
      final before = rows();
      await pumpMenu(tester);

      await choose(tester, 'Ändra mängd');
      await tester.tap(find.text('2 satser'));
      await tester.pumpAndSettle();

      expect(vm.parts.partAt(partId)!.scale, 2);
      final after = rows();
      expect(after, hasLength(before.length));
      expect(after, isNot(before));
      expect(after, contains('4 morötter'));
      expect(after, contains('1 dl mjölk'));
    });

    menuTest('picking the amount already set changes nothing', (tester) async {
      await buildDish(pot(), loaded: [pot()]);
      final before = rows();
      await pumpMenu(tester);

      await choose(tester, 'Ändra mängd');
      await tester.tap(find.text('1 sats'));
      await tester.pumpAndSettle();

      expect(vm.parts.partAt(partId)!.scale, 1);
      expect(rows(), before);
    });
  });

  group('Uppdatera från originalet', () {
    menuTest('is disabled when the original is not loaded', (tester) async {
      await buildDish(pot(), loaded: const []);
      await pumpMenu(tester);

      await openMenu(tester);

      final item = tester.widget<PopupMenuItem<Object?>>(
        find.ancestor(
          of: find.text('Uppdatera från originalet'),
          matching: find.byWidgetPredicate((w) => w is PopupMenuItem),
        ),
      );
      expect(item.enabled, isFalse);
    });

    menuTest('is enabled when the original is loaded', (tester) async {
      await buildDish(pot(), loaded: [pot()]);
      await pumpMenu(tester);

      await openMenu(tester);

      final item = tester.widget<PopupMenuItem<Object?>>(
        find.ancestor(
          of: find.text('Uppdatera från originalet'),
          matching: find.byWidgetPredicate((w) => w is PopupMenuItem),
        ),
      );
      expect(item.enabled, isTrue);
    });

    menuTest('an unchanged original says it is up to date and changes '
        'nothing', (tester) async {
      await buildDish(pot(), loaded: [pot()]);
      final before = rows();
      final partBefore = vm.parts.partAt(partId);
      await pumpMenu(tester);

      await choose(tester, 'Uppdatera från originalet');

      expect(find.text('Delen är redan som originalet.'), findsOneWidget);
      expect(rows(), before);
      expect(vm.parts.partAt(partId), partBefore);
    });

    menuTest('a changed original brings its new row in and says so', (
      tester,
    ) async {
      final changed = pot(
        ingredients: ['800 g högrev', '2 morötter', '1 lagerblad'],
      );
      await buildDish(pot(), loaded: [changed]);
      await pumpMenu(tester);

      await choose(tester, 'Uppdatera från originalet');

      expect(find.text('Delen är redan som originalet.'), findsNothing);
      expect(
        find.text('Pot au feu har uppdaterats från originalet.'),
        findsOneWidget,
      );
      expect(rows(), contains('1 lagerblad'));
      expect(rows(), contains('1 dl mjölk'));
    });
  });
}
