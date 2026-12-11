/// Removing a picture in either recipe editor says "Foto borttaget" with
/// Ångra, and Ångra puts the picture back where it was.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/image/universal_image_manager.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_image_removal.dart';

import '../../infrastructure/builders/recipe_builder.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';

void main() {
  const a = 'https://firebase.com/storage/a.jpg';
  const b = 'https://firebase.com/storage/b.jpg';
  const c = 'https://firebase.com/storage/c.jpg';
  late RecipeFormViewModel vm;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestServiceLocator.reset();
    await TestServiceLocator.initialize();
    prod_locator.ServiceLocator.initialize(DIContainer());
    final recipes = MockUnifiedRecipeService();
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    vm = RecipeFormViewModel(
      recipeService: recipes,
      initialRecipe: RecipeBuilder()
          .withId('recipe-test-user-123-001')
          .withCreatedBy('test-user-123')
          .withTitle('Gratäng')
          .withImageUrls([a, b, c])
          .build(),
    );
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  testWidgets('removing the cover says Foto borttaget, Ångra brings the cover '
      'back first', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => removeRecipeImageWithUndo(context, vm, 0),
              child: const Text('ta bort'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('ta bort'));
    await tester.pumpAndSettle();

    expect(vm.imageUrls, [b, c]);
    expect(find.text('Foto borttaget'), findsOneWidget);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();
    expect(vm.imageUrls, [a, b, c]);

    await tester.pumpWidget(const SizedBox());
    vm.dispose();
  });

  testWidgets('the cross on a picture, through the image manager, removes '
      'that picture and offers Ångra', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Scaffold(
          body: Builder(
            builder: (context) => ListenableBuilder(
              listenable: vm,
              builder: (context, _) => UniversalImageManager.recipeEdit(
                imageUrls: vm.imageUrls,
                onRemoveImage: (index) =>
                    removeRecipeImageWithUndo(context, vm, index),
                onReorder: vm.reorderImages,
                onPickImage: () {},
              ),
            ),
          ),
        ),
      ),
    );

    Finder cross(int tile) => find.descendant(
      of: find.byKey(ValueKey('image-tile-$tile')),
      matching: find.byType(InkWell),
    );

    await tester.tap(cross(1));
    await tester.pumpAndSettle();
    expect(vm.imageUrls, [a, c]);
    expect(find.text('Foto borttaget'), findsOneWidget);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();
    expect(vm.imageUrls, [a, b, c]);

    await tester.tap(cross(0));
    await tester.pumpAndSettle();
    expect(vm.imageUrls, [b, c]);

    await tester.pumpWidget(const SizedBox());
    vm.dispose();
  });

  testWidgets('dropping a picture on another reorders the form list', (
    tester,
  ) async {
    vm.reorderImages(2, 0);
    expect(vm.imageUrls, [c, a, b]);

    await tester.pumpWidget(const SizedBox());
    vm.dispose();
  });
}
