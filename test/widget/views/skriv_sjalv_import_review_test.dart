/// An imported recipe opens as a review: where it came from, what to check,
/// and a way to throw the import away.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/parsing/feedback/import_correction_snapshot.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/core/keyboard/keyboard_submittable_form.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../test_support/base_unit_test.dart';
import '../../infrastructure/helpers/image_upload_service_from_get_it.dart';

void main() {
  group(
    'Skriv själv import review',
    () {
      setUpAll(() async {
        await BaseUnitTest.setupUnit();
        production.ServiceLocator.initialize(DIContainer());
      });

      setUp(() async {
        await TestServiceLocator.initialize();
        final cache = ParsedRecipeCache()
          ..store(
            'imported-recipe',
            ParsedRecipe.empty(
              metadata: ParseMetadata.cacheHit(
                source: ImportSource.url,
                parserVersion: '1.0.0',
              ),
            ).copyWith(title: FieldResult.low('Dålig titel')),
          );
        TestServiceLocator.registerMock<ParsedRecipeCache>(cache);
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

      Future<void> pumpBanner(WidgetTester tester) async {
        await tester.pumpWidget(
          createLocalizedTestApp(
            child: SkrivSjalvReceptView(
              initialRecipe: RecipeFactory.build(
                id: 'imported-recipe',
                title: 'Dålig titel',
                ingredients: const ['Mjöl'],
                instructions: const ['Blanda'],
              ),
              isTemplate: true,
            ),
            wrapInScaffold: false,
          ),
        );
        await tester.pumpAndSettle();
      }

      testWidgets(
        'an import opens as a review with the fields to check marked',
        (
          tester,
        ) async {
          await pumpBanner(tester);

          expect(find.text('Granska importerat recept'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('importReviewSummary')),
            findsOneWidget,
          );
          expect(find.textContaining('fält att kontrollera'), findsOneWidget);
          expect(find.text('Kasta importen'), findsOneWidget);
          expect(find.textContaining('konfidens'), findsNothing);
        },
      );

      testWidgets('Kasta importen leaves the form without saving', (
        tester,
      ) async {
        await pumpBanner(tester);

        await tester.ensureVisible(find.text('Kasta importen'));
        await tester.tap(find.text('Kasta importen'));
        await tester.pumpAndSettle();

        expect(find.text('Granska importerat recept'), findsNothing);
      });

      testWidgets('a recipe written from scratch is not a review', (
        tester,
      ) async {
        await tester.pumpWidget(
          createLocalizedTestApp(
            child: const SkrivSjalvReceptView(),
            wrapInScaffold: false,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Granska importerat recept'), findsNothing);
        expect(find.byKey(const ValueKey('importReviewSummary')), findsNothing);
        expect(find.text('Kasta importen'), findsNothing);
      });

      testWidgets(
        'a light snapshot from a photo or text import is a review too',
        (
          tester,
        ) async {
          TestServiceLocator.get<ParsedRecipeCache>().store(
            'light-recipe',
            ParsedRecipe.empty(
              metadata: ParseMetadata.cacheHit(
                source: ImportSource.url,
                parserVersion: ImportCorrectionSnapshot.snapshotParserVersion,
              ),
            ),
          );
          await tester.pumpWidget(
            createLocalizedTestApp(
              child: SkrivSjalvReceptView(
                initialRecipe: RecipeFactory.build(
                  id: 'light-recipe',
                  title: 'Fotograferad soppa',
                  ingredients: const ['Buljong'],
                  instructions: const ['Koka'],
                ),
                isTemplate: true,
              ),
              wrapInScaffold: false,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Granska importerat recept'), findsOneWidget);
          expect(find.text('Kasta importen'), findsOneWidget);
        },
      );

      Future<void> pumpWithSourceText(WidgetTester tester) async {
        final recipe = RecipeFactory.build(
          id: 'imported-recipe',
          title: 'Dålig titel',
          ingredients: const ['Mjöl'],
          instructions: const ['Blanda'],
        );
        recipe.core.sourceText = 'Pannkakor\n2 dl mjöl\nBlanda och stek.';
        await tester.pumpWidget(
          createLocalizedTestApp(
            child: SkrivSjalvReceptView(
              initialRecipe: recipe,
              isTemplate: true,
            ),
            wrapInScaffold: false,
          ),
        );
        await tester.pumpAndSettle();
      }

      testWidgets('an import without original text has no Original tab', (
        tester,
      ) async {
        await pumpBanner(tester);

        expect(find.byKey(const ValueKey('importReviewTabs')), findsNothing);
      });

      testWidgets(
        'the Original tab shows the text the recipe was read from, and Recept '
        'brings the form back',
        (tester) async {
          await pumpWithSourceText(tester);

          expect(
            find.byKey(const ValueKey('importReviewTabs')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('importReviewOriginal')),
            findsNothing,
          );

          await tester.tap(find.text('Original'));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('importReviewOriginal')),
            findsOneWidget,
          );
          expect(find.textContaining('2 dl mjöl'), findsOneWidget);
          expect(find.text('Kasta importen'), findsOneWidget);
          expect(find.byType(KeyboardSubmittableForm), findsNothing);

          await tester.tap(find.text('Recept'));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('importReviewOriginal')),
            findsNothing,
          );
          expect(find.textContaining('2 dl mjöl'), findsNothing);
          expect(find.byType(KeyboardSubmittableForm), findsOneWidget);
        },
      );

      testWidgets('Spara on the Original tab brings the form back', (
        tester,
      ) async {
        await pumpWithSourceText(tester);
        await tester.tap(find.text('Original'));
        await tester.pumpAndSettle();
        expect(find.byType(KeyboardSubmittableForm), findsNothing);

        await tester.tap(find.byKey(const ValueKey('test-skriv-sjalv-save')));
        await tester.pump();
        await tester.pump();

        expect(
          find.byKey(const ValueKey('importReviewOriginal')),
          findsNothing,
        );
        expect(find.byType(KeyboardSubmittableForm), findsOneWidget);
      });
    },
  );
}
