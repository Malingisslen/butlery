/// BUT-2518/2519 del 5c: the band offering a side the import named, driven
/// against a real [RecipeFormViewModel].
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
import 'package:butlery/widgets/recipe/recipe_form/related_from_import_banners.dart';

import '../../infrastructure/builders/recipe_builder.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';

void main() {
  late MockUnifiedRecipeService recipes;
  late RecipeFormViewModel vm;

  Recipe own(String id, String title) => RecipeBuilder()
      .withId(id)
      .withCreatedBy('test-user-123')
      .withTitle(title)
      .build();

  Future<void> pump(
    WidgetTester tester, {
    required List<Recipe> loaded,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    recipes.setRecipeState(
      recipes: loaded,
      currentUserId: 'test-user-123',
      isInitialized: true,
    );
    vm = RecipeFormViewModel(
      recipeService: recipes,
      relatedNames: const ['Pressgurka'],
    );
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: RelatedFromImportBanners(viewModel: vm),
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
    recipes = MockUnifiedRecipeService();
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  bandTest('no matching own recipe shows no band', (tester) async {
    await pump(tester, loaded: [own('x', 'Gratäng')]);
    expect(find.textContaining('nämns som tillbehör'), findsNothing);
  });

  bandTest(
    'a match offers the link; a tap picks it and a second tap takes it back',
    (
      tester,
    ) async {
      await pump(tester, loaded: [own('p', 'Pressgurka')]);
      expect(
        find.text(
          'Pressgurka nämns som tillbehör. Vill du lägga Pressgurka under '
          'Relaterade recept?',
        ),
        findsOneWidget,
      );
      expect(vm.relatedFromImport.isChosen('p'), isFalse);

      await tester.tap(find.byKey(const ValueKey('related_from_import_p')));
      await tester.pumpAndSettle();
      expect(vm.relatedFromImport.isChosen('p'), isTrue);
      expect(
        find.text('Pressgurka läggs under Relaterade recept när du sparar.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('related_from_import_p')));
      await tester.pumpAndSettle();
      expect(vm.relatedFromImport.isChosen('p'), isFalse);
    },
  );

  bandTest('stays whole at text scale 2.0 with a 48 dp band', (tester) async {
    await pump(tester, loaded: [own('p', 'Pressgurka')], textScale: 2);
    expect(tester.takeException(), isNull);
    final size = tester.getSize(
      find.byKey(const ValueKey('related_from_import_p')),
    );
    expect(size.height, greaterThanOrEqualTo(48));
  });
}
