// The one recipe form: "Fler uppgifter" folds Betyg, Källa and Taggar, a bad
// value in it is caught while it is folded, one save text, X closes.

import 'package:butlery/widgets/recipe/related_recipes_editor.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/views/edit_recipe_view.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';
import 'package:butlery/core/validators/form_validators.dart';
import 'package:butlery/views/recipe_form/recipe_form_page.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_form_collab_banners.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/field_finder.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../../test_support/base_unit_test.dart';
import '../../../infrastructure/helpers/image_upload_service_from_get_it.dart';

void main() {
  group('recipe form: Fler uppgifter', () {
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

    Future<void> pumpForm(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        createLocalizedTestApp(
          // A route below the form, so X has something to pop back to.
          child: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => child),
                ),
                child: const Text('open'),
              ),
            ),
          ),
          wrapInScaffold: false,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Widget newForm({Recipe? template}) => SkrivSjalvReceptView(
      initialRecipe: template,
      isTemplate: template != null,
    );

    Recipe own({
      double? rating,
      String? sourceUrl,
      List<String> tagIds = const [],
      String title = 'Pannkakor',
    }) => RecipeFactory.build(
      id: 'recipe-more-details',
      title: title,
      personalTagIds: tagIds,
      ingredients: const ['Mjöl'],
      instructions: const ['Blanda'],
      rating: rating,
      sourceUrl: sourceUrl,
      createdBy: 'test-user-123',
    );

    final rating = fieldLabelled('Betyg (0–5)');
    final source = fieldLabelled('Källa (URL)');
    final tagsTitle = find.text('Egna taggar');
    final moreRow = find.byKey(const ValueKey('recipe-form-more-details'));

    testWidgets('a new recipe hides Betyg, Källa and Taggar until Fler '
        'uppgifter is opened; Måltidstyp and Beskrivning stay open above', (
      tester,
    ) async {
      await pumpForm(tester, newForm());

      expect(moreRow, findsOneWidget);
      expect(rating, findsNothing);
      expect(source, findsNothing);
      expect(tagsTitle, findsNothing);
      expect(find.text('Måltidstyp'), findsWidgets);
      expect(find.text('Beskrivning (valfritt)'), findsOneWidget);

      await tester.ensureVisible(moreRow);
      await tester.tap(moreRow);
      await tester.pumpAndSettle();

      expect(rating, findsOneWidget);
      expect(source, findsOneWidget);
      expect(tagsTitle, findsOneWidget);
    });

    testWidgets('the section lies below Gör så här', (
      tester,
    ) async {
      await pumpForm(tester, newForm());

      double top(Finder f) => tester.getTopLeft(f.first).dy;
      expect(top(find.text('Gör så här')), lessThan(top(moreRow)));
      expect(
        top(find.text('Beskrivning (valfritt)')),
        lessThan(top(find.text('Gör så här'))),
      );
    });

    testWidgets('a recipe that already has a source opens the section by '
        'itself, and one the user closes stays closed', (tester) async {
      await pumpForm(
        tester,
        EditRecipeViewForTest.of(own(sourceUrl: 'https://ica.se/recept')),
      );

      expect(source, findsOneWidget);

      await tester.ensureVisible(moreRow);
      await tester.tap(moreRow);
      await tester.pumpAndSettle();
      expect(source, findsNothing);
      // Folded, the row still says what it holds.
      expect(find.text('ica.se'), findsOneWidget);

      await tester.enterText(
        fieldLabelled('Titel'),
        'Annat namn',
      );
      await tester.pumpAndSettle();
      expect(source, findsNothing);
    });

    testWidgets('the summary is on the row only while it is closed', (
      tester,
    ) async {
      await pumpForm(
        tester,
        EditRecipeViewForTest.of(own(sourceUrl: 'https://ica.se/recept')),
      );
      expect(find.text('ica.se'), findsNothing);

      await tester.ensureVisible(moreRow);
      await tester.tap(moreRow);
      await tester.pumpAndSettle();

      expect(find.text('ica.se'), findsOneWidget);
    });

    testWidgets('the related-recipes link keeps a field gap to Fler '
        'uppgifter', (tester) async {
      await pumpForm(tester, EditRecipeViewForTest.of(own()));

      expect(
        tester.getRect(moreRow).top -
            tester.getRect(find.byType(RelatedRecipesEditor)).bottom,
        AppDimensions.formBlockGap,
      );
    });

    testWidgets('Spara with a bad source while the section is closed opens '
        'it, shows the error and saves nothing', (tester) async {
      await pumpForm(tester, newForm());
      expect(source, findsNothing);

      final state = tester.state<RecipeFormPageState>(
        find.byType(RecipeFormPage),
      );
      state.sourceUrlController!.text = 'inte en url';

      final save = find.byKey(const ValueKey('recipe-form-save'));
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(source, findsOneWidget);
      final message = FormValidators.recipeSourceUrl()('inte en url')!;
      expect(find.text(message), findsOneWidget);
      expect(state.isSaving, isFalse);
    });

    testWidgets('one save text: Spara recept for a new recipe', (tester) async {
      await pumpForm(tester, newForm());
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('recipe-form-save')),
          matching: find.text('Spara recept'),
        ),
        findsOneWidget,
      );
      expect(find.text('Spara ändringar'), findsNothing);
    });

    testWidgets('X closes a new recipe at once', (tester) async {
      await pumpForm(tester, newForm());
      expect(find.byKey(const ValueKey('butleryTopBar.back')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('recipe-form-close')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('recipe-form-close')), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('an edit with nothing in Betyg, Källa or Taggar starts with '
        'Fler uppgifter closed', (tester) async {
      await pumpForm(tester, EditRecipeViewForTest.of(own()));

      expect(moreRow, findsOneWidget);
      expect(rating, findsNothing);
      expect(source, findsNothing);
    });

    testWidgets('a recipe with a rating of 0 opens the section, the value is '
        'one the user sees', (tester) async {
      await pumpForm(tester, EditRecipeViewForTest.of(own(rating: 0)));

      expect(rating, findsOneWidget);
    });

    testWidgets('a recipe with a rating opens the section', (tester) async {
      await pumpForm(tester, EditRecipeViewForTest.of(own(rating: 4)));

      expect(rating, findsOneWidget);
      expect(source, findsOneWidget);
    });

    testWidgets('a recipe with a tag opens the section', (tester) async {
      await pumpForm(
        tester,
        EditRecipeViewForTest.of(own(tagIds: const ['vardag'])),
      );

      expect(tagsTitle, findsOneWidget);
    });

    testWidgets('a recipe with a stored page text opens the section', (
      tester,
    ) async {
      final recipes = TestServiceLocator.get<UnifiedRecipeService>();
      when(
        () => recipes.readSourceText(any()),
      ).thenAnswer((_) async => 'Texten från sidan');

      await pumpForm(tester, EditRecipeViewForTest.of(own()));
      await tester.pumpAndSettle();

      expect(source, findsOneWidget);
    });

    testWidgets('Spara with a Betyg above 5 while the section is closed opens '
        'it, shows the error and saves nothing', (tester) async {
      await pumpForm(tester, newForm());
      expect(rating, findsNothing);

      final state = tester.state<RecipeFormPageState>(
        find.byType(RecipeFormPage),
      );
      state.ratingController!.text = '9';

      await tester.tap(find.byKey(const ValueKey('recipe-form-save')));
      await tester.pumpAndSettle();

      expect(rating, findsOneWidget);
      final message = FormValidators.rating()('9')!;
      expect(find.text(message), findsOneWidget);
      expect(state.isSaving, isFalse);
    });

    testWidgets('an edit with a bad source while the section is closed opens '
        'it and writes nothing; once the source is fixed Spara writes', (
      tester,
    ) async {
      final personal = mocks.MockPersonalRecipeOperations();
      when(
        () => personal.updateUnifiedRecipe(any()),
      ).thenAnswer((_) async => RecipeOperationResult.success());
      (TestServiceLocator.get<UnifiedRecipeService>()
              as mocks.MockUnifiedRecipeService)
          .setRecipeState(isInitialized: true, personalOperations: personal);

      await pumpForm(tester, EditRecipeViewForTest.of(own()));
      expect(source, findsNothing);

      final state = tester.state<RecipeFormPageState>(
        find.byType(RecipeFormPage),
      );
      state.sourceUrlController!.text = 'inte en url';
      final save = find.byKey(const ValueKey('recipe-form-save'));
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(source, findsOneWidget);
      verifyNever(() => personal.updateUnifiedRecipe(any()));

      await tester.enterText(source, '');
      await tester.enterText(fieldLabelled('Titel'), 'Nya pannkakor');
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      verify(() => personal.updateUnifiedRecipe(any())).called(1);
    });

    testWidgets('X on an edit with changes asks before leaving', (
      tester,
    ) async {
      await pumpForm(tester, EditRecipeViewForTest.of(own()));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('recipe-form-save')),
          matching: find.text('Spara recept'),
        ),
        findsOneWidget,
      );

      await tester.enterText(
        fieldLabelled('Titel'),
        'Ändrad titel',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recipe-form-close')));
      await tester.pumpAndSettle();

      expect(find.text('Lämna utan att spara'), findsOneWidget);
      await tester.tap(find.text('Fortsätt redigera'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recipe-form-close')), findsOneWidget);
    });
  });

  group('recipe form: collaboration is edit-only', () {
    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      production.ServiceLocator.initialize(DIContainer());
    });

    setUp(() async {
      await TestServiceLocator.initialize();
      SharedPreferences.setMockInitialValues({});
      TestServiceLocator.registerMock<SocialRecipeService>(
        MockFactory.createSocialRecipeService(),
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
      TestServiceLocator.unregister<CollaborativeStatusViewModel>();
    });

    tearDown(() async {
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    Future<void> open(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => child),
                ),
                child: const Text('open'),
              ),
            ),
          ),
          wrapInScaffold: false,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('a new recipe builds without the collaborative-status '
        'provider and shows no collaboration banner or badge', (tester) async {
      expect(
        TestServiceLocator.isRegistered<CollaborativeStatusViewModel>(),
        isFalse,
      );

      await open(tester, const SkrivSjalvReceptView());

      expect(find.byType(RecipeFormPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.byType(RecipeFormCollabBanners), findsNothing);
      expect(find.byType(RecipeFormCollabStatus), findsNothing);
    });

    testWidgets('an edit of a shared recipe shows the badge and does not '
        'say that others edit it too', (tester) async {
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
        _SharingSocialRecipeService(),
      );
      TestServiceLocator.registerFactory<CollaborativeStatusViewModel>(
        () => CollaborativeStatusViewModel(),
      );
      final shared = RecipeFactory.build(
        id: 'recipe-shared',
        title: 'Pannkakor',
        createdBy: 'test-user-123',
        personalTagIds: const [],
      );

      await open(tester, EditRecipeViewForTest.of(shared));

      expect(find.byType(RecipeFormCollabBanners), findsOneWidget);
      // BUT-2642: only the owner can write a recipe, so the banner that said
      // so was never true.
      expect(find.textContaining('tillsammans'), findsNothing);
      expect(find.text('Delat'), findsOneWidget);
    });
  });
}

/// A social service that answers "yes, this recipe is shared" for every recipe
/// the signed-in user owns.
class _SharingSocialRecipeService extends mocks.MockSocialRecipeService {
  @override
  Future<List<UserProfile>?> getOwnRecipeParticipants(
    String recipeId,
    String userId,
  ) async => const [];
}

/// The wrapper the app uses for an edit.
class EditRecipeViewForTest {
  static Widget of(Recipe recipe) => EditRecipeView(recipe: recipe);
}
