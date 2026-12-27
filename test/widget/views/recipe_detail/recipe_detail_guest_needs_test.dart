// V-257: a recipe opened from a party warns for the guests' needs on the
// recipe page, and hands them on to cooking mode.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/router/recipe_detail_route_args.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail/handlers/cooked_finish_flow.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';
import 'package:butlery/widgets/menu/calendar/week_recipe_route.dart';
import 'package:butlery/widgets/menu/party/guest_needs_notice.dart';
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/fakes/fake_week_view_model.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/widget_mocks.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/week_wish_fixtures.dart';
import '../../../views/helpers/view_test_helpers.dart';

class _MockFlags extends Mock implements FeatureFlagService {}

class _FakeCookSnapService extends Fake implements CookSnapService {
  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) =>
      Stream.value(const <CookSnap>[]);
}

final _broken = find.byKey(GuestNeedsNotice.brokenKey);
final _unchecked = find.byKey(GuestNeedsNotice.uncheckedKey);

void main() {
  late _MockFlags flags;
  RouteSettings? pushed;

  setUpAll(() => production.ServiceLocator.initialize(DIContainer()));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ViewTestHelpers.setupViewTestEnvironment();
    pushed = null;
    flags = _MockFlags();
    when(() => flags.isEnabled(any())).thenReturn(false);
    when(
      () => flags.isEnabled(FeatureFlags.enablePartyDinner),
    ).thenReturn(true);
    TestServiceLocator.registerMock<FeatureFlagService>(flags);
    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );
    final user = MockUserService();
    // The guests' needs are the party's, so neither what the reader tracks
    // nor their choice to hide allergens on recipe pages may silence them.
    when(() => user.allergenPreferences).thenReturn(
      const UserAllergenPreferences(
        trackedAllergens: {'nötter'},
        trackedDietary: {},
        showOnDetail: false,
      ),
    );
    when(() => user.addListener(any())).thenReturn(null);
    when(() => user.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<UserService>(user);
    final social = MockSocialRecipeViewModel();
    when(() => social.initialize()).thenAnswer((_) async {});
    when(() => social.refreshComments(any())).thenAnswer((_) async {});
    when(() => social.topLevelComments).thenReturn(const <RecipeComment>[]);
    TestServiceLocator.registerMock<SocialRecipeViewModel>(social);
    final offline = MockOfflineService();
    when(() => offline.isOnline).thenReturn(false);
    when(() => offline.addListener(any())).thenReturn(null);
    when(() => offline.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<OfflineService>(offline);
    TestServiceLocator.registerMock<CookSnapService>(_FakeCookSnapService());
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Future<void> pumpHome(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(420, 2400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: home,
        onGenerateRoute: (settings) {
          pushed = settings;
          return MaterialPageRoute<Object?>(
            settings: settings,
            builder: (_) => const Text('nästa'),
          );
        },
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// The page the router builds for [entry] of [week]'s plan.
  Future<void> open(
    WidgetTester tester,
    Recipe recipe,
    FakeWeekViewModel week,
    WeeklyMenuPlanEntry entry, {
    Size size = const Size(420, 2400),
  }) async {
    addTearDown(week.dispose);
    final service = MockUnifiedRecipeService();
    service.setRecipeState(recipes: [recipe], isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(service);
    await pumpHome(
      tester,
      RecipeDetailView.fromRouteArgs(
        decodeRecipeDetailRouteArgs(
          WeekRecipeRoute.args(
            recipe,
            entry: entry,
            week: WeekDishLink(week: week, entryId: entry.id),
          ),
        ),
      ),
      size: size,
    );
  }

  Future<FakeWeekViewModel> openFrom(
    WidgetTester tester,
    Recipe recipe,
    WeeklyMenuPlan plan,
    String entryId, {
    Size size = const Size(420, 2400),
  }) async {
    final week = FakeWeekViewModel.of(plan);
    await open(
      tester,
      recipe,
      week,
      plan.entries.firstWhere((e) => e.id == entryId),
      size: size,
    );
    return week;
  }

  for (final (id, plan) in [
    ('e-main', saturdayParty(needs: nutFree, main: 'nut')),
    ('e-dessert', saturdayParty(needs: nutFree, dessert: 'nut')),
  ]) {
    testWidgets('$id with nuts at a nut-free party says so', (tester) async {
      await openFrom(tester, nutDish, plan, id);

      expect(
        find.text('Passar inte bjudningen. Innehåller nötter'),
        findsOneWidget,
      );
      expect(_unchecked, findsNothing);
      expect(find.byType(RecipeAllergenRow), findsOneWidget);
    });
  }

  testWidgets('a diet the dish breaks is told in foods', (tester) async {
    await openFrom(
      tester,
      wishRecipe('meat', vegetarian: TriState.contains),
      saturdayParty(needs: {'vegetarisk'}, main: 'meat'),
      'e-main',
    );

    expect(
      find.text('Passar inte bjudningen. Innehåller kött eller fisk'),
      findsOneWidget,
    );
  });

  for (final (name, recipe) in [
    ('whose nuts nobody has read', unknownDish),
    ('the app has not read at all', wishRecipe('raw', tagged: false)),
  ]) {
    testWidgets('a dish $name is not checked, never "nötfri"', (tester) async {
      await openFrom(
        tester,
        recipe,
        saturdayParty(needs: nutFree, main: recipe.id),
        'e-main',
      );

      expect(
        find.text('Ej kontrollerat för bjudningen: nötter'),
        findsOneWidget,
      );
      expect(find.textContaining('nötfri'), findsNothing);
      expect(_broken, findsNothing);
    });
  }

  testWidgets('a dish known to be right for the guests says nothing', (
    tester,
  ) async {
    await openFrom(
      tester,
      safeDish,
      saturdayParty(needs: nutFree, main: 'safe'),
      'e-main',
    );

    expect(_broken, findsNothing);
    expect(_unchecked, findsNothing);
  });

  testWidgets('a week that could not be read leaves the dish not checked', (
    tester,
  ) async {
    final week = FakeWeekViewModel.of(saturdayParty(needs: nutFree))
      ..changePlan(null);
    await open(tester, safeDish, week, partyDish('e-main', DayOfWeek.sat));

    expect(
      find.text(
        'Veckan gick inte att läsa. Är rätten till en bjudning är den inte '
        'kontrollerad för gästerna.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a week that stops answering under the page keeps the warning', (
    tester,
  ) async {
    final week = await openFrom(
      tester,
      nutDish,
      saturdayParty(needs: nutFree, main: 'nut'),
      'e-main',
    );

    week.changePlan(null);
    await tester.pump();

    expect(_broken, findsOneWidget);
  });

  testWidgets('a pushed page follows what the food must be', (tester) async {
    final week = await openFrom(
      tester,
      nutDish,
      saturdayParty(main: 'nut'),
      'e-main',
    );
    await tester.pump();
    expect(_broken, findsNothing);

    week.changePlan(saturdayParty(needs: nutFree, main: 'nut'));
    await tester.pump();

    expect(_broken, findsOneWidget);
  });

  testWidgets('with the switch off the page and cooking mode are as before', (
    tester,
  ) async {
    when(() => flags.isEnabled(any())).thenReturn(false);
    await openFrom(
      tester,
      nutDish,
      saturdayParty(needs: nutFree, main: 'nut'),
      'e-main',
    );
    expect(_broken, findsNothing);
    expect(_unchecked, findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('test-recipe-detail-start-cooking')),
    );
    await tester.pumpAndSettle();
    expect(pushed!.arguments! as Map, isNot(contains('guestNeeds')));
  });

  testWidgets('"Börja laga" takes the needs into cooking mode', (tester) async {
    await openFrom(
      tester,
      nutDish,
      saturdayParty(needs: nutFree, main: 'nut'),
      'e-main',
    );

    await tester.tap(
      find.byKey(const ValueKey('test-recipe-detail-start-cooking')),
    );
    await tester.pumpAndSettle();

    expect(pushed!.name, Routes.cookingMode);
    expect(
      (pushed!.arguments! as Map)['guestNeeds'],
      const GuestNeeds(nutFree),
    );
  });

  testWidgets('cooked straight from Hem the needs go along', (tester) async {
    await pumpHome(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => CookedFinishFlow.cook(
            context,
            nutDish,
            guestNeeds: const GuestNeeds(nutFree),
          ),
          child: const Text('laga'),
        ),
      ),
    );
    await tester.tap(find.text('laga'));
    await tester.pumpAndSettle();

    expect(pushed!.name, Routes.cookingMode);
    expect(
      (pushed!.arguments! as Map)['guestNeeds'],
      const GuestNeeds(nutFree),
    );

    // A recipe without steps goes on to its page, which still warns.
    Navigator.of(tester.element(find.text('nästa'))).pop('annat');
    await tester.pumpAndSettle();
    expect(pushed!.name, Routes.recipeDetail);
    expect(
      decodeRecipeDetailRouteArgs(pushed!.arguments).guestNeeds,
      const GuestNeeds(nutFree),
    );
  });

  testWidgets('a wide page shows it too', (tester) async {
    await openFrom(
      tester,
      nutDish,
      saturdayParty(needs: nutFree, main: 'nut'),
      'e-main',
      size: const Size(1400, 1400),
    );

    expect(_broken, findsOneWidget);
  });
}
