/// Hushållet del 5a-ii through the real entry point: the week menu's
/// "Mallar och sparade menyer" button builds the own-weeks list from the
/// locator, and a tap on an own week opens the template preview for it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/own_upcoming_weeks_reader.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/common/chips/butlery_filter_chip.dart';
import 'package:butlery/widgets/menu/templates/week_template_actions.dart';
import 'package:butlery/widgets/menu/templates/week_template_preview_sheet.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

class _MockMenuViewModel extends Mock implements MenuViewModel {}

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockProfiles extends Mock implements OwnProfileReader {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _MockFlags extends Mock implements FeatureFlagService {}

class _OneWeekReader implements OwnUpcomingWeeksReader {
  _OneWeekReader(this.week);
  final WeeklyMenuPlan week;

  @override
  Future<List<WeeklyMenuPlan>> fetchOwnUpcomingWeeks({
    required String userId,
    required DateTime fromWeekStart,
    int limit = 12,
  }) async => [week];
}

UserProfile _adult() => UserProfile(
  uid: 'u',
  displayName: 'Anna',
  email: 'a@example.com',
  joinedAt: DateTime(2020),
  lastActiveAt: DateTime(2020),
  birthYear: 1985,
);

void main() {
  final ownWeek =
      WeeklyMenuPlan.empty(
        userId: 'u',
        date: DateTime(2026, 12, 21),
      ).copyWith(
        entries: [
          WeeklyMenuPlanEntry.create(
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'soup',
            recipeTitle: 'Linsgryta',
          ),
        ],
      );

  late _MockMenuViewModel menu;
  late WeeklyMenuPlanService service;
  late WeeklyMenuPlanViewModel calendar;
  late _MockFlags flags;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakeWeeklyMenuPlan());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    menu = _MockMenuViewModel();
    when(() => menu.refreshSavedMenus()).thenAnswer((_) async {});
    when(() => menu.savedMenus).thenReturn(const []);
    when(() => menu.getOwnMenuShares()).thenAnswer((_) async => const {});

    final repo = _MockRepo();
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    when(() => repo.save(any())).thenAnswer((_) async {});
    final users = _MockUserService();
    when(() => users.currentUserProfile).thenReturn(_adult());
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((_) async => null);
    service = WeeklyMenuPlanService(repository: repo, userService: users);

    final recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);

    final profiles = _MockProfiles();
    when(() => profiles.currentUserProfile).thenReturn(_adult());

    flags = _MockFlags();
    when(() => flags.isEnabled(any())).thenReturn(false);
    when(
      () => flags.isEnabled(FeatureFlags.enableHouseholdWeek),
    ).thenReturn(true);

    TestServiceLocator.registerSingleton<FeatureFlagService>(flags);
    TestServiceLocator.registerSingleton<OwnProfileReader>(profiles);
    TestServiceLocator.registerSingleton<OwnUpcomingWeeksReader>(
      _OneWeekReader(ownWeek),
    );
    TestServiceLocator.registerSingleton<HouseholdWeekScope>(
      HouseholdWeekScope(enabled: () => true, resolve: (_) async => 'hh-1'),
    );
    TestServiceLocator.registerSingleton<WeeklyMenuPlanService>(service);
    TestServiceLocator.registerSingleton<UnifiedRecipeService>(recipes);

    calendar = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
    );
  });

  tearDown(() {
    calendar.dispose();
    service.onDispose();
  });

  Widget host() => MaterialApp(
    theme: AppTheme.lightTheme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('sv'),
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showTemplatesAndSavedMenus(
            context,
            viewModel: menu,
            calendar: calendar,
          ),
          child: const Text('Öppna'),
        ),
      ),
    ),
  );

  testWidgets('an own week listed in the sheet opens the template preview '
      'named after its week, with its dishes', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Öppna'));
    await tester.pumpAndSettle();

    expect(find.text('DINA EGNA VECKOR'), findsOneWidget);
    await tester.tap(find.text('Vecka 52'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    final sheet = find.byType(WeekTemplatePreviewSheet);
    expect(sheet, findsOneWidget);
    // The week chips also read "Vecka 52", so look for the name outside them.
    final named = find.descendant(
      of: sheet,
      matching: find.byWidgetPredicate(
        (w) =>
            w is Text &&
            w.data == 'Vecka 52' &&
            !tester.any(
              find.ancestor(
                of: find.byWidget(w),
                matching: find.byType(ButleryFilterChip),
              ),
            ),
      ),
    );
    expect(named, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.textContaining('Linsgryta')),
      findsWidgets,
    );
  });

  testWidgets('without the household week the sheet offers no own weeks', (
    tester,
  ) async {
    when(
      () => flags.isEnabled(FeatureFlags.enableHouseholdWeek),
    ).thenReturn(false);
    await tester.pumpWidget(host());
    await tester.tap(find.text('Öppna'));
    await tester.pumpAndSettle();

    expect(find.text('DINA EGNA VECKOR'), findsNothing);
    expect(find.text('Vecka 52'), findsNothing);
  });
}
