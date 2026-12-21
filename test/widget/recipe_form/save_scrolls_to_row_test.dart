/// Spara on an imported recipe whose refused row sits below the screen
/// scrolls to that row, and the line above Spara names it (helhetstest
/// omgång 1: the save was refused with nothing on screen saying why).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/views/edit_recipe_view.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../test_support/base_unit_test.dart';
import '../../infrastructure/helpers/image_upload_service_from_get_it.dart';

void main() {
  group('Spara with a refused row below the screen', () {
    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      production.ServiceLocator.initialize(DIContainer());
    });

    setUp(() async {
      await TestServiceLocator.initialize();
      TestServiceLocator.registerMock<ParsedRecipeCache>(ParsedRecipeCache());
      // The editor writes a draft from the first edit (P6-U08a),
      // so the real auto-save manager reaches SharedPreferences in every test.
      SharedPreferences.setMockInitialValues({});
      // Both views build a real RecipeFormViewModel; EditRecipeView also
      // resolves CollaborativeStatusViewModel in initState. Same seam the
      // BUT-1309 tab-order suite uses (focus_traversal_group_test.dart).
      TestServiceLocator.registerMock<AuthService>(
        MockFactory.createAuthService(
          isAuthenticated: true,
          userId: 'test-user-123',
        ),
      );
      TestServiceLocator.registerMock<PermissionService>(
        MockFactory.createPermissionService(currentUserId: 'test-user-123'),
      );
      TestServiceLocator.registerMock<SocialRecipeService>(
        MockFactory.createSocialRecipeService(),
      );
      TestServiceLocator.registerFactory<CollaborativeStatusViewModel>(
        () => CollaborativeStatusViewModel(),
      );
      TestServiceLocator.registerMock<ImageUploadService>(
        imageUploadServiceFromGetIt(),
      );
      final mockTagService = mocks.MockPersonalTagService();
      TestServiceLocator.registerMock<PersonalTagService>(mockTagService);
      TestServiceLocator.registerMock<OfflineService>(
        OfflineService(
          authRepository: TestServiceLocator.get<AuthRepository>(),
        ),
      );
      TestServiceLocator.registerFactory<PersonalTagViewModel>(
        () => PersonalTagViewModel(service: mockTagService),
      );
    });

    tearDown(() async {
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    const screenHeight = 900.0;
    const longStep = 14;
    const longIngredient = 24;

    Future<void> pump(
      WidgetTester tester, {
      required bool edit,
      List<String>? ingredients,
      List<String>? instructions,
    }) async {
      tester.view.physicalSize = const Size(900, screenHeight);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final recipe = RecipeFactory.build(
        id: 'imported',
        title: 'Falafel',
        ingredients: ingredients ?? const ['400 g kikärtor', '1 lök'],
        instructions: instructions ?? const ['Rör ihop.'],
        createdBy: 'test-user-123',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: edit
              ? EditRecipeView(recipe: recipe)
              : SkrivSjalvReceptView(initialRecipe: recipe, isTemplate: true),
          wrapInScaffold: false,
        ),
      );
      await tester.pumpAndSettle();
    }

    final longSteps = [
      for (var i = 0; i < 20; i++)
        i == longStep ? 'Lång ${'x' * 501}' : 'Steg nummer ${i + 1}.',
    ];
    final longIngredients = [
      for (var i = 0; i < 30; i++)
        i == longIngredient ? 'Lång ${'x' * 201}' : '${i + 1} dl vatten',
    ];

    Future<void> expectScrollsToAndNames(
      WidgetTester tester, {
      required Finder row,
      required String sentence,
    }) async {
      expect(row, findsOneWidget);
      expect(
        tester.getTopLeft(row).dy,
        greaterThan(screenHeight),
        reason: 'the premise: the row starts below the screen',
      );

      await tester.tap(find.byKey(const ValueKey('recipe-form-save')));
      await tester.pumpAndSettle();

      expect(find.text(sentence), findsOneWidget);
      final top = tester.getTopLeft(row).dy;
      expect(top, greaterThanOrEqualTo(0));
      expect(top, lessThan(screenHeight / 2));
    }

    final stepRow = find.byKey(const ValueKey('step_ing_line_$longStep'));
    final ingredientRow = find.byKey(
      const ValueKey('ing_line_$longIngredient'),
    );

    testWidgets('a new recipe scrolls to the step and names it', (
      tester,
    ) async {
      await pump(tester, edit: false, instructions: longSteps);
      await expectScrollsToAndNames(
        tester,
        row: stepRow,
        sentence: 'Steg ${longStep + 1} är för långt',
      );
    });

    testWidgets('an edit scrolls to the step and names it', (tester) async {
      await pump(tester, edit: true, instructions: longSteps);
      await expectScrollsToAndNames(
        tester,
        row: stepRow,
        sentence: 'Steg ${longStep + 1} är för långt',
      );
    });

    testWidgets('an ingredient below the screen is scrolled to and named', (
      tester,
    ) async {
      await pump(tester, edit: false, ingredients: longIngredients);
      await expectScrollsToAndNames(
        tester,
        row: ingredientRow,
        sentence: 'Ingrediens ${longIngredient + 1} är för lång',
      );
    });
  });
}
