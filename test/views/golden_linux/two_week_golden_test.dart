/// BUT-2548: the line "Nästa vecka är också fylld" over the week, and the
/// shopping sheet's sentence for two weeks, on a 360 dp phone.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/sent_weeks.dart';
import 'package:butlery/services/shopping/two_week_pair_store.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar_weekly_menu_widget.dart';
import 'package:butlery/widgets/menu/shopping_merge_sheet.dart';

import '../../test_support/own_recipes_only.dart';
import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
  @override
  Stream<String?> get weekWrites => const Stream.empty();
  @override
  Stream<LateWeekConflict> get lateConflicts => const Stream.empty();
}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

// Vecka 53 and vecka 1.
final _first = DateTime(2026, 12, 28);
final _second = DateTime(2027, 1, 4);
final _now = DateTime(2026, 12, 29, 9);

const _dishes = ['Köttfärssås', 'Kycklinggryta', 'Linssoppa', 'Pannkakor'];

Future<WeeklyMenuPlanViewModel> _weekViewModel() async {
  SharedPreferences.setMockInitialValues({});
  final service = _MockService();
  final recipes = _MockRecipes();
  when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
  when(() => recipes.getRecipeById(any())).thenReturn(null);
  when(() => recipes.recipes).thenReturn(const []);
  when(() => service.overflowTrayOwnerId).thenReturn('u1');
  when(() => service.readWeek(any())).thenAnswer(
    (_) async => WeeklyMenuPlanRead(
      plan: WeeklyMenuPlan(
        id: IsoWeekUtils.weekIdFor('u1', _first),
        userId: 'u1',
        weekStartDate: _first,
        entries: [
          for (final (i, title) in _dishes.indexed)
            WeeklyMenuPlanEntry(
              id: 'e$i',
              day: DayOfWeek.values[i],
              slot: MealSlot.middag,
              recipeId: 'r$i',
              recipeTitle: title,
            ),
        ],
        createdAt: DateTime(2026, 12),
        updatedAt: DateTime(2026, 12),
      ),
      readFailed: false,
    ),
  );
  final pairs = TwoWeekPairStore(
    await SharedPreferences.getInstance(),
    () => 'u1',
  );
  await pairs.write((first: _first, householdId: null));
  final vm = WeeklyMenuPlanViewModel(
    service: service,
    recipeService: recipes,
    shoppingListGenerator: _MockShopping(),
    weekPairs: pairs,
  );
  await vm.loadWeek(_first);
  return vm;
}

const _foods = ['potatis', 'morot', 'ris', 'pasta', 'ägg', 'tomat'];

Recipe _recipe(int n) => Recipe(
  core: RecipeCore(
    id: 'r$n',
    title: 'r$n',
    description: '',
    ingredients: ['gul lök', _foods[n % _foods.length]],
    structuredIngredients: [
      const RecipeIngredient(
        amount: 1,
        unit: 'st',
        name: 'gul lök',
        raw: 'gul lök',
      ),
      RecipeIngredient(
        amount: 1,
        unit: 'st',
        name: _foods[n % _foods.length],
        raw: _foods[n % _foods.length],
      ),
    ],
    instructions: const ['x'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

MenuShoppingSource _twoWeeks() {
  final one = MenuShoppingListGenerator.sourceForMenu({
    'Middag': [for (var i = 1; i <= 14; i++) _recipe(i)],
  }, _first);
  return MenuShoppingSource(
    week: _first,
    placements: one.placements,
    recipeCount: one.recipeCount,
    sent: SentWeeks.of([_first, _second], const [], now: _now),
  );
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts();
    registerFallbackValue(DateTime(2026));
  });

  late StateEnvironment environment;
  setUp(() async => environment = await StateEnvironment.setUp(online: true));
  tearDown(() => environment.tearDown());

  void picture(
    String name,
    Brightness mode, {
    required bool sheet,
    String suffix = '',
    double textScale = 1,
    double height = 800,
  }) {
    final file = '$name${suffix}_${mode.name}';
    testWidgets(
      file,
      (tester) async {
        setStateSurface(tester, size: Size(360, height));
        await withClock(Clock.fixed(_now), () async {
          final vm = sheet ? null : await _weekViewModel();
          late BuildContext page;
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: themeFor(mode),
              locale: const Locale('sv'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
              home: Scaffold(
                body: vm == null
                    ? Builder(
                        builder: (context) {
                          page = context;
                          return const SizedBox.expand();
                        },
                      )
                    : ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(
                        value: vm,
                        child: const SingleChildScrollView(
                          child: CalendarWeeklyMenuWidget(),
                        ),
                      ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (sheet) {
            unawaited(
              showShoppingMergeSheet(
                page,
                source: _twoWeeks(),
                pantry: const MenuShoppingPantry.read([]),
                retryPantry: () async => const MenuShoppingPantry.read([]),
              ),
            );
            await tester.pumpAndSettle();
          }
          await expectScreenGolden('goldens/$file.png');
          vm?.dispose();
        });
      },
      // Compared where it was made, pumped everywhere with the smoke flag.
      skip: !linuxGoldensCompareHere && !goldenSmokeRun,
    );
  }

  for (final mode in Brightness.values) {
    picture('meny_parad_vecka', mode, sheet: false);
    picture('ark_inkop_tva_veckor', mode, sheet: true);
  }
  picture(
    'meny_parad_vecka',
    Brightness.light,
    sheet: false,
    suffix: '_200',
    textScale: 2,
  );
  picture(
    'ark_inkop_tva_veckor',
    Brightness.light,
    sheet: true,
    suffix: '_200',
    textScale: 2,
    height: 1100,
  );
}
