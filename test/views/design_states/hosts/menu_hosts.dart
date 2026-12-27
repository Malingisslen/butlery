/// P8-U01 hosts: the week menu (four rows) and week generation (three).
///
/// Both are VeckomenyView (lib/views/veckomeny_view.dart): its Kalender tab
/// is the week menu, its Lista tab with the prompt and Generera is week
/// generation. The view is pumped whole, with the real MenuViewModel and
/// WeeklyMenuPlanViewModel over mocked services. The empty week's BEVIS,
/// calendar_cells.dart, is the calendar's empty slots inside the same view.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/veckomeny_view.dart';

import '../../../helpers/fake_menu_wish_profile.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../state_host.dart';

class _MockPlanService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();

  // BUT-2215: the week menu listens from its constructor.
  @override
  Stream<String?> get weekWrites => const Stream.empty();

  @override
  Stream<LateWeekConflict> get lateConflicts => const Stream.empty();
}

class _MockMenuService extends Mock implements MenuService {}

class _MockPersistence extends Mock implements PersistenceService {}

class _MockListGenerator extends Mock implements MenuShoppingListGenerator {
  // The cart's mark asks for it on every build.
  @override
  bool weekHasList(DateTime week, {bool ownWeek = false}) => false;
}

class _MockAnalytics extends Mock implements AnalyticsService {}

const _me = 'test-user-123';

List<Recipe> _library() => [
  RecipeFactory.build(id: 'r1', title: 'Linsgryta med kokos'),
  RecipeFactory.build(id: 'r2', title: 'Ugnsbakad lax med dill'),
  RecipeFactory.build(id: 'r3', title: 'Krämig svamppasta'),
];

WeeklyMenuPlan _week({required bool filled}) {
  final plan = WeeklyMenuPlan.empty(userId: _me, date: clock.now());
  if (!filled) return plan;
  return plan.copyWith(
    entries: [
      for (final (day, id, title) in [
        (DayOfWeek.mon, 'r1', 'Linsgryta med kokos'),
        (DayOfWeek.tue, 'r2', 'Ugnsbakad lax med dill'),
        (DayOfWeek.thu, 'r3', 'Krämig svamppasta'),
      ])
        WeeklyMenuPlanEntry.create(
          day: day,
          slot: MealSlot.middag,
          recipeId: id,
          recipeTitle: title,
        ),
    ],
  );
}

/// Monday, Tuesday and Thursday keep the dishes of [_week], so the dish the
/// detail pane offers on Thursday is the same in both.
WeeklyMenuPlan _fullWeek() {
  const dishes = [
    ('r1', 'Linsgryta med kokos'),
    ('r2', 'Ugnsbakad lax med dill'),
    ('r1', 'Linsgryta med kokos'),
    ('r3', 'Krämig svamppasta'),
    ('r2', 'Ugnsbakad lax med dill'),
    ('r1', 'Linsgryta med kokos'),
    ('r3', 'Krämig svamppasta'),
  ];
  return _week(filled: false).copyWith(
    entries: [
      for (final day in DayOfWeek.values)
        WeeklyMenuPlanEntry.create(
          day: day,
          slot: MealSlot.middag,
          recipeId: dishes[day.index].$1,
          recipeTitle: dishes[day.index].$2,
        ),
    ],
  );
}

/// The week menu in [mode] ('kalender' or 'lista'), reading [week].
///
/// With [libraryLoading] the recipe library has not finished loading, so a
/// generation that starts waits for it (MenuGenerator
/// .ensureRecipeServiceInitialized) and the view stays in its planning
/// state.
Widget _veckomeny(
  String mode, {
  Future<WeeklyMenuPlanRead> Function()? week,
  bool libraryLoading = false,
  bool teen = false,
}) {
  final recipes = MockUnifiedRecipeService()
    ..setRecipeState(recipes: _library(), isInitialized: !libraryLoading);
  when(recipes.initialize).thenAnswer((_) => Completer<void>().future);
  TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
  final plans = _MockPlanService();
  when(() => plans.readWeek(any())).thenAnswer(
    (_) =>
        week?.call() ??
        Future.value(
          WeeklyMenuPlanRead(plan: _week(filled: true), readFailed: false),
        ),
  );
  when(() => plans.overflowTrayOwnerId).thenReturn(_me);
  TestServiceLocator.registerMock<WeeklyMenuPlanService>(plans);
  TestServiceLocator.registerFactory<WeeklyMenuPlanViewModel>(
    () => WeeklyMenuPlanViewModel(
      service: plans,
      recipeService: recipes,
      shoppingListGenerator: _MockListGenerator(),
    ),
  );
  final menus = _MockMenuService();
  when(
    () => menus.generateMenuFromPrompt(
      any(),
      any(),
      recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
      scoringContext: any(named: 'scoringContext'),
      scope: any(named: 'scope'),
    ),
  ).thenAnswer((_) async => const {});
  when(
    () => menus.parsePrompt(any(), scope: any(named: 'scope')),
  ).thenAnswer((_) async => null);
  TestServiceLocator.registerMock<MenuService>(menus);
  final analytics = _MockAnalytics();
  when(
    () => analytics.logMenuGenerationStarted(
      promptLength: any(named: 'promptLength'),
    ),
  ).thenAnswer((_) async {});
  TestServiceLocator.registerMock<AnalyticsService>(analytics);
  final persistence = _MockPersistence();
  when(persistence.getVeckomenyViewMode).thenAnswer((_) async => mode);
  when(
    () => persistence.setVeckomenyViewMode(any()),
  ).thenAnswer((_) async {});
  TestServiceLocator.registerMock<PersistenceService>(persistence);
  final wishes = FakeMenuWishProfile();
  if (teen) {
    wishes.profile = wishes.profile.copyWith(isMinor: true);
  }
  TestServiceLocator.registerMock<OwnProfileReader>(wishes);
  TestServiceLocator.registerMock<OwnProfileEditor>(wishes);
  return const VeckomenyView();
}

/// Types a week description, the way generation starts.
Future<void> _describeWeek(WidgetTester tester, HostContext ctx) async {
  await tester.pump(const Duration(milliseconds: 50));
  await tester.enterText(
    find.byType(TextField).first,
    'Vegetariskt i veckan, snabba middagar',
  );
  // Writing opens the wish box; its button scales in with the floating slot.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// A partly filled week: "Fyll i resten av veckan" beside the cart and the
/// ready-made wishes in a row that scrolls. A key-screen host only, so it
/// has no row in the state fixture.
final veckomenyPartialHost = StateHost(
  build: (ctx) async => _veckomeny('kalender'),
);

/// A full week where three dishes replaced others with "Byt rätt" (lunch,
/// middag and Övrigt) beside dishes that did not, so the calendar's swap mark
/// can be seen. A key-screen host only, so it has no row in the state fixture.
final veckomenySwappedHost = StateHost(
  build: (ctx) async => _veckomeny(
    'kalender',
    week: () async => WeeklyMenuPlanRead(
      plan: _week(filled: false).copyWith(
        entries: [
          _swapped(DayOfWeek.mon, MealSlot.middag, 'r1', 'Linsgryta med kokos'),
          _entry(DayOfWeek.mon, MealSlot.lunch, 'r3', 'Krämig svamppasta'),
          _entry(
            DayOfWeek.tue,
            MealSlot.middag,
            'r2',
            'Ugnsbakad lax med dill',
          ),
          _swapped(DayOfWeek.wed, MealSlot.lunch, 'r3', 'Krämig svamppasta'),
          _entry(DayOfWeek.thu, MealSlot.middag, 'r3', 'Krämig svamppasta'),
          _swapped(
            DayOfWeek.fri,
            MealSlot.ovrigt,
            'r2',
            'Ugnsbakad lax med dill',
          ),
          _entry(DayOfWeek.sat, MealSlot.middag, 'r1', 'Linsgryta med kokos'),
        ],
      ),
      readFailed: false,
    ),
  ),
);

WeeklyMenuPlanEntry _entry(
  DayOfWeek day,
  MealSlot slot,
  String id,
  String title,
) => WeeklyMenuPlanEntry.create(
  day: day,
  slot: slot,
  recipeId: id,
  recipeTitle: title,
);

/// [_entry] that replaced a dish outside the library, so the stored name is
/// the one the mark reads.
WeeklyMenuPlanEntry _swapped(
  DayOfWeek day,
  MealSlot slot,
  String id,
  String title,
) => WeeklyMenuPlanEntry(
  id: 'swapped-${day.name}-${slot.name}',
  day: day,
  slot: slot,
  recipeId: id,
  recipeTitle: title,
  previousRecipeId: 'gone-${day.name}',
  previousRecipeTitle: 'Fiskgratäng',
);

/// A household week read by an account that cannot edit it: the real view,
/// the week a household's (so the top line says only adults change it), the
/// Kalender/Lista toggle on and nothing that writes.
StateHost veckomenyTeenHost(String mode) => StateHost(
  build: (ctx) async => _veckomeny(
    mode,
    teen: true,
    week: () async {
      final plan = _fullWeek();
      return WeeklyMenuPlanRead(
        plan: WeeklyMenuPlan(
          id: plan.id,
          userId: plan.userId,
          weekStartDate: plan.weekStartDate,
          entries: plan.entries,
          createdAt: plan.createdAt,
          updatedAt: plan.updatedAt,
          householdId: 'hh1',
        ),
        readFailed: false,
      );
    },
  ),
);

final menuHosts = <String, StateHost>{
  // A full week: the cart stands alone and "Börja planera om" is under it.
  'veckomeny::DEFAULT': StateHost(
    build: (ctx) async => _veckomeny(
      'kalender',
      week: () async =>
          WeeklyMenuPlanRead(plan: _fullWeek(), readFailed: false),
    ),
  ),
  'veckomeny::EMPTY': StateHost(
    build: (ctx) async => _veckomeny(
      'kalender',
      week: () async =>
          WeeklyMenuPlanRead(plan: _week(filled: false), readFailed: false),
    ),
  ),
  'veckomeny::LOADING': StateHost(
    build: (ctx) async => _veckomeny(
      'kalender',
      week: () => Completer<WeeklyMenuPlanRead>().future,
    ),
  ),
  'veckomeny::OFFLINE': StateHost(
    online: false,
    build: (ctx) async => _veckomeny('kalender'),
  ),
  'veckogenerering::DEFAULT': StateHost(
    build: (ctx) async => _veckomeny('lista'),
    reach: _describeWeek,
  ),
  'veckogenerering::LOADING': StateHost(
    build: (ctx) async => _veckomeny('lista', libraryLoading: true),
    reach: (tester, ctx) async {
      await _describeWeek(tester, ctx);
      final generate = find.byKey(
        const ValueKey('test-veckomeny-wish-generate'),
      );
      await tester.ensureVisible(generate);
      await tester.tap(
        find.descendant(of: generate, matching: find.byType(InkWell)).first,
      );
      // The week is only partly filled, so the bottom row fills the rest
      // without asking.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    },
  ),
  'veckogenerering::OFFLINE': StateHost(
    online: false,
    build: (ctx) async => _veckomeny('lista'),
    reach: _describeWeek,
  ),
};
