/// An imported recipe opens as a review: where it came from, what to check,
/// and a way to throw the import away.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/parsing/feedback/import_correction_snapshot.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/views/recipe_form/recipe_form_mode.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';
import 'package:butlery/widgets/import/youtube_logo_link.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../test_support/base_unit_test.dart';
import '../../infrastructure/helpers/image_upload_service_from_get_it.dart';

class _MockImportManager extends Mock implements ImportManager {}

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

      for (final could in [true, false]) {
        testWidgets('a page AI could ${could ? '' : 'not '}have read has '
            '${could ? 'a' : 'no'} "Läs med AI" on its review', (tester) async {
          final manager = _MockImportManager();
          when(
            () => manager.autoImport(
              any(),
              onProgress: any(named: 'onProgress'),
            ),
          ).thenAnswer(
            (_) async => ImportManagerResult.success(
              RecipeFactory.build(id: 'imported-recipe'),
              metadata: {if (could) 'aiCouldRead': true},
            ),
          );
          final job = BackgroundImport(
            createViewModel: () => SmartImportViewModel(importManager: manager),
          );
          addTearDown(job.dispose);
          TestServiceLocator.registerMock<BackgroundImport>(job);
          job.viewModel.updateInput('https://blogg.example/soppa');
          await tester.runAsync(job.start);
          job.take();

          await pumpBanner(tester);

          expect(find.text('Granska importerat recept'), findsOneWidget);
          expect(
            find.text('Läs med AI'),
            could ? findsOneWidget : findsNothing,
          );
        });
      }

      /// A review AI could have read, which then reads it as [byAi]. Gives the
      /// pages opened from it.
      Future<List<RouteSettings>> pumpReadableReview(
        WidgetTester tester,
        Recipe byAi,
      ) async {
        final opened = <RouteSettings>[];
        final profiles = TestServiceLocator.get<UserService>();
        when(
          () => profiles.allergenPreferences,
        ).thenReturn(UserAllergenPreferences.defaults);
        final answers = [
          ImportManagerResult.success(
            RecipeFactory.build(id: 'imported-recipe'),
            metadata: const {'aiCouldRead': true},
          ),
          ImportManagerResult.success(
            byAi,
            metadata: const {'successfulTier': 'PageLines'},
          ),
        ];
        final manager = _MockImportManager();
        when(
          () => manager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => answers.removeAt(0));
        final job = BackgroundImport(
          createViewModel: () =>
              SmartImportViewModel(importManager: manager)
                ..grantAiConsentOverride = () async => true,
        );
        addTearDown(job.dispose);
        TestServiceLocator.registerMock<BackgroundImport>(job);
        job.viewModel.updateInput('https://blogg.example/soppa');
        await tester.runAsync(job.start);
        job.take();

        await tester.pumpWidget(
          createLocalizedTestApp(
            child: SkrivSjalvReceptView(
              initialRecipe: RecipeFactory.build(id: 'imported-recipe'),
              isTemplate: true,
            ),
            wrapInScaffold: false,
            onGenerateRoute: (settings) {
              opened.add(settings);
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => const Scaffold(body: Text('ny granskning')),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        return opened;
      }

      Future<void> pressReadWithAi(WidgetTester tester) async {
        await tester.ensureVisible(find.text('Läs med AI'));
        await tester.tap(find.text('Läs med AI'));
        await tester.pumpAndSettle();
        expect(find.text('Vill du att AI läser texten?'), findsOneWidget);
      }

      final ownEditsGo = find.textContaining('dina ändringar inte med');

      testWidgets('a yes to "Läs med AI" opens the recipe AI read in place of '
          'the one under review', (tester) async {
        final byAi = RecipeFactory.build(id: 'read-by-ai', title: 'AI-soppa');
        final opened = await pumpReadableReview(tester, byAi);

        await pressReadWithAi(tester);
        expect(ownEditsGo, findsNothing);
        await tester.tap(find.text('Ja, läs texten'));
        await tester.pumpAndSettle();

        expect(opened.single.name, Routes.manualEntry);
        expect(
          (opened.single.arguments! as Map<String, Object?>)['initialRecipe'],
          same(byAi),
        );
        expect(find.text('ny granskning'), findsOneWidget);
        expect(find.byType(SkrivSjalvReceptView), findsNothing);
      });

      testWidgets('"Läs med AI" says that own edits go, and a no keeps them', (
        tester,
      ) async {
        final opened = await pumpReadableReview(
          tester,
          RecipeFactory.build(id: 'read-by-ai'),
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Test Recipe'),
          'Min egen soppa',
        );
        await tester.pumpAndSettle();

        await pressReadWithAi(tester);
        expect(ownEditsGo, findsOneWidget);
        await tester.tap(find.text('Nej tack'));
        await tester.pumpAndSettle();

        expect(opened, isEmpty);
        expect(find.text('Min egen soppa'), findsOneWidget);
      });

      // A YouTube import keeps no snapshot, since the text may not be stored.
      testWidgets('a recipe read from a YouTube video is reviewed too, with '
          'YouTube named as its source', (tester) async {
        Future<void> open(Recipe recipe) async {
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
        }

        final recipe = RecipeFactory.build(
          id: 'from-video',
          title: 'Pannkakor',
          ingredients: const ['3 ägg'],
          instructions: const ['Stek'],
        ).copyWith(sourceUrl: 'https://youtu.be/dQw4w9WgXcQ', createdBy: '');
        await open(recipe);

        expect(find.text('Granska importerat recept'), findsOneWidget);
        expect(find.byType(YouTubeLogoLink), findsOneWidget);

        await open(
          RecipeFactory.build(
            id: 'from-page',
            title: 'Pannkakor',
            ingredients: const ['3 ägg'],
            instructions: const ['Stek'],
          ).copyWith(sourceUrl: 'https://www.ica.se/x/', createdBy: ''),
        );
        expect(find.byType(YouTubeLogoLink), findsNothing);
      });

      testWidgets('Kasta importen leaves the form without saving', (
        tester,
      ) async {
        await pumpBanner(tester);

        await tester.ensureVisible(find.text('Kasta importen'));
        await tester.tap(find.text('Kasta importen'));
        await tester.pumpAndSettle();

        expect(find.text('Granska importerat recept'), findsNothing);
      });

      testWidgets('Kasta importen tells the screen behind it', (tester) async {
        Object? left;
        await tester.pumpWidget(
          createLocalizedTestApp(
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    left = await Navigator.of(context).push<Object?>(
                      MaterialPageRoute(
                        builder: (_) => SkrivSjalvReceptView(
                          initialRecipe: RecipeFactory.build(
                            id: 'imported-recipe',
                            title: 'Dålig titel',
                          ),
                          isTemplate: true,
                        ),
                      ),
                    ),
                child: const Text('öppna'),
              ),
            ),
            wrapInScaffold: false,
          ),
        );
        await tester.tap(find.text('öppna'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Kasta importen'));
        await tester.tap(find.text('Kasta importen'));
        await tester.pumpAndSettle();

        expect(left, RecipeFormExit.discarded);
      });

      testWidgets('an import with no source text shows no tabs', (
        tester,
      ) async {
        await pumpBanner(tester);

        expect(find.byKey(const ValueKey('importReviewTabs')), findsNothing);
      });

      testWidgets('with source text the Original tab swaps the form for it', (
        tester,
      ) async {
        await tester.pumpWidget(
          createLocalizedTestApp(
            child: SkrivSjalvReceptView(
              initialRecipe: RecipeFactory.build(
                id: 'imported-recipe',
                title: 'Dålig titel',
                ingredients: const ['Mjöl'],
                instructions: const ['Blanda'],
              ).copyWith(sourceText: 'Pannkakor\n2 dl mjöl'),
              isTemplate: true,
            ),
            wrapInScaffold: false,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Original'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('importOriginalText')),
          findsOneWidget,
        );
        expect(find.byType(ButleryDropdown<String>), findsNothing);

        await tester.tap(find.text('Recept'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('importOriginalText')), findsNothing);
        expect(find.byType(ButleryDropdown<String>), findsOneWidget);
      });

      testWidgets('Spara on the Original tab brings the form back first', (
        tester,
      ) async {
        await tester.pumpWidget(
          createLocalizedTestApp(
            child: SkrivSjalvReceptView(
              initialRecipe: RecipeFactory.build(
                id: 'imported-recipe',
                title: 'Dålig titel',
                ingredients: const ['Mjöl'],
                instructions: const ['Blanda'],
              ).copyWith(sourceText: 'Pannkakor\n2 dl mjöl'),
              isTemplate: true,
            ),
            wrapInScaffold: false,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Original'));
        await tester.pumpAndSettle();
        expect(find.byType(ButleryDropdown<String>), findsNothing);

        await tester.tap(find.byKey(const ValueKey('recipe-form-save')));
        await tester.pump();
        await tester.pump();

        expect(find.byKey(const ValueKey('importOriginalText')), findsNothing);
        expect(find.byType(ButleryDropdown<String>), findsOneWidget);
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
    },
  );
}
