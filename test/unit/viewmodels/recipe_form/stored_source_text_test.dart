/// Källtext: the recipe editor reads the owner's stored page text when an
/// own saved recipe opens, and deletes it on request, driven against a real
/// [RecipeFormViewModel].
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

const _me = 'test-user-123';
const _page = 'Laxpudding\n600 g potatis';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MockUnifiedRecipeService recipes;
  final vms = <RecipeFormViewModel>[];

  Recipe recipe({String createdBy = _me, String? sourceText}) {
    final built = RecipeBuilder()
        .withId('r1')
        .withCreatedBy(createdBy)
        .withTitle('Laxpudding')
        .withIngredients(['600 g potatis'])
        .withInstructions(['Skiva'])
        .build();
    return sourceText == null ? built : built.copyWith(sourceText: sourceText);
  }

  Future<RecipeFormViewModel> open(Recipe r, {bool isTemplate = false}) async {
    final vm = RecipeFormViewModel(
      recipeService: recipes,
      initialRecipe: r,
      isTemplate: isTemplate,
    );
    vms.add(vm);
    await pumpEventQueue();
    return vm;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestServiceLocator.reset();
    await TestServiceLocator.initialize();
    prod_locator.ServiceLocator.initialize(DIContainer());
    recipes = MockUnifiedRecipeService()
      ..setRecipeState(currentUserId: _me, isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    when(() => recipes.readSourceText(any())).thenAnswer((_) async => _page);
    when(() => recipes.deleteSourceText(any())).thenAnswer((_) async => true);
  });

  tearDown(() async {
    for (final vm in vms) {
      vm.dispose();
    }
    vms.clear();
    await TestServiceLocator.reset();
  });

  group('load', () {
    test('an own saved recipe reads its stored text', () async {
      final vm = await open(recipe());

      verify(() => recipes.readSourceText('r1')).called(1);
      expect(vm.hasStoredSourceText, isTrue);
      expect(vm.state.originalSourceText, _page);
    });

    test('no stored text leaves the control hidden', () async {
      when(() => recipes.readSourceText(any())).thenAnswer((_) async => null);
      final vm = await open(recipe());

      expect(vm.hasStoredSourceText, isFalse);
    });

    test('a failed read leaves the control hidden', () async {
      when(
        () => recipes.readSourceText(any()),
      ).thenAnswer((_) async => throw StateError('offline'));
      final vm = await open(recipe());

      expect(vm.hasStoredSourceText, isFalse);
    });

    test('someone else\'s recipe is not read', () async {
      final vm = await open(recipe(createdBy: 'owner-uid'));

      expect(vm.suggestsChange, isTrue);
      verifyNever(() => recipes.readSourceText(any()));
      expect(vm.hasStoredSourceText, isFalse);
    });

    test('an import (template) is not read', () async {
      await open(recipe(), isTemplate: true);

      verifyNever(() => recipes.readSourceText(any()));
    });
  });

  group('deleteStoredSourceText', () {
    test('deletes the stored text and forgets it in the form', () async {
      // The form also holds the text itself, as a recipe still carrying it
      // in memory does; a later save must not write it back.
      final vm = await open(recipe(sourceText: _page));

      expect(await vm.deleteStoredSourceText(), isTrue);

      verify(() => recipes.deleteSourceText('r1')).called(1);
      expect(vm.hasStoredSourceText, isFalse);
      expect(vm.state.sourceText, isNull);
      expect(vm.state.originalSourceText, isNull);
      expect(vm.isDeletingStoredSourceText, isFalse);
    });

    test('a failed delete keeps the text', () async {
      when(
        () => recipes.deleteSourceText(any()),
      ).thenAnswer((_) async => false);
      final vm = await open(recipe(sourceText: _page));

      expect(await vm.deleteStoredSourceText(), isFalse);

      expect(vm.hasStoredSourceText, isTrue);
      expect(vm.state.sourceText, _page);
      expect(vm.isDeletingStoredSourceText, isFalse);
    });

    test('a throwing delete counts as failed', () async {
      when(
        () => recipes.deleteSourceText(any()),
      ).thenAnswer((_) async => throw StateError('refused'));
      final vm = await open(recipe());

      expect(await vm.deleteStoredSourceText(), isFalse);
      expect(vm.hasStoredSourceText, isTrue);
    });
  });
}
