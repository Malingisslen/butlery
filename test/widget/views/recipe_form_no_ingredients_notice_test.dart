// BUT-2285, BUT-2484: an import that found no ingredients marks the gap.
// The same harness pins that both recipe editors name what is missing when
// Spara is tapped on an unfinished recipe, and that a misspelled ingredient
// row is asked about (FO-66).

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/views/edit_recipe_view.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../test_support/base_unit_test.dart';
import '../../infrastructure/helpers/image_upload_service_from_get_it.dart';

class _MockRegistry extends Mock implements IngredientRegistryService {}

void main() {
  group('BUT-2285 no-ingredients gap', () {
    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      production.ServiceLocator.initialize(DIContainer());
    });

    setUp(() async {
      await TestServiceLocator.initialize();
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

    Future<void> pump(
      WidgetTester tester, {
      required bool importedWithoutIngredients,
    }) async {
      // Tall enough that the lazy ListView builds the ingredient section.
      tester.view.physicalSize = const Size(900, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: SkrivSjalvReceptView(
            initialRecipe: RecipeFactory.build(
              id: 'recipe-but-2285',
              title: 'Importerat',
              ingredients: const [],
              instructions: const ['Blanda'],
            ),
            isTemplate: true,
            importedWithoutIngredients: importedWithoutIngredients,
          ),
          wrapInScaffold: false,
        ),
      );
      await tester.pumpAndSettle();
    }

    final notice = find.byKey(const ValueKey('importGap.ingredients'));

    testWidgets('is shown when the import found no ingredients', (
      tester,
    ) async {
      await pump(tester, importedWithoutIngredients: true);
      expect(notice, findsOneWidget);
    });

    testWidgets('is hidden when the form did not come from such an import', (
      tester,
    ) async {
      await pump(tester, importedWithoutIngredients: false);
      expect(notice, findsNothing);
    });

    testWidgets('disappears once an ingredient exists', (tester) async {
      await pump(tester, importedWithoutIngredients: true);
      await tester.tap(
        find.byKey(const ValueKey('importGap.ingredients.write')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Ingrediens 1'),
        '6 dl mjölk',
      );
      await tester.pumpAndSettle();
      expect(notice, findsNothing);
    });

    testWidgets('a misspelled ingredient is asked about when the row is left', (
      tester,
    ) async {
      final registry = _MockRegistry();
      when(() => registry.allIngredients).thenReturn({'mjölk'});
      TestServiceLocator.registerMock<IngredientRegistryService>(registry);
      await pump(tester, importedWithoutIngredients: true);
      await tester.tap(
        find.byKey(const ValueKey('importGap.ingredients.write')),
      );
      await tester.pumpAndSettle();
      final row = find.widgetWithText(TextFormField, 'Ingrediens 1');
      await tester.tap(row);
      await tester.pump();
      await tester.enterText(row, '6 dl mjökl');
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(find.text('Menade du mjölk?'), findsOneWidget);
    });

    group('save-blocked hint', () {
      final hint = find.byKey(const ValueKey('recipe-save-blocked-hint'));

      Future<void> pumpEditor(
        WidgetTester tester, {
        required Widget child,
      }) async {
        tester.view.physicalSize = const Size(900, 6000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          createLocalizedTestApp(child: child, wrapInScaffold: false),
        );
        await tester.pumpAndSettle();
      }

      Widget skrivSjalv(List<String> ingredients) => SkrivSjalvReceptView(
        initialRecipe: RecipeFactory.build(
          id: 'recipe-hint-new',
          title: 'Pannkakor',
          ingredients: ingredients,
          instructions: const ['Blanda'],
        ),
        isTemplate: true,
      );

      Widget editView(List<String> ingredients) => EditRecipeView(
        recipe: RecipeFactory.build(
          id: 'recipe-hint-edit',
          // The signed-in user's own recipe, so the editor offers the plain
          // save button rather than suggestion mode.
          createdBy: 'test-user-123',
          title: 'Pannkakor',
          ingredients: ingredients,
          instructions: const ['Blanda'],
        ),
      );

      final skrivSave = find.byKey(const ValueKey('recipe-form-save'));
      final editSave = find.byKey(const ValueKey('recipe-form-save'));

      Future<void> tapSave(WidgetTester tester, Finder save) async {
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();
      }

      testWidgets('skriv själv: Spara is never locked, shows nothing until '
          'tapped, then names the missing ingredient until it is added', (
        tester,
      ) async {
        await pumpEditor(tester, child: skrivSjalv(const []));

        expect(hint, findsNothing);
        expect(
          tester.widget<FormButton>(find.byType(FormButton).last).onPressed,
          isNotNull,
        );

        await tapSave(tester, skrivSave);
        expect(hint, findsOneWidget);
        expect(
          find.descendant(
            of: hint,
            matching: find.text(
              'Lägg till minst en ingrediens för att kunna spara.',
            ),
          ),
          findsOneWidget,
        );

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Ingrediens 1'),
          '6 dl mjölk',
        );
        await tester.pumpAndSettle();
        expect(hint, findsNothing);
      });

      testWidgets('skriv själv: everything missing is listed at once', (
        tester,
      ) async {
        await pumpEditor(
          tester,
          child: SkrivSjalvReceptView(
            initialRecipe: RecipeFactory.build(
              id: 'recipe-hint-empty-title',
              title: '',
              ingredients: const [],
              instructions: const [],
            ),
            isTemplate: true,
          ),
        );

        await tapSave(tester, skrivSave);
        for (final line in const [
          'Skriv en titel för att kunna spara.',
          'Lägg till minst en ingrediens för att kunna spara.',
          'Lägg till minst ett steg för att kunna spara.',
        ]) {
          expect(
            find.descendant(of: hint, matching: find.text(line)),
            findsOneWidget,
            reason: line,
          );
        }
      });

      testWidgets('skriv själv: a restored draft shows its title in the '
          'field', (tester) async {
        await pumpEditor(
          tester,
          child: SkrivSjalvReceptView(
            initialRecipe: RecipeFactory.build(
              id: 'recipe-hint-restore',
              title: '',
              ingredients: const [],
              instructions: const [],
            ),
            isTemplate: true,
          ),
        );

        SharedPreferences.setMockInitialValues({
          'recipe_draft_d1': jsonEncode({
            'title': 'Köttbullar',
            'ingredients': [''],
            'instructions': [''],
            'tags': <String>[],
          }),
        });
        final viewModel = Provider.of<RecipeFormViewModel>(
          tester.element(find.byType(TextFormField).first),
          listen: false,
        );
        expect(await viewModel.loadFromDraft('d1'), isTrue);
        await tester.pumpAndSettle();

        expect(
          find.widgetWithText(TextFormField, 'Köttbullar'),
          findsOneWidget,
        );
      });

      testWidgets('both editors offer Tala in beside ingredients and steps', (
        tester,
      ) async {
        await pumpEditor(tester, child: skrivSjalv(const ['6 dl mjölk']));
        expect(find.byTooltip('Tala in ingredienser'), findsOneWidget);
        expect(find.byTooltip('Tala in steg'), findsOneWidget);

        await pumpEditor(tester, child: editView(const ['6 dl mjölk']));
        expect(find.byTooltip('Tala in ingredienser'), findsOneWidget);
        expect(find.byTooltip('Tala in steg'), findsOneWidget);
      });

      testWidgets('skriv själv: a valid recipe shows no hint', (tester) async {
        await pumpEditor(tester, child: skrivSjalv(const ['6 dl mjölk']));

        expect(hint, findsNothing);
      });

      testWidgets('edit: Spara is never locked and names the missing '
          'ingredient after a tap, gone once it is added', (tester) async {
        await pumpEditor(tester, child: editView(const []));

        expect(hint, findsNothing);
        await tapSave(tester, editSave);
        expect(hint, findsOneWidget);
        expect(
          find.descendant(
            of: hint,
            matching: find.text(
              'Lägg till minst en ingrediens för att kunna spara.',
            ),
          ),
          findsOneWidget,
        );

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Ingrediens 1'),
          '6 dl mjölk',
        );
        await tester.pumpAndSettle();
        expect(hint, findsNothing);
      });

      testWidgets('edit: a valid recipe shows no hint', (tester) async {
        await pumpEditor(tester, child: editView(const ['6 dl mjölk']));

        expect(hint, findsNothing);
      });
    });
  });
}
