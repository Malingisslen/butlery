// Step headings in the editor (BUT-2518): the view mounts a second sectioned
// list for the steps, wired to the step sidecar, and a heading typed there
// reaches the recipe the form builds.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/app_icon_button.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';
import 'package:butlery/widgets/recipe/recipe_form/sectioned_ingredient_list_builder.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/image_upload_service_from_get_it.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../test_support/base_unit_test.dart';

Recipe _pot() => RecipeFactory.build(
  id: 'pot',
  title: 'Pot au feu',
  ingredients: const ['800 g högrev', '2 morötter'],
  instructions: const ['Koka köttet'],
);

/// Bakes [_pot] into the open form the way the add-part flow ends, and
/// checks what the ingredient list then draws for that part.
Future<void> _expectBakedPartHeading(
  WidgetTester tester,
  RecipeFormViewModel vm,
) async {
  vm.editParts(
    (p) => p.bakeIn(_pot(), scale: 1, dishHeading: 'Dillkött'),
  );
  await tester.pumpAndSettle();
  final id = vm.state.ingredientSectionState.headingIds.firstWhere(
    (id) => vm.parts.partAt(id) != null,
  );

  final heading = find.byKey(ValueKey('hdr_$id'));
  expect(heading, findsOneWidget);
  expect(
    find.descendant(
      of: heading,
      matching: find.text('från ditt recept · 1 sats'),
    ),
    findsOneWidget,
  );
  expect(find.byKey(ValueKey('part_menu_$id')), findsOneWidget);
  expect(
    find.descendant(of: heading, matching: find.byType(AppIconButton)),
    findsNothing,
  );
  // A plain heading keeps its delete button: the dish's own rows were given
  // one when the part went in above them.
  final other = vm.state.ingredientSectionState.headingIds.firstWhere(
    (h) => h != id,
  );
  expect(
    find.descendant(
      of: find.byKey(ValueKey('hdr_$other')),
      matching: find.byType(AppIconButton),
    ),
    findsOneWidget,
  );
}

void main() {
  group('skriv själv: step headings', () {
    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      production.ServiceLocator.initialize(DIContainer());
    });

    setUp(() async {
      await TestServiceLocator.initialize();
      SharedPreferences.setMockInitialValues({});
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

    testWidgets('the ingredient list offers "Lägg till del från recept" and '
        'draws a baked-in part with its subtitle and menu', (tester) async {
      tester.view.physicalSize = const Size(900, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: SkrivSjalvReceptView(
            initialRecipe: RecipeFactory.build(
              id: 'recipe-part',
              title: 'Dillkött',
              ingredients: const ['500 g kött'],
              instructions: const ['Koka köttet'],
            ),
            isTemplate: true,
          ),
          wrapInScaffold: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('add_part_from_recipe')),
        findsOneWidget,
      );
      await _expectBakedPartHeading(
        tester,
        tester
            .element(find.byType(SectionedIngredientListBuilder).first)
            .read<RecipeFormViewModel>(),
      );
    });

    testWidgets('a step heading is drawn by the step list only, and an edit '
        'to it is what the form saves', (tester) async {
      tester.view.physicalSize = const Size(900, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: SkrivSjalvReceptView(
            initialRecipe: RecipeFactory.build(
              id: 'recipe-steps',
              title: 'Dillkött',
              ingredients: const ['500 g kött'],
              instructions: const ['Koka köttet', 'Rör såsen'],
            ).copyWith(instructionSections: const ['', 'Sås']),
            isTemplate: true,
          ),
          wrapInScaffold: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('step_hdr_hdr_0')), findsOneWidget);
      // The ingredient list has no heading of its own here.
      expect(find.byKey(const ValueKey('hdr_hdr_0')), findsNothing);
      final heading = find.widgetWithText(TextField, 'Sås');
      expect(heading, findsOneWidget);

      await tester.enterText(heading, 'Gratäng');
      await tester.pumpAndSettle();

      final vm = tester
          .element(find.byType(SectionedIngredientListBuilder).first)
          .read<RecipeFormViewModel>();
      expect(vm.state.createRecipe().core.instructionSections, ['', 'Gratäng']);
    });
  });
}
