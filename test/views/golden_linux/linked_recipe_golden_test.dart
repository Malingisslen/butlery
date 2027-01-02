/// BUT-681: the recipe behind an open link, and the page a dead link gets, on
/// a 360 dp phone. One's own recipe too: the "Förbättra" card and large text.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'package:butlery/services/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/recipe/linked_recipe.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/linked_recipe_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/linked_recipe_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/linked_recipe_answer.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../infrastructure/mocks/widget_mocks.dart';
import '../design_states/state_harness.dart';
import '../helpers/view_test_helpers.dart';
import 'linux_golden_helper.dart';

class _LinkedService extends Mock implements LinkedRecipeService {}

class _FakeCookSnapService extends Fake implements CookSnapService {
  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) =>
      Stream.value(const <CookSnap>[]);
}

const _testUserId = 'test-user-123';

void main() {
  late MockUnifiedRecipeService recipeService;
  late MockUserService userService;
  late MockSocialRecipeViewModel socialVm;
  late Recipe ownedRecipe;
  late _LinkedService linked;

  setUpAll(() async {
    await loadGoldenFonts();
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(RecipeFactory.build(id: 'fallback'));
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    TestServiceLocator.registerMock<AuthService>(
      MockFactory.createAuthService(isAuthenticated: true),
    );
    ownedRecipe = RecipeFactory.build(
      id: 'recipe-owned-1',
      title: 'Egna Pannkakor',
      createdBy: _testUserId,
    );
    linked = _LinkedService();
    TestServiceLocator.registerMock<LinkedRecipeService>(linked);

    recipeService = MockUnifiedRecipeService();
    recipeService.setRecipeState(
      recipes: [ownedRecipe],
      isInitialized: true,
    );
    when(
      () => recipeService.toggleFavorite(any(), any()),
    ).thenAnswer((_) async => true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);

    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );

    userService = MockUserService();
    when(
      () => userService.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    when(() => userService.addListener(any())).thenReturn(null);
    when(() => userService.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<UserService>(userService);

    socialVm = MockSocialRecipeViewModel();
    when(() => socialVm.initialize()).thenAnswer((_) async {});
    when(() => socialVm.refreshComments(any())).thenAnswer((_) async {});
    when(() => socialVm.topLevelComments).thenReturn(const <RecipeComment>[]);
    TestServiceLocator.registerMock<SocialRecipeViewModel>(socialVm);

    final offlineService = MockOfflineService();
    when(() => offlineService.isOnline).thenReturn(true);
    when(() => offlineService.addListener(any())).thenReturn(null);
    when(() => offlineService.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<OfflineService>(offlineService);

    TestServiceLocator.registerMock<CookSnapService>(_FakeCookSnapService());
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Future<void> shoot(
    WidgetTester tester,
    String file,
    Brightness mode, {
    double textScale = 1,
    double height = 800,
  }) async {
    setStateSurface(tester, size: Size(360, height));
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      stateApp(
        mode: mode,
        textScale: textScale,
        navigatorKey: navigator,
        home: const Scaffold(),
      ),
    );
    // Pushed, so the page has somewhere to go back to, as from a link.
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const LinkedRecipeView(code: linkedRecipeCode),
      ),
    );
    await tester.pumpAndSettle();
    await expectScreenGolden('goldens/$file.png');
  }

  void opens() => when(() => linked.open(linkedRecipeCode)).thenAnswer(
    (_) async => LinkedRecipe.fromAnswer(
      linkedRecipeAnswer({
        'photoUrl': null,
        'missingParts': ['Pizzadeg'],
      }),
    ),
  );

  // Compared where it was made, pumped everywhere with the smoke flag.
  final skip = !linuxGoldensCompareHere && !goldenSmokeRun;

  for (final mode in Brightness.values) {
    testWidgets('lank_recept_${mode.name}', (tester) async {
      opens();
      await shoot(tester, 'lank_recept_${mode.name}', mode);
    }, skip: skip);

    testWidgets('lank_borta_${mode.name}', (tester) async {
      when(() => linked.open(linkedRecipeCode)).thenAnswer(
        (_) async =>
            throw const LinkedRecipeException(LinkedRecipeFailure.gone),
      );
      await shoot(tester, 'lank_borta_${mode.name}', mode);
    }, skip: skip);
  }

  void opensOwn(Recipe recipe) => when(
    () => linked.open(linkedRecipeCode),
  ).thenAnswer((_) async => LinkedRecipe.own(recipe));

  for (final mode in Brightness.values) {
    testWidgets('recept_forbattra_${mode.name}', (tester) async {
      opensOwn(ownedRecipe);
      await shoot(tester, 'recept_forbattra_${mode.name}', mode);
      expect(find.text('Förbättra detta recept'), findsOneWidget);
    }, skip: skip);
  }

  testWidgets('recept_200_light', (tester) async {
    opensOwn(
      RecipeFactory.build(
        id: 'recipe-owned-2',
        title: 'Janssonsfrestelse',
        createdBy: _testUserId,
      ),
    );
    // Taller than a phone, so the tabs are in the picture.
    await shoot(
      tester,
      'recept_200_light',
      Brightness.light,
      textScale: 2,
      height: 1500,
    );
  }, skip: skip);

  testWidgets('lank_recept_200_light', (tester) async {
    opens();
    await shoot(
      tester,
      'lank_recept_200_light',
      Brightness.light,
      textScale: 2,
    );
  }, skip: skip);
}
