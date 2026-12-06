/// BUT-2550: the recipe page's allergen and diet badges show the shared
/// verdict, so a FREE the tagger gave on a partly read recipe is not shown as
/// free.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/widgets/tagging/allergen_status_badge.dart';
import 'package:butlery/widgets/tagging/dietary_status_badge.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/widget_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';

class _FakeCookSnapService extends Fake implements CookSnapService {
  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) =>
      Stream.value(const <CookSnap>[]);
}

void main() {
  late MockUnifiedRecipeService recipeService;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    recipeService = MockUnifiedRecipeService();
    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );
    final userService = MockUserService();
    when(() => userService.allergenPreferences).thenReturn(
      const UserAllergenPreferences(
        trackedAllergens: {'gluten'},
        trackedDietary: {'vegetarisk'},
      ),
    );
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
    TestServiceLocator.registerMock<CookSnapService>(_FakeCookSnapService());
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Future<void> pump(WidgetTester tester, {required double coverage}) async {
    final recipe =
        RecipeFactory.build(
          id: 'badges-1',
          title: 'Pannkakor',
          ingredients: ['3 dl mjöl', '6 dl mjölk', '3 ägg'],
          imageUrls: [],
        ).copyWith(
          tagResult: TagResult(
            tags: const {},
            allergenStatus: const {'gluten': TriState.free},
            dietaryStatus: const {'vegetarisk': TriState.free},
            coverage: coverage,
            generatedAt: DateTime(2026, 1, 1),
            generatorVersion: kTagGeneratorVersion,
          ),
        );
    recipeService.setRecipeState(recipes: [recipe], isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.lightTheme,
        home: RecipeDetailView(recipe: recipe),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  TriState? dietBadge(WidgetTester tester) => tester
      .widgetList<DietaryStatusBadge>(find.byType(DietaryStatusBadge))
      .where((b) => b.diet == 'vegetarisk')
      .map((b) => b.status)
      .singleOrNull;

  List<TriState> glutenBadges(WidgetTester tester) => tester
      .widgetList<AllergenStatusBadge>(find.byType(AllergenStatusBadge))
      .where((b) => b.allergen == 'gluten')
      .map((b) => b.status)
      .toList();

  testWidgets('a fully read recipe shows its free diet and allergen as free', (
    tester,
  ) async {
    await pump(tester, coverage: 1.0);

    expect(dietBadge(tester), TriState.free);
    expect(glutenBadges(tester), [TriState.free]);
  });

  testWidgets('a partly read recipe shows neither as free', (tester) async {
    await pump(tester, coverage: 0.5);

    expect(dietBadge(tester), TriState.unknown);
    expect(glutenBadges(tester), isNot(contains(TriState.free)));
  });
}
