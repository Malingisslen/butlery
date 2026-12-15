/// Källtext: the editor row for the owner's stored page text, driven against
/// a real [RecipeFormViewModel]. Shown only while a stored text exists; "Ta
/// bort" asks first, then deletes through the view model and goes away.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/recipe/recipe_form/stored_source_text_row.dart';

import '../../infrastructure/builders/recipe_builder.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';

const _label = 'Sparad text från sidan';
const _deleteKey = ValueKey('stored-source-text-delete');

void main() {
  late MockUnifiedRecipeService recipes;
  late RecipeFormViewModel vm;

  Future<void> pump(WidgetTester tester) async {
    final dish = RecipeBuilder()
        .withId('r1')
        .withCreatedBy('test-user-123')
        .withTitle('Laxpudding')
        .withIngredients(['600 g potatis'])
        .withInstructions(['Skiva'])
        .build();
    vm = RecipeFormViewModel(recipeService: recipes, initialRecipe: dish);
    await tester.pumpWidget(
      createLocalizedTestApp(child: StoredSourceTextRow(viewModel: vm)),
    );
    await tester.pumpAndSettle();
  }

  void rowTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      vm.dispose();
    });
  }

  Future<void> tapDeleteAndConfirm(WidgetTester tester) async {
    await tester.tap(find.byKey(_deleteKey));
    await tester.pumpAndSettle();
    expect(find.text('Ta bort texten från sidan?'), findsOneWidget);
    await tester.tap(find.text('Ta bort texten'));
    await tester.pumpAndSettle();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestServiceLocator.reset();
    await TestServiceLocator.initialize();
    prod_locator.ServiceLocator.initialize(DIContainer());
    recipes = MockUnifiedRecipeService()
      ..setRecipeState(currentUserId: 'test-user-123', isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    when(
      () => recipes.readSourceText(any()),
    ).thenAnswer((_) async => 'Laxpudding\n600 g potatis');
    when(() => recipes.deleteSourceText(any())).thenAnswer((_) async => true);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  rowTest('no stored text: no row', (tester) async {
    when(() => recipes.readSourceText(any())).thenAnswer((_) async => null);
    await pump(tester);

    expect(find.text(_label), findsNothing);
    expect(find.byKey(_deleteKey), findsNothing);
  });

  rowTest('a stored text shows the row with a 48 dp "Ta bort"', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text(_label), findsOneWidget);
    expect(find.text('Ta bort'), findsOneWidget);
    final size = tester.getSize(find.byKey(_deleteKey));
    expect(size.height, greaterThanOrEqualTo(AppDimensions.minTouchTarget));
  });

  rowTest('confirming deletes through the view model and hides the row', (
    tester,
  ) async {
    await pump(tester);
    await tapDeleteAndConfirm(tester);

    verify(() => recipes.deleteSourceText('r1')).called(1);
    expect(find.text(_label), findsNothing);
    expect(find.text('Texten från sidan är borttagen'), findsOneWidget);
  });

  rowTest('cancelling deletes nothing and keeps the row', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(_deleteKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();

    verifyNever(() => recipes.deleteSourceText(any()));
    expect(find.text(_label), findsOneWidget);
  });

  rowTest('a failed delete says so and keeps the row', (tester) async {
    when(() => recipes.deleteSourceText(any())).thenAnswer((_) async => false);
    await pump(tester);
    await tapDeleteAndConfirm(tester);

    expect(
      find.textContaining('Kunde inte ta bort texten från sidan'),
      findsOneWidget,
    );
    expect(find.textContaining('Texten finns kvar.'), findsOneWidget);
    expect(find.text(_label), findsOneWidget);
  });
}
