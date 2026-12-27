/// What the household week widget tests share: the week menu's real view
/// models over a mocked service, and a calendar that records the routes it
/// opens.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/menu/seen_changes_store.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';
import 'package:butlery/widgets/menu/calendar_weekly_menu_widget.dart';
import 'package:butlery/widgets/menu/household_week_line.dart';
import '../../test_support/own_recipes_only.dart';

/// The service the week menu listens to: [writes] is what another device's
/// save of a week looks like from here.
class HouseholdWeekService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();

  final writes = StreamController<String?>.broadcast();

  @override
  Stream<String?> get weekWrites => writes.stream;

  @override
  Stream<LateWeekConflict> get lateConflicts => const Stream.empty();
}

class MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class MockShopping extends Mock implements MenuShoppingListGenerator {}

final hhNow = DateTime(2026, 12, 9, 12);
final hhMonday = DateTime(2026, 12, 7);

WeeklyMenuPlanEntry hhDish(
  String id,
  DayOfWeek day,
  String title, {
  MealSlot slot = MealSlot.middag,
  String? by,
  Duration ago = const Duration(hours: 1),
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: slot,
  recipeId: 'r-$id',
  recipeTitle: title,
  changed: by == null ? null : ChangeStamp(by: by, at: hhNow.subtract(ago)),
);

WeeklyMenuPlan hhWeek(
  List<WeeklyMenuPlanEntry> entries, {
  String? household = 'hh1',
  Map<BoxSlot, Lunchbox> lunchboxes = const {},
  ChangeStamp? lastChanged,
}) => WeeklyMenuPlan(
  id: 'hh1_2026-W50',
  userId: 'hh1',
  weekStartDate: hhMonday,
  entries: entries,
  lunchboxes: lunchboxes,
  createdAt: hhMonday,
  updatedAt: hhMonday,
  householdId: household,
  lastChanged: lastChanged,
);

final hhRoster = [
  HouseholdRosterMember.fromUser(userId: 'me', displayName: 'Malin'),
  HouseholdRosterMember.fromUser(userId: 'erik', displayName: 'Erik'),
];

MaterialApp hhApp({
  required Widget home,
  RouteFactory? onGenerateRoute,
}) => MaterialApp(
  locale: const Locale('sv'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: AppTheme.lightTheme,
  onGenerateRoute: onGenerateRoute,
  home: home,
);

/// A household week on screen, with the pieces a test drives or reads.
class HouseholdWeekRig {
  HouseholdWeekRig({
    required this.service,
    required this.recipes,
    required this.vm,
    required this.household,
    required this.seen,
    required this.opened,
  });

  final HouseholdWeekService service;
  final MockRecipes recipes;
  final WeeklyMenuPlanViewModel vm;
  final HouseholdWeekViewModel household;
  final SeenChangesStore seen;

  /// The routes the calendar pushed.
  final List<RouteSettings> opened;

  /// Another member's save of [plan] reaches this screen: the week is read
  /// again and replaces the one shown.
  Future<void> otherSaves(WidgetTester tester, WeeklyMenuPlan plan) async {
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );
    service.writes.add(plan.id);
    await tester.pumpAndSettle();
  }
}

/// Leaving the week counts it as seen, and that write is debounced: let it
/// run before the test ends.
Future<void> hhLeave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

/// The calendar of [plan] as the week menu draws it, signed in as `me`.
Future<HouseholdWeekRig> pumpHouseholdCalendar(
  WidgetTester tester,
  WeeklyMenuPlan plan, {
  bool adult = true,
  bool asList = false,
  Future<List<HouseholdRosterMember>?> Function()? loadRoster,
  Stream<void>? dinersChanged,
  HouseholdTripService? trips,
}) async {
  final service = HouseholdWeekService();
  addTearDown(service.writes.close);
  final recipes = MockRecipes();
  when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
  when(() => recipes.getRecipeById(any())).thenReturn(null);
  when(() => service.readWeek(any())).thenAnswer(
    (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
  );
  final vm = WeeklyMenuPlanViewModel(
    service: service,
    recipeService: recipes,
    shoppingListGenerator: MockShopping(),
    householdTrips: trips,
  );
  addTearDown(vm.dispose);
  final seen = SeenChangesStore(writeDelay: Duration.zero);
  final household = HouseholdWeekViewModel(
    loadRoster: loadRoster ?? () async => hhRoster,
    dinersChanged: dinersChanged,
    currentUserId: () => 'me',
    isAdult: () => adult,
    seen: seen,
  );
  addTearDown(household.dispose);
  final opened = <RouteSettings>[];
  tester.view.physicalSize = const Size(360 * 3, 900 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    hhApp(
      onGenerateRoute: (settings) {
        opened.add(settings);
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const Scaffold(body: Text('detail page')),
        );
      },
      home: MultiProvider(
        providers: [
          ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(value: vm),
          ChangeNotifierProvider<HouseholdWeekViewModel?>.value(
            value: household,
          ),
        ],
        child: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                HouseholdWeekLine(),
                CalendarWeeklyMenuWidget(asList: asList),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return HouseholdWeekRig(
    service: service,
    recipes: recipes,
    vm: vm,
    household: household,
    seen: seen,
    opened: opened,
  );
}

/// The week edits the actions make, answered as the real service would:
/// the plan with the dish removed, moved or swapped. Laying a dish back is
/// read through the call, not through a new week.
void stubWeekEdits(HouseholdWeekService service) {
  when(
    () => service.saveRevision(any(), previous: any(named: 'previous')),
  ).thenAnswer((_) async {});
  when(
    () => service.removeEntry(
      plan: any(named: 'plan'),
      entryId: any(named: 'entryId'),
    ),
  ).thenAnswer((i) {
    final plan = i.namedArguments[#plan] as WeeklyMenuPlan;
    return plan.copyWith(
      entries: [
        for (final e in plan.entries)
          if (e.id != i.namedArguments[#entryId]) e,
      ],
    );
  });
  when(
    () => service.moveEntry(
      plan: any(named: 'plan'),
      entryId: any(named: 'entryId'),
      toDay: any(named: 'toDay'),
      toSlot: any(named: 'toSlot'),
      takingBack: any(named: 'takingBack'),
    ),
  ).thenAnswer((i) {
    final plan = i.namedArguments[#plan] as WeeklyMenuPlan;
    return plan.copyWith(
      entries: [
        for (final e in plan.entries)
          e.id == i.namedArguments[#entryId]
              ? WeeklyMenuPlanEntry(
                  id: e.id,
                  day: i.namedArguments[#toDay] as DayOfWeek,
                  slot: i.namedArguments[#toSlot] as MealSlot,
                  recipeId: e.recipeId,
                  recipeTitle: e.recipeTitle,
                )
              : e,
      ],
    );
  });
  when(
    () => service.replaceEntryRecipe(
      plan: any(named: 'plan'),
      entryId: any(named: 'entryId'),
      recipeId: any(named: 'recipeId'),
      recipeTitle: any(named: 'recipeTitle'),
      recipeImageUrl: any(named: 'recipeImageUrl'),
    ),
  ).thenAnswer((i) {
    final plan = i.namedArguments[#plan] as WeeklyMenuPlan;
    return plan.copyWith(
      entries: [
        for (final e in plan.entries)
          e.id == i.namedArguments[#entryId]
              ? WeeklyMenuPlanEntry(
                  id: e.id,
                  day: e.day,
                  slot: e.slot,
                  recipeId: i.namedArguments[#recipeId] as String,
                  recipeTitle: i.namedArguments[#recipeTitle] as String,
                )
              : e,
      ],
    );
  });
  when(
    () => service.restoreEntry(
      plan: any(named: 'plan'),
      entry: any(named: 'entry'),
      lunchboxes: any(named: 'lunchboxes'),
    ),
  ).thenAnswer((i) {
    final plan = i.namedArguments[#plan] as WeeklyMenuPlan;
    final entry = i.namedArguments[#entry] as WeeklyMenuPlanEntry;
    if (plan.entries.any((e) => e.id == entry.id)) return plan;
    return plan.copyWith(entries: [...plan.entries, entry]);
  });
  when(() => service.clearWeek(any())).thenAnswer(
    (i) => (i.positionalArguments.first as WeeklyMenuPlan).copyWith(
      entries: const [],
    ),
  );
  when(() => service.restoreWeek(any(), any())).thenAnswer(
    (i) => (i.positionalArguments.first as WeeklyMenuPlan).copyWith(
      entries: i.positionalArguments[1] as List<WeeklyMenuPlanEntry>,
    ),
  );
}

/// The week menu's view model on [plan], with a button that opens the actions
/// of Monday's middag and one that clears the week.
Future<WeeklyMenuPlanViewModel> pumpMealActions(
  WidgetTester tester,
  HouseholdWeekService service,
  WeeklyMenuPlan plan, {
  MockRecipes? recipeService,
}) async {
  final recipes = recipeService ?? MockRecipes();
  when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
  when(() => recipes.getRecipeById(any())).thenReturn(null);
  when(() => recipes.recipes).thenReturn(const []);
  when(() => service.readWeek(any())).thenAnswer(
    (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
  );
  final vm = WeeklyMenuPlanViewModel(
    service: service,
    recipeService: recipes,
    shoppingListGenerator: MockShopping(),
  );
  addTearDown(vm.dispose);
  await vm.loadWeek(hhNow);
  await tester.pumpWidget(
    hhApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Column(
            children: [
              TextButton(
                onPressed: () => showMealActions(
                  context,
                  vm: vm,
                  day: DayOfWeek.mon,
                  slot: MealSlot.middag,
                  openRecipe: (_) {},
                ),
                child: const Text('open'),
              ),
              TextButton(
                onPressed: () => clearWeekWithUndo(context, vm),
                child: const Text('töm'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return vm;
}
