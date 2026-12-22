// BUT-2641: a save names the removed photos for the server to delete, so the
// editor takes "Ångra" away when a save starts.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/realtime/realtime_types.dart';
import 'package:butlery/services/realtime_sync_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/views/edit_recipe_view.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';
import 'package:butlery/widgets/image/universal_image_manager.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_image_removal.dart';

import '../infrastructure/di/test_service_locator.dart';
import '../infrastructure/factories/mock_factory.dart';
import '../infrastructure/factories/recipe_factory.dart';
import '../infrastructure/helpers/image_upload_service_from_get_it.dart';
import '../infrastructure/helpers/widget_test_app.dart';
import '../infrastructure/mocks/production_mocks.dart' as mocks;
import '../test_support/base_unit_test.dart';

class _MockRealtimeSyncService extends Mock implements RealtimeSyncService {}

const _me = 'test-user-123';
const _photo =
    'https://firebasestorage.googleapis.com/v0/b/'
    'butlery-prod.firebasestorage.app/o/users%2Ftest-user-123%2Fa.jpg';

Widget _editView(Recipe recipe) => EditRecipeView(recipe: recipe);

void main() {
  final l10n = AppLocalizationsSv();
  late mocks.MockPersonalRecipeOperations personal;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(RecipeFactory.build(id: 'fallback'));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestServiceLocator.initialize();
    TestServiceLocator.registerMock<AuthService>(
      MockFactory.createAuthService(isAuthenticated: true, userId: _me),
    );
    TestServiceLocator.registerMock<PermissionService>(
      MockFactory.createPermissionService(currentUserId: _me),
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

    personal = mocks.MockPersonalRecipeOperations();
    final recipes = TestServiceLocator.get<UnifiedRecipeService>();
    (recipes as mocks.MockUnifiedRecipeService).setRecipeState(
      isInitialized: true,
      personalOperations: personal,
    );

    final sync = _MockRealtimeSyncService();
    when(
      () => sync.conflictStream,
    ).thenAnswer((_) => const Stream<ConflictEvent>.empty());
    TestServiceLocator.registerMock<RealtimeSyncService>(sync);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<void> openEditorAndRemovePhoto(
    WidgetTester tester, {
    Widget Function(Recipe) view = _editView,
  }) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final recipe = RecipeFactory.build(
      id: 'own-recipe-1',
      createdBy: _me,
      imageUrls: const [_photo],
    );
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: view(recipe),
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(UniversalImageManager));
    unawaited(
      removeRecipeImageWithUndo(
        context,
        context.read<RecipeFormViewModel>(),
        0,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.commonUndo), findsOneWidget);
  }

  Finder save() => find.byKey(const ValueKey('recipe-form-save'));

  testWidgets('Ångra is gone while the save is under way', (tester) async {
    final pending = Completer<RecipeOperationResult>();
    when(
      () => personal.updateUnifiedRecipe(any()),
    ).thenAnswer((_) => pending.future);
    await openEditorAndRemovePhoto(tester);

    await tester.tap(save());
    // One frame: a snackbar that was only fading out would still be tappable.
    await tester.pump();

    expect(find.text(l10n.commonUndo), findsNothing);

    pending.complete(RecipeOperationResult.success());
    await tester.pumpAndSettle();
  });

  testWidgets('Ångra is gone while the Skriv själv view saves', (tester) async {
    final pending = Completer<RecipeOperationResult>();
    when(
      () => personal.updateUnifiedRecipe(any()),
    ).thenAnswer((_) => pending.future);
    await openEditorAndRemovePhoto(
      tester,
      view: (recipe) => SkrivSjalvReceptView(
        initialRecipe: recipe,
        navigateToDetailOnSave: false,
      ),
    );

    await tester.tap(save());
    await tester.pump();

    verify(() => personal.updateUnifiedRecipe(any())).called(1);
    expect(find.text(l10n.commonUndo), findsNothing);

    pending.complete(RecipeOperationResult.failure('offline'));
    await tester.pumpAndSettle();
  });

  testWidgets('after a failed save Ångra stays gone and Försök igen still '
      'names the removed photo', (tester) async {
    when(
      () => personal.updateUnifiedRecipe(any()),
    ).thenAnswer((_) async => RecipeOperationResult.failure('offline'));
    await openEditorAndRemovePhoto(tester);

    await tester.tap(save());
    await tester.pumpAndSettle();

    expect(find.text(l10n.commonUndo), findsNothing);
    expect(find.text(l10n.commonRetry), findsOneWidget);

    when(
      () => personal.updateUnifiedRecipe(any()),
    ).thenAnswer((_) async => RecipeOperationResult.success());
    await tester.tap(find.text(l10n.commonRetry));
    await tester.pumpAndSettle();

    final sent = verify(
      () => personal.updateUnifiedRecipe(captureAny()),
    ).captured.cast<Recipe>();
    expect(sent, hasLength(2));
    for (final recipe in sent) {
      expect(recipe.core.removedPhotoUrls, [_photo]);
      expect(recipe.core.imageUrls, isEmpty);
    }
  });
}
