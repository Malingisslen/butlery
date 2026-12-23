// FO-33: the form has one portion selector; amounts are only recalculated on
// "Räkna om", and Ångra gives them back.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/views/edit_recipe_view.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';
import 'package:butlery/viewmodels/recipe_form/portion_amounts.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:butlery/widgets/common/input/portion_scaler.dart';
import 'package:butlery/widgets/recipe/recipe_form/portion_amounts_row.dart';
import 'package:butlery/widgets/recipe/recipe_form/portions_field.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../test_support/base_unit_test.dart';
import '../../infrastructure/helpers/image_upload_service_from_get_it.dart';

void main() {
  group('recipe form: one portion selector', () {
    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      production.ServiceLocator.initialize(DIContainer());
    });

    // Same seam as recipe_form_meal_type_dropdown_test.dart: the view builds a
    // real RecipeFormViewModel, so its dependencies have to be resolvable.
    setUp(() async {
      await TestServiceLocator.initialize();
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

    Recipe stored({int? portions = 4}) => RecipeFactory.build(
      id: 'recipe-fo-33',
      title: 'Testrecept',
      description: 'Beskrivning',
      ingredients: const ['400 g mjöl', '1 dl mjölk'],
      instructions: const ['Blanda', 'Grädda'],
      portions: portions,
      createdBy: 'test-user-123',
    );

    // The draft indicator animates on after a change, so the tree never
    // settles.
    Future<void> frames(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> pumpForm(WidgetTester tester, Widget view) async {
      await tester.pumpWidget(
        createLocalizedTestApp(child: view, wrapInScaffold: false),
      );
      await tester.pumpAndSettle();
    }

    final field = find.byType(RecipeFormPortionsField);
    final row = find.byType(PortionAmountsRow);
    final more = find.byKey(RecipeFormPortionsField.moreKey);

    RecipeFormViewModel viewModel(WidgetTester tester) =>
        tester.element(field).read<RecipeFormViewModel>();

    List<String> amounts(WidgetTester tester) => [
      for (final c in viewModel(tester).ingredientControllers)
        if (c.text.isNotEmpty) c.text,
    ];

    Future<void> press(WidgetTester tester, Finder button) async {
      await tester.ensureVisible(button);
      await frames(tester);
      await tester.tap(button);
      await frames(tester);
    }

    testWidgets('the form has no second selector', (tester) async {
      await pumpForm(tester, EditRecipeView(recipe: stored()));

      expect(field, findsOneWidget);
      expect(find.byType(PortionScaler), findsNothing);
      expect(row, findsNothing);
    });

    testWidgets('a new number offers, recalculates and undoes', (tester) async {
      await pumpForm(tester, EditRecipeView(recipe: stored()));
      for (var i = 0; i < 4; i++) {
        await press(tester, more);
      }

      expect(find.text('Mängderna gäller 4 portioner.'), findsOneWidget);
      expect(amounts(tester), ['400 g mjöl', '1 dl mjölk']);

      await press(tester, find.text('Räkna om till 8'));
      expect(amounts(tester), ['800 g mjöl', '2 dl mjölk']);
      expect(
        find.text('Mängderna omräknade till 8 portioner.'),
        findsOneWidget,
      );

      await press(tester, find.text('Ångra'));
      expect(amounts(tester), ['400 g mjöl', '1 dl mjölk']);
      expect(viewModel(tester).portions, 8);
      expect(find.text('Räkna om till 8'), findsOneWidget);
    });

    testWidgets('typing in an ingredient takes Ångra away', (tester) async {
      await pumpForm(tester, EditRecipeView(recipe: stored()));
      await press(tester, more);
      await press(tester, find.text('Räkna om till 5'));
      expect(row, findsOneWidget);

      final line = find.byWidgetPredicate(
        (w) => w is EditableText && w.controller.text == '500 g mjöl',
      );
      await tester.scrollUntilVisible(
        line,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await frames(tester);
      await tester.enterText(line.first, '550 g mjöl');
      await frames(tester);

      expect(amounts(tester).first, '550 g mjöl');
      await tester.scrollUntilVisible(
        field,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await frames(tester);
      expect(row, findsNothing);
    });

    testWidgets('an unknown basis or an empty number shows no row', (
      tester,
    ) async {
      await pumpForm(tester, EditRecipeView(recipe: stored(portions: null)));
      await press(tester, more);
      expect(row, findsNothing);
    });

    testWidgets('emptying the number hides the row', (tester) async {
      await pumpForm(tester, EditRecipeView(recipe: stored(portions: 1)));
      await press(tester, more);
      expect(row, findsOneWidget);

      viewModel(tester).setPortions(null);
      await frames(tester);
      expect(row, findsNothing);
    });

    testWidgets('creating a recipe shows no row', (tester) async {
      await pumpForm(
        tester,
        SkrivSjalvReceptView(initialRecipe: stored()),
      );
      await press(tester, more);
      expect(row, findsNothing);
    });

    testWidgets('320 dp at 200 % text does not overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final status in [
        PortionAmountsStatus.offer,
        PortionAmountsStatus.recalculated,
      ]) {
        await tester.pumpWidget(
          createLocalizedTestApp(
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: PortionAmountsRow(
                  status: status,
                  amountsPortions: 100,
                  portions: 100,
                  onRecalculate: () {},
                  onUndo: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });

    test('a restored draft keeps what the amounts are stated for', () async {
      var form = RecipeFormState(initialRecipe: stored())..setPortions(8);
      final data = form.serializeFormData();
      form.dispose();

      SharedPreferences.setMockInitialValues({
        'recipe_draft_d1': jsonEncode(data),
      });
      form = RecipeFormState();
      addTearDown(form.dispose);
      expect(form.portionAmounts.basis, isNull);
      expect(await form.loadFromDraft('d1'), isTrue);

      expect(form.portions, 8);
      expect(form.portionAmounts.basis, 4);
      expect(form.portionAmountsStatus, PortionAmountsStatus.offer);
    });

    test('a draft that states nothing clears the loaded basis', () async {
      SharedPreferences.setMockInitialValues({});
      var form = RecipeFormState(initialRecipe: stored());
      final data = form.serializeFormData()..remove('amountsPortions');
      form.dispose();

      SharedPreferences.setMockInitialValues({
        'recipe_draft_d2': jsonEncode(data),
      });
      form = RecipeFormState(initialRecipe: stored());
      addTearDown(form.dispose);
      expect(form.portionAmounts.basis, 4);
      expect(await form.loadFromDraft('d2'), isTrue);

      expect(form.portionAmounts.basis, isNull);
    });
  });
}
