/// BUT-2602, the whole way: a photo with a crossed-out line is read by the
/// real OCR service, parsed by the real import and opened in the real form.
/// Only the phone's text reader is replaced.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/ocr_extraction_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';
import 'package:butlery/widgets/recipe/recipe_form/sectioned_ingredient_list_builder.dart';

import '../../fixtures/struck_page.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/helpers/image_upload_service_from_get_it.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../test_support/base_unit_test.dart';

const _lines = [
  'Citronris med persilja',
  'Ingredienser',
  '3 dl ris',
  '1 tsk mjölkpulver',
  '1 citron',
  '2 msk persilja',
  'Gör så här',
  '1. Koka riset i 20 minuter.',
  '2. Blanda riset med citron och persilja.',
];
const _note = 'Ser överstruken ut. Ta bort raden om den inte ska med.';

void main() {
  group('a crossed-out line in a photographed recipe', () {
    late ParsedRecipeCache cache;
    late Directory tmp;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      production.ServiceLocator.initialize(DIContainer());
    });

    setUp(() async {
      await TestServiceLocator.initialize();
      SharedPreferences.setMockInitialValues({});
      tmp = Directory.systemTemp.createTempSync('struck_row_');
      cache = ParsedRecipeCache();
      TestServiceLocator.registerMock<ParsedRecipeCache>(cache);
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
      final tags = mocks.MockPersonalTagService();
      TestServiceLocator.registerMock<PersonalTagService>(tags);
      TestServiceLocator.registerMock<OfflineService>(
        OfflineService(
          authRepository: TestServiceLocator.get<AuthRepository>(),
        ),
      );
      TestServiceLocator.registerFactory<PersonalTagViewModel>(
        () => PersonalTagViewModel(service: tags),
      );
    });

    tearDown(() async {
      OCRExtractionService.resetForTesting();
      tmp.deleteSync(recursive: true);
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    Future<Recipe> importPhoto(Map<int, Stroke> strokes) async {
      final page = DrawnPage(
        // The drawn font lacks å, ä and ö.
        [
          for (final l in _lines)
            l.replaceAll(RegExp('[åä]'), 'a').replaceAll('ö', 'o'),
        ],
        texts: _lines,
        strokes: strokes,
      );
      OCRExtractionService.createForTesting(
        testDeviceRecognizer: PageReader(page.layout),
        testOnDeviceEnabled: () => true,
        testLayoutEnabled: () => true,
        registerAsInstance: true,
      );
      final vm = PhotoImportViewModel(
        importManager: ImportManager.withStrategies(
          mocks.MockPersonalRecipeOperations(),
          [TextImportStrategy(parsedRecipeCache: () => cache)],
        ),
      );
      addTearDown(vm.dispose);
      final file = File('${tmp.path}/${strokes.length}.png')
        ..writeAsBytesSync(page.bytes);
      await vm.loadImagesFromPaths([file.path]);
      await vm.readPages();
      return vm.parsedRecipes.single;
    }

    Future<RecipeFormViewModel> openForm(
      WidgetTester tester,
      Recipe recipe,
    ) async {
      tester.view.physicalSize = const Size(900, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: SkrivSjalvReceptView(
            key: ValueKey(recipe.id),
            initialRecipe: recipe,
            isTemplate: true,
          ),
          wrapInScaffold: false,
        ),
      );
      await tester.pumpAndSettle();
      return tester
          .element(find.byType(SectionedIngredientListBuilder).first)
          .read<RecipeFormViewModel>();
    }

    testWidgets('the form says so on that row, until the row is edited', (
      tester,
    ) async {
      final recipe = (await tester.runAsync(
        () => importPhoto({3: Stroke.across}),
      ))!;
      final vm = await openForm(tester, recipe);
      final row = vm.ingredientsManager.values.indexOf('1 tsk mjölkpulver');

      expect(row, isNonNegative);
      expect(find.text(_note), findsOneWidget);
      expect(find.byKey(ValueKey('ing_struck_note_$row')), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, '1 tsk mjölkpulver'),
        '2 tsk mjölkpulver',
      );
      await tester.pumpAndSettle();
      expect(find.text(_note), findsNothing);
      expect(vm.ingredientsManager.values, contains('2 tsk mjölkpulver'));
    });

    testWidgets('removing the row is the user\'s own tap and takes the note '
        'with it', (tester) async {
      final recipe = (await tester.runAsync(
        () => importPhoto({3: Stroke.across}),
      ))!;
      final vm = await openForm(tester, recipe);
      final row = vm.ingredientsManager.values.indexOf('1 tsk mjölkpulver');

      vm.removeIngredient(row);
      await tester.pumpAndSettle();

      expect(find.text(_note), findsNothing);
      expect(
        vm.ingredientsManager.values.where((v) => v.isNotEmpty),
        recipe.ingredients.where((l) => l != '1 tsk mjölkpulver'),
      );
    });

    testWidgets('the ingredients are the same with and without the mark', (
      tester,
    ) async {
      final (struck, clean) = (await tester.runAsync(
        () async => (
          await importPhoto({3: Stroke.across}),
          await importPhoto(const {}),
        ),
      ))!;
      expect(struck.ingredients, contains('1 tsk mjölkpulver'));
      expect(struck.ingredients, clean.ingredients);
      expect(struck.instructions, clean.instructions);

      List<Object?> saved(RecipeFormViewModel vm) {
        final recipe = vm.state.createRecipe();
        return [
          recipe.ingredients,
          [for (final i in recipe.structuredIngredients) i.toJson()],
          recipe.instructions,
        ];
      }

      final marked = await openForm(tester, struck);
      expect(find.text(_note), findsOneWidget);
      final withMark = saved(marked);

      final unmarked = await openForm(tester, clean);
      expect(find.text(_note), findsNothing);
      expect(withMark, saved(unmarked));
    });
  });
}
