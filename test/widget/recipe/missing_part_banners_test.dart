/// BUT-2518/2519 del 5: the band for a part the dish misses, driven against a
/// real [RecipeFormViewModel] holding a real missing part.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/recipe/recipe_form/missing_part_banners.dart';

import '../../infrastructure/builders/recipe_builder.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';

class _Recipes extends MockUnifiedRecipeService {
  bool fromCache = false;

  @override
  bool get isFromCache => fromCache;
}

void main() {
  late _Recipes recipes;
  late RecipeFormViewModel vm;

  const missing = EmbeddedPart(
    heading: 'Vaniljkräm',
    sourceTitle: 'vaniljkräm',
    status: EmbeddedPartStatus.missing,
  );

  Recipe own(String id, String title) => RecipeBuilder()
      .withId(id)
      .withCreatedBy('test-user-123')
      .withTitle(title)
      .withIngredients(['5 dl mjölk', '4 äggulor'])
      .withInstructions(['Vispa'])
      .build();

  Future<void> pump(
    WidgetTester tester, {
    List<Recipe> loaded = const [],
    double textScale = 1,
    List<String> steps = const ['Rör ihop'],
  }) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    recipes.setRecipeState(
      recipes: loaded,
      currentUserId: 'test-user-123',
      isInitialized: true,
    );
    final dish = RecipeBuilder()
        .withId('recipe-test-user-123-001')
        .withCreatedBy('test-user-123')
        .withTitle('Prinsesstårta')
        .withIngredients(['1 sats vaniljkräm', '4 ägg'])
        .withInstructions(steps)
        .build()
        .copyWith(embeddedParts: const [missing]);
    vm = RecipeFormViewModel(recipeService: recipes, initialRecipe: dish);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: ListenableBuilder(
                listenable: vm,
                builder: (_, _) => SingleChildScrollView(
                  child: MissingPartBanners(viewModel: vm),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void bandTest(String name, Future<void> Function(WidgetTester) body) {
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
    recipes = _Recipes();
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  bandTest('one matching recipe offers to bake it in', (tester) async {
    await pump(tester, loaded: [own('k', 'Vaniljkräm')]);
    expect(
      find.text(
        'Receptet bygger på Vaniljkräm, som finns bland dina recept. '
        'Vill du baka in receptet?',
      ),
      findsOneWidget,
    );
    expect(find.text('Baka in'), findsOneWidget);
  });

  bandTest('a match that cannot be baked in never says it is not among them', (
    tester,
  ) async {
    final selfMissing = own('k', 'Vaniljkräm').copyWith(
      embeddedParts: const [
        EmbeddedPart(
          heading: 'Fond',
          sourceTitle: 'Fond',
          status: EmbeddedPartStatus.missing,
        ),
      ],
    );
    await pump(tester, loaded: [selfMissing]);
    expect(find.text('Vaniljkräm saknas.'), findsOneWidget);
    expect(find.textContaining('finns inte bland dina recept'), findsNothing);
  });

  bandTest('cancelling the bake-in sheet leaves the part missing', (
    tester,
  ) async {
    await pump(tester, loaded: [own('k', 'Vaniljkräm')]);
    await tester.tap(
      find.byKey(const ValueKey('missing_part_action_Vaniljkräm')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();
    expect(vm.parts.missing.waiting, hasLength(1));
  });

  bandTest('baking it in takes the part and the row that named it', (
    tester,
  ) async {
    await pump(tester, loaded: [own('k', 'Vaniljkräm')]);
    await tester.tap(
      find.byKey(const ValueKey('missing_part_action_Vaniljkräm')),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Raden ”1 sats vaniljkräm” ersätts av delen, så delen räknas inte '
        'dubbelt i inköpslistan.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('part_bake_in')));
    await tester.pumpAndSettle();
    expect(vm.parts.missing.waiting, isEmpty);
    final rows = vm.ingredientsManager.values;
    expect(rows, contains('5 dl mjölk'));
    expect(rows.where((r) => r.contains('1 sats vaniljkräm')), isEmpty);
  });

  bandTest('a recipe that says "uteslut" starts those rows left out', (
    tester,
  ) async {
    await pump(
      tester,
      loaded: [own('k', 'Vaniljkräm')],
      steps: const ['Fyll med vaniljkrämen, uteslut mjölk.'],
    );
    await tester.tap(
      find.byKey(const ValueKey('missing_part_action_Vaniljkräm')),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Bortvalt eftersom receptet säger ”uteslut mjölk'),
      findsOneWidget,
    );
  });

  bandTest('several matches open the list with the name already searched', (
    tester,
  ) async {
    await pump(
      tester,
      loaded: [own('a', 'Mormors vaniljkräm'), own('b', 'Enkel vaniljkräm')],
    );
    expect(
      find.text('Vaniljkräm saknas. Flera av dina recept kan passa.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Välj recept'));
    await tester.pumpAndSettle();
    expect(find.text('Mormors vaniljkräm'), findsOneWidget);
    expect(find.text('Enkel vaniljkräm'), findsOneWidget);
    expect(find.text('Vaniljkräm'), findsWidgets);
  });

  bandTest('a list from the device cache never says it is not among them', (
    tester,
  ) async {
    recipes.fromCache = true;
    await pump(tester);
    expect(find.text('Vaniljkräm saknas.'), findsOneWidget);
    expect(find.textContaining('finns inte bland dina recept'), findsNothing);
  });

  bandTest('a list from the server with no match says so', (tester) async {
    await pump(tester);
    expect(
      find.text('Vaniljkräm saknas och finns inte bland dina recept.'),
      findsOneWidget,
    );
  });

  bandTest('no match says it is missing and keeps the part when later', (
    tester,
  ) async {
    await pump(tester);
    expect(find.textContaining('Vaniljkräm saknas'), findsOneWidget);
    await tester.tap(find.text('Lägg in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Senare'));
    await tester.pumpAndSettle();
    expect(vm.parts.missing.waiting, [missing]);
    expect(find.textContaining('Vaniljkräm saknas'), findsOneWidget);
  });

  bandTest('buying it ready removes the part and Ångra brings it back', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Lägg in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jag köper den färdig'));
    await tester.pumpAndSettle();
    expect(vm.parts.missing.waiting, isEmpty);
    expect(find.text('Vaniljkräm blir en vanlig ingrediens'), findsOneWidget);
    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();
    expect(vm.parts.missing.waiting, hasLength(1));
  });

  bandTest('writing it in keeps the part until a row is filled', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Lägg in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skriv in själv'));
    await tester.pumpAndSettle();
    expect(vm.parts.missing.waiting, hasLength(1));
    expect(vm.parts.missing.isWritingIn(missing), isTrue);
  });

  bandTest('the band and its sheet fit at text scale 2.0', (tester) async {
    await pump(tester, textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Lägg in'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
