/// A lunchbox can stand at middag or övrigt too (meny-inkop, 2026-11-30): the
/// week table draws it as the box's dish with the lunchbox mark, opens it on
/// a tap with the meal it stands at, and draws a box at övrigt above that
/// day's övrigt dishes.
///
/// Drives the real [WeeklyMenuPlanViewModel] with a mocked plan service, so
/// the allergen answer really arrives after the week is shown.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';
import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/own_recipes_only.dart';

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

class _FakePlan extends Fake implements WeeklyMenuPlan {}

Recipe _dish(String id, TriState nuts) {
  final base = RecipeFactory.build(id: id, title: id, mealType: 'Middag');
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: {'nötter': nuts},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

const _nuts = UserAllergenPreferences(
  trackedAllergens: {'nötter'},
  trackedDietary: {},
);

final _monday = DateTime(2026, 4, 13);
const _tueMiddag = (day: DayOfWeek.tue, slot: MealSlot.middag);
const _tueOvrigt = (day: DayOfWeek.tue, slot: MealSlot.ovrigt);

Lunchbox _box(String recipeId) => Lunchbox(
  source: LunchboxSource.prepDay,
  recipeId: recipeId,
  recipeTitle: recipeId,
  takerIds: const ['a'],
);

HouseholdRosterMember _member(String id) =>
    HouseholdRosterMember.fromUser(userId: id, displayName: 'Person $id');

void main() {
  final sv = AppLocalizationsSv();
  const warning = ValueKey('menu-allergen-warning');

  late _MockService service;
  late _MockRecipes recipes;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
  });

  setUp(() {
    service = _MockService();
    recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn(null);
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(
      () => recipes.getRecipeById('boxdish'),
    ).thenReturn(_dish('boxdish', TriState.free));
    when(
      () => recipes.getRecipeById('nutbox'),
    ).thenReturn(_dish('nutbox', TriState.contains));
    when(
      () => recipes.getRecipeById('fika'),
    ).thenReturn(_dish('fika', TriState.free));
    when(
      () => recipes.getRecipeById('lunchdish'),
    ).thenReturn(_dish('lunchdish', TriState.free));
  });

  /// Loads a week holding [boxes] and [entries], whose box takers avoid nuts
  /// while the household does not, and pumps the table. Returns the boxes
  /// that were tapped.
  Future<List<BoxSlot>> pumpWeek(
    WidgetTester tester, {
    required Map<BoxSlot, Lunchbox> boxes,
    List<WeeklyMenuPlanEntry> entries = const [],
  }) async {
    final plan = WeeklyMenuPlan(
      id: 'u1_2026-W16',
      userId: 'u1',
      weekStartDate: _monday,
      entries: entries,
      lunchboxes: boxes,
      createdAt: DateTime(2026, 4, 1),
      updatedAt: DateTime(2026, 4, 1),
    );
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      allergenScope: (_) async => MealAllergenScope(
        household: UserAllergenPreferences.none,
        byLunchbox: {
          for (final at in boxes.keys)
            at: const LunchboxTakerPrefs(_nuts, alone: true),
        },
      ),
      allergenScopeOn: () => true,
    );
    addTearDown(vm.dispose);
    await vm.loadWeek(_monday);

    final taps = <BoxSlot>[];
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScrollView: true,
        child: ListenableBuilder(
          listenable: vm,
          builder: (_, _) => CalendarWeekTable(
            vm: vm,
            plan: vm.plan!,
            todayIndex: -1,
            onTapEmptySlot: (_, _) {},
            onTapRecipe: (_, {presentServings}) {},
            onTapOvrigt: (_) {},
            onTapLunchbox: (day, slot) => taps.add((day: day, slot: slot)),
            roster: [_member('a'), _member('b')],
            onTapPresence: (_, _) =>
                fail('a box tap must not open who is home'),
          ),
        ),
      ),
    );
    await tester.pump();
    return taps;
  }

  testWidgets('a box at middag is drawn as its dish with the lunchbox mark, '
      'and a tap opens it at middag', (tester) async {
    final handle = tester.ensureSemantics();
    final taps = await pumpWeek(tester, boxes: {_tueMiddag: _box('boxdish')});

    expect(find.text('boxdish'), findsOneWidget);
    expect(find.byKey(CalendarLunchboxMark.markKey), findsOneWidget);
    expect(find.byKey(warning), findsNothing);
    expect(
      find.bySemanticsLabel(
        RegExp(sv.a11yLunchboxOpen(DayOfWeek.tue.displayLabel)),
      ),
      findsNothing,
      reason: 'the box stands at middag, not at that day\'s lunch',
    );

    await tester.tap(
      find.bySemanticsLabel(
        RegExp(
          sv.a11yBoxOpenAt(
            MealSlot.middag.displayLabel,
            DayOfWeek.tue.displayLabel,
          ),
        ),
      ),
    );

    expect(taps, [_tueMiddag]);
    handle.dispose();
  });

  testWidgets('a box at övrigt is drawn above that day\'s övrigt dishes, '
      'both visible, and a tap on it opens it at övrigt', (tester) async {
    final handle = tester.ensureSemantics();
    final taps = await pumpWeek(
      tester,
      boxes: {_tueOvrigt: _box('boxdish')},
      entries: [
        WeeklyMenuPlanEntry.create(
          day: DayOfWeek.tue,
          slot: MealSlot.ovrigt,
          recipeId: 'fika',
          recipeTitle: 'fika',
        ),
      ],
    );

    expect(find.text('boxdish'), findsOneWidget);
    expect(find.text('fika'), findsOneWidget);
    expect(find.byKey(CalendarLunchboxMark.markKey), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('boxdish')).dy,
      lessThan(tester.getTopLeft(find.text('fika')).dy),
    );

    await tester.tap(
      find.bySemanticsLabel(
        RegExp(
          sv.a11yBoxOpenAt(
            MealSlot.ovrigt.displayLabel,
            DayOfWeek.tue.displayLabel,
          ),
        ),
      ),
    );

    expect(taps, [_tueOvrigt]);
    handle.dispose();
  });

  testWidgets('a box at övrigt with no dishes beside it is still drawn and '
      'tappable', (tester) async {
    final taps = await pumpWeek(tester, boxes: {_tueOvrigt: _box('boxdish')});

    expect(find.text('boxdish'), findsOneWidget);
    await tester.tap(find.text('boxdish'));

    expect(taps, [_tueOvrigt]);
  });

  testWidgets('an unsafe box at middag is marked and the lunch beside it, '
      'with a dish of its own, is not', (tester) async {
    await pumpWeek(
      tester,
      boxes: {_tueMiddag: _box('nutbox')},
      entries: [
        WeeklyMenuPlanEntry.create(
          day: DayOfWeek.tue,
          slot: MealSlot.lunch,
          recipeId: 'lunchdish',
          recipeTitle: 'lunchdish',
        ),
      ],
    );

    expect(find.text('nutbox'), findsOneWidget);
    expect(find.text('lunchdish'), findsOneWidget);
    expect(find.byKey(warning), findsOneWidget);
    expect(find.text(sv.weeklyMenuLegendAllergen), findsOneWidget);
  });

  testWidgets('a box at middag with no dish is "ej bedömd"', (
    tester,
  ) async {
    await pumpWeek(
      tester,
      boxes: {
        _tueMiddag: const Lunchbox(
          source: LunchboxSource.prepDay,
          takerIds: ['a'],
        ),
      },
    );

    expect(find.text(sv.lunchboxNoDish), findsOneWidget);
    expect(find.byKey(CalendarUnjudgedMark.markKey), findsOneWidget);
    expect(find.byKey(warning), findsNothing);
  });
}
