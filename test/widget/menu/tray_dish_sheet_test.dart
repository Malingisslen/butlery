/// Brickan C (Malin 2026-12-07): the sheet a tray dish opens, and what each
/// of its choices does.
///
/// Pins:
/// - the sheet lists the week dishes at the dish's own meal on days that
///   have not passed, then "Lägg i vecka N" and "Släng";
/// - "Ersätt" asks the manual-add allergen question first; "Avbryt" leaves
///   the week and the tray alone, a confirmed replacement gets Ångra;
/// - "Släng" and "Lägg i vecka N" act on that one dish, with Ångra and a
///   receipt naming it.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/manual_add_check.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/tray_dish_sheet.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/own_recipes_only.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();

  // BUT-2215: the week menu listens from its constructor.
  @override
  Stream<String?> get weekWrites => const Stream.empty();

  @override
  Stream<LateWeekConflict> get lateConflicts => const Stream.empty();
}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

/// Next week, so no day of it has passed whatever day the test runs.
final _week = IsoWeekUtils.weekStartOf(
  clock.now(),
).add(const Duration(days: 7));
final _weekAfter = _week.add(const Duration(days: 7));

WeeklyMenuPlan _plan(DateTime weekStart, List<WeeklyMenuPlanEntry> entries) =>
    WeeklyMenuPlan(
      id: IsoWeekUtils.weekIdFor('malin', weekStart),
      userId: 'malin',
      weekStartDate: weekStart,
      entries: entries,
      createdAt: DateTime(2026, 4, 1),
      updatedAt: DateTime(2026, 4, 1),
    );

const _lax = WeeklyMenuPlanEntry(
  id: 'e-lax',
  day: DayOfWeek.thu,
  slot: MealSlot.middag,
  recipeId: 'lax',
  recipeTitle: 'Lax',
);
const _tacos = WeeklyMenuPlanEntry(
  id: 'e-tacos',
  day: DayOfWeek.fri,
  slot: MealSlot.middag,
  recipeId: 'tacos',
  recipeTitle: 'Tacos',
);
const _pannkakor = WeeklyMenuPlanEntry(
  id: 'e-pannkakor',
  day: DayOfWeek.thu,
  slot: MealSlot.lunch,
  recipeId: 'pannkakor',
  recipeTitle: 'Pannkakor',
);

final _halloumi = RecipeFactory.build(
  id: 'halloumi',
  title: 'Krispig halloumisallad',
);
final _kyckling = RecipeFactory.build(
  id: 'kyckling',
  title: 'Kycklinggryta med kokos',
);
final _tacosRecipe = RecipeFactory.build(id: 'tacos', title: 'Tacos');

ManualAddFinding _containsGluten(Recipe recipe) => ManualAddFinding(
  recipe: recipe,
  containsAllergens: const ['gluten'],
  uncheckedAllergens: const [],
  disliked: false,
);

void main() {
  late _MockService service;
  late _MockRecipes recipes;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = _MockService();
    recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById('halloumi')).thenReturn(_halloumi);
    when(() => recipes.getRecipeById('kyckling')).thenReturn(_kyckling);
    when(() => recipes.getRecipeById('tacos')).thenReturn(_tacosRecipe);
    when(() => service.overflowTrayOwnerId).thenReturn(null);
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((_) async {});
    when(() => service.readWeek(any())).thenAnswer(
      (_) async =>
          WeeklyMenuPlanRead(plan: _plan(_week, const []), readFailed: false),
    );
    when(
      () => service.distributeFromGeneratedMenu(
        generated: any(named: 'generated'),
        weekStart: _week,
        existing: any(named: 'existing'),
        now: any(named: 'now'),
        dayPins: any(named: 'dayPins'),
      ),
    ).thenReturn(
      WeeklyMenuDistributionResult(
        plan: _plan(_week, const [_lax, _tacos, _pannkakor]),
        overflow: [_halloumi, _kyckling],
        overflowMealTypes: const {'halloumi': 'middag', 'kyckling': 'middag'},
        overflowReason: WeeklyMenuOverflowReason(weekStart: _week),
      ),
    );
    when(
      () => service.replaceEntryRecipe(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    ).thenAnswer((inv) {
      final plan = inv.namedArguments[#plan] as WeeklyMenuPlan;
      final id = inv.namedArguments[#entryId] as String;
      return plan.copyWith(
        entries: [
          for (final e in plan.entries)
            e.id == id
                ? WeeklyMenuPlanEntry(
                    id: e.id,
                    day: e.day,
                    slot: e.slot,
                    recipeId: inv.namedArguments[#recipeId] as String,
                    recipeTitle: inv.namedArguments[#recipeTitle] as String,
                  )
                : e,
        ],
      );
    });
  });

  Future<WeeklyMenuPlanViewModel> open(
    WidgetTester tester, {
    Future<List<ManualAddFinding>> Function(List<Recipe>)? findingsFor,
  }) async {
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
    );
    addTearDown(vm.dispose);
    await vm.loadWeek(_week);
    await vm.applyGeneratedMenu({
      'middag': [_halloumi, _kyckling],
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTrayDishActions(
                context,
                vm: vm,
                recipe: _halloumi,
                findingsFor: findingsFor ?? (_) async => const [],
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    return vm;
  }

  String thursday(WeeklyMenuPlanViewModel vm) =>
      vm.plan!.entries.singleWhere((e) => e.id == 'e-lax').recipeId;

  testWidgets('the sheet lists the week dishes at its meal, then next week '
      'and Släng', (tester) async {
    await open(tester);

    expect(find.byType(TrayDishSheet), findsOneWidget);
    expect(find.text('Krispig halloumisallad'), findsOneWidget);
    expect(find.text('Middag'), findsOneWidget);
    expect(find.text('Tor · Lax'), findsOneWidget);
    expect(find.text('Fre · Tacos'), findsOneWidget);
    // A lunch is not offered for a dish suggested for middag.
    expect(find.byKey(TrayDishSheet.replaceKey('e-pannkakor')), findsNothing);
    final weekAfter = IsoWeekUtils.isoWeekNumber(_weekAfter);
    expect(find.text('Lägg i vecka $weekAfter'), findsOneWidget);
    expect(find.byKey(TrayDishSheet.discardKey), findsOneWidget);
  });

  testWidgets('Ersätt asks about allergens first; Avbryt changes nothing', (
    tester,
  ) async {
    final vm = await open(
      tester,
      findingsFor: (r) async => [_containsGluten(r.first)],
    );
    clearInteractions(service);

    await tester.tap(find.byKey(TrayDishSheet.replaceKey('e-lax')));
    await tester.pumpAndSettle();
    expect(find.text('Lägg till ändå?'), findsOneWidget);
    expect(
      find.textContaining('Krispig halloumisallad innehåller gluten.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();

    expect(thursday(vm), 'lax');
    expect(vm.overflow.map((r) => r.id), ['halloumi', 'kyckling']);
    verifyNever(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    );
  });

  testWidgets('a confirmed Ersätt replaces the dish, with Ångra', (
    tester,
  ) async {
    final vm = await open(
      tester,
      findingsFor: (r) async => [_containsGluten(r.first)],
    );

    await tester.tap(find.byKey(TrayDishSheet.replaceKey('e-tacos')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lägg till ändå'));
    await tester.pumpAndSettle();

    expect(
      vm.plan!.entries.singleWhere((e) => e.id == 'e-tacos').recipeId,
      'halloumi',
    );
    expect(vm.overflow.map((r) => r.id), ['kyckling', 'tacos']);
    expect(find.text('Tacos bytt mot Krispig halloumisallad'), findsOneWidget);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    expect(
      vm.plan!.entries.singleWhere((e) => e.id == 'e-tacos').recipeId,
      'tacos',
    );
    expect(vm.overflow.map((r) => r.id), ['halloumi', 'kyckling']);
  });

  testWidgets('Släng takes this dish out, and Ångra brings it back', (
    tester,
  ) async {
    final vm = await open(tester);

    await tester.tap(find.byKey(TrayDishSheet.discardKey));
    await tester.pumpAndSettle();

    expect(vm.overflow.map((r) => r.id), ['kyckling']);
    expect(
      find.text('Krispig halloumisallad slängdes ur brickan'),
      findsOneWidget,
    );

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();
    expect(vm.overflow.map((r) => r.id), ['halloumi', 'kyckling']);
  });

  testWidgets('Lägg i vecka N places this dish and names it', (tester) async {
    when(() => service.readWeek(_weekAfter)).thenAnswer(
      (_) async => WeeklyMenuPlanRead(
        plan: _plan(_weekAfter, const []),
        readFailed: false,
      ),
    );
    when(
      () => service.distributeFromGeneratedMenu(
        generated: any(named: 'generated'),
        weekStart: _weekAfter,
        existing: any(named: 'existing'),
        now: any(named: 'now'),
        dayPins: any(named: 'dayPins'),
      ),
    ).thenReturn(
      WeeklyMenuDistributionResult(
        plan: _plan(_weekAfter, const [
          WeeklyMenuPlanEntry(
            id: 'n-1',
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'halloumi',
            recipeTitle: 'Krispig halloumisallad',
          ),
        ]),
        overflow: const [],
      ),
    );
    final vm = await open(tester);

    await tester.tap(find.byKey(TrayDishSheet.nextWeekKey));
    await tester.pumpAndSettle();

    expect(vm.overflow.map((r) => r.id), ['kyckling']);
    final week = IsoWeekUtils.isoWeekNumber(_weekAfter);
    expect(
      find.text('Krispig halloumisallad lades i vecka $week'),
      findsOneWidget,
    );
  });

  group('replaceableEntries', () {
    final monday = DateTime(2026, 4, 13);
    final plan = _plan(monday, const [
      WeeklyMenuPlanEntry(
        id: 'tue',
        day: DayOfWeek.tue,
        slot: MealSlot.middag,
        recipeId: 'a',
        recipeTitle: 'A',
      ),
      WeeklyMenuPlanEntry(
        id: 'fri',
        day: DayOfWeek.fri,
        slot: MealSlot.middag,
        recipeId: 'b',
        recipeTitle: 'B',
      ),
      WeeklyMenuPlanEntry(
        id: 'wed',
        day: DayOfWeek.wed,
        slot: MealSlot.middag,
        recipeId: 'c',
        recipeTitle: 'C',
      ),
    ]);

    test('today counts, a passed day does not, and days come in order', () {
      final wednesdayEvening = DateTime(2026, 4, 15, 20);

      expect(
        replaceableEntries(plan, MealSlot.middag, wednesdayEvening).map(
          (e) => e.id,
        ),
        ['wed', 'fri'],
      );
    });

    test('a week that has passed offers nothing', () {
      expect(
        replaceableEntries(plan, MealSlot.middag, DateTime(2026, 4, 20)),
        isEmpty,
      );
    });
  });
}
