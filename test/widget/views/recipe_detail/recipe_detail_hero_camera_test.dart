/// The camera on the recipe page: the owner can add a photo straight from the
/// hero (or, with no photo yet, from the nutrition row) without opening the
/// editor. Pumps the real view over the production-locator bridge, as
/// `recipe_detail_public_copy_share_test.dart`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_hero_buttons.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/recipe/recipe_image_states.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/widget_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';

class _EmptyCookSnapService extends Fake implements CookSnapService {
  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) =>
      Stream.value(const <CookSnap>[]);
}

// The id MockFactory.createPermissionService() signs in.
const _me = 'test-user-123';

void main() {
  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(RecipeFactory.build(id: 'fallback'));
  });

  Future<void> registerServices(Recipe recipe) async {
    final recipeService = MockUnifiedRecipeService()
      ..setRecipeState(recipes: [recipe], isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);
    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );

    final userService = MockUserService();
    when(
      () => userService.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    when(() => userService.addListener(any())).thenReturn(null);
    when(() => userService.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<UserService>(userService);

    final socialVm = MockSocialRecipeViewModel();
    when(() => socialVm.initialize()).thenAnswer((_) async {});
    when(() => socialVm.refreshComments(any())).thenAnswer((_) async {});
    when(() => socialVm.topLevelComments).thenReturn(const <RecipeComment>[]);
    TestServiceLocator.registerMock<SocialRecipeViewModel>(socialVm);

    final offline = MockOfflineService();
    when(() => offline.isOnline).thenReturn(true);
    when(() => offline.addListener(any())).thenReturn(null);
    when(() => offline.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<OfflineService>(offline);

    TestServiceLocator.registerMock<CookSnapService>(_EmptyCookSnapService());
  }

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Future<AppLocalizations> pumpView(
    WidgetTester tester,
    Recipe recipe, {
    bool readOnly = false,
  }) async {
    await registerServices(recipe);
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: RecipeDetailView(recipe: recipe, readOnly: readOnly),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return AppLocalizations.of(tester.element(find.byType(RecipeDetailView)));
  }

  final heroCamera = find.byWidgetPredicate(
    (w) => w is RecipeHeroButton && w.icon == ButleryIcons.camera,
  );

  Recipe withPhoto({String? createdBy}) => RecipeFactory.build(
    id: 'recipe-camera-1',
    title: 'Pannkakor',
    createdBy: createdBy,
    imageUrls: ['https://example.com/hero.jpg'],
    ingredients: ['3 dl mjölk'],
    instructions: ['Vispa.'],
  );

  testWidgets('the owner gets a camera on the hero photo that is at least '
      '48 x 48 and opens the photo source sheet', (tester) async {
    final l10n = await pumpView(tester, withPhoto(createdBy: _me));

    expect(heroCamera, findsOneWidget);
    final hit = find.descendant(
      of: heroCamera,
      matching: find.byType(InkWell),
    );
    final size = tester.getSize(hit);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));

    expect(find.text(l10n.commonTakePhoto), findsNothing);
    await tester.tap(hit);
    await tester.pumpAndSettle();

    expect(find.text(l10n.commonTakePhoto), findsOneWidget);
  });

  testWidgets('a read-only viewer is not offered the hero camera', (
    tester,
  ) async {
    await pumpView(tester, withPhoto(createdBy: _me), readOnly: true);

    expect(find.byType(RecipeDetailView), findsOneWidget);
    expect(heroCamera, findsNothing);
  });

  testWidgets("someone else's recipe offers no hero camera", (tester) async {
    await pumpView(tester, withPhoto(createdBy: 'someone-else'));

    expect(find.byType(RecipeDetailView), findsOneWidget);
    expect(heroCamera, findsNothing);
  });

  testWidgets('with no photo the owner\'s camera next to the nutrition button '
      'opens the photo source sheet, not the editor', (tester) async {
    final recipe = RecipeFactory.build(
      id: 'recipe-camera-2',
      createdBy: _me,
      title: 'Pannkakor',
      imageUrls: const [],
      ingredients: ['3 dl mjölk'],
      instructions: ['Vispa.'],
    );
    final l10n = await pumpView(tester, recipe);

    final camera = find.byType(RecipeAddPhotoIconButton);
    expect(camera, findsOneWidget);
    await tester.ensureVisible(camera);
    await tester.tap(camera);
    await tester.pumpAndSettle();

    expect(find.text(l10n.commonTakePhoto), findsOneWidget);
  });
}
