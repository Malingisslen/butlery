/// Tapping a meal with a dish opens "Vilka äter?" with the allergen check
/// already run, and a check that cannot run leaves no "clear" line behind.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/meal_eater_allergen_reader.dart';
import 'package:butlery/viewmodels/menu/meal_eater_allergens.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu/week_trip_overlay_manager.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/menu/calendar/eaters_sheet.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/fake_swap_reader.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

class _Reader extends Fake implements MealEaterAllergenReader {
  _Reader(this._sources);

  final Future<List<EaterAllergenSource>> Function() _sources;

  @override
  Future<List<EaterAllergenSource>> sourcesFor(
    List<HouseholdRosterMember> roster,
  ) => _sources();
}

const _roster = [
  HouseholdRosterMember(
    memberId: 'a',
    type: HouseholdMemberType.user,
    displayName: 'Malin',
    isMinor: false,
  ),
  HouseholdRosterMember(
    memberId: 'b',
    type: HouseholdMemberType.profile,
    displayName: 'Ester',
    isMinor: true,
  ),
];

const _conflict =
    'Rätten innehåller Mjölk, som Ester inte tål. Ta bort Ester eller byt rätt.';
const _clear = 'Inget i rätten krockar med någons allergi.';
const _oldNote = 'Allergier kollas mot dem som äter.';

EaterAllergenSource _avoids(String id, Set<String> keys) =>
    EaterAllergenSource.known(
      id,
      UserAllergenPreferences(
        trackedAllergens: keys,
        trackedDietary: const {},
        includeUnknownInMenu: true,
      ),
    );

Recipe _milkDish({TriState milk = TriState.contains}) {
  final base = RecipeFactory.build(id: 'r-1', title: 'Pasta');
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: {'mjölk': milk},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

Future<void> _open(
  WidgetTester tester,
  MealEaterAllergenReader reader, {
  Recipe? dish,
  List<EntryVariant> variants = const [],
}) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final weekStart = DateTime(2026, 4, 13);
  final entry = WeeklyMenuPlanEntry(
    id: 'e1',
    day: DayOfWeek.thu,
    slot: MealSlot.middag,
    recipeId: 'r-1',
    recipeTitle: 'Pasta',
    variants: variants,
  );
  final plan = WeeklyMenuPlan.empty(
    userId: 'u',
    date: weekStart,
  ).copyWith(entries: [entry]);
  final vm = _MockVm();
  when(() => vm.plan).thenReturn(plan);
  when(() => vm.currentWeekStart).thenReturn(weekStart);
  when(() => vm.entryTitle(any())).thenReturn('Pasta');
  when(() => vm.presentMemberIdsFor(any(), any())).thenReturn(null);
  when(() => vm.eaterCountFor(any(), any())).thenReturn(null);
  when(() => vm.resolveForNavigation('r-1')).thenReturn(dish);
  // No household week: the trips are read and none are laid over.
  when(vm.refreshTrips).thenAnswer((_) async {});
  when(() => vm.tripOverlay).thenReturn(
    WeekTripOverlayManager(
      trips: null,
      loadRoster: () async => null,
      onChanged: () {},
    ),
  );

  await tester.pumpWidget(
    createLocalizedTestApp(
      child: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => openEatersForMeal(
              context,
              vm: vm,
              roster: _roster,
              day: DayOfWeek.thu,
              slot: MealSlot.middag,
              perMealAllergens: true,
              openRecipe: (_, _) async {},
              reader: reader,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Finder get _warningIcons => find.byWidgetPredicate(
  (w) => w is ButleryIcon && w.icon == ButleryIcons.triangleAlert,
);

void main() {
  setUpAll(() {
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.lunch);
    registerFallbackValue(
      WeeklyMenuPlanEntry(
        id: 'f',
        day: DayOfWeek.mon,
        slot: MealSlot.lunch,
        recipeId: 'f',
        recipeTitle: 'f',
      ),
    );
  });

  testWidgets(
    'the dish and the eaters reach the sheet: line and warning chip',
    (
      tester,
    ) async {
      final reader = _Reader(
        () async => [
          _avoids('a', {}),
          _avoids('b', {'mjölk'}),
        ],
      );
      await _open(tester, reader, dish: _milkDish());
      expect(find.text(_conflict), findsOneWidget);
      expect(_warningIcons, findsOneWidget);
      expect(find.text(_oldNote), findsNothing);

      await tester.tap(find.text('Ester'));
      await tester.pumpAndSettle();
      expect(find.text(_conflict), findsNothing);
      expect(_warningIcons, findsNothing);
    },
  );

  group('a dish with a swap (BUT-2488)', () {
    Future<void> openSwapped(WidgetTester tester) {
      final dish = _milkDish(milk: TriState.free);
      return _open(
        tester,
        _Reader(
          () async => [
            _avoids('a', {}),
            _avoids('b', {'mjölk'}),
          ],
        ),
        dish: dish,
        variants: [
          EntryVariant(
            kind: EntryVariantKind.swap,
            ingredientIndex: 0,
            lineHash: LineChoices.hashOf(dish.core.ingredients.first),
            chosen: 'grädde',
          ),
        ],
      );
    }

    testWidgets('names who avoids what the swap brought', (tester) async {
      readSwapsAs(const {'mjölk': TriState.contains});
      await openSwapped(tester);
      expect(find.text(_conflict), findsOneWidget);
    });

    testWidgets('is not called clear while the swap is unread', (tester) async {
      await openSwapped(tester);
      expect(find.text(_clear), findsNothing);
    });

    testWidgets('is clear once the swap is read and safe', (tester) async {
      readSwapsAs(const {'mjölk': TriState.free});
      await openSwapped(tester);
      expect(find.text(_clear), findsOneWidget);
    });
  });

  testWidgets('a check that fails still opens the sheet and never says clear', (
    tester,
  ) async {
    final reader = _Reader(() async => throw StateError('household'));
    await _open(tester, reader, dish: _milkDish());
    expect(find.text('Vilka äter?'), findsOneWidget);
    expect(find.text(_clear), findsNothing);
    expect(find.text(_conflict), findsNothing);
    expect(find.text(_oldNote), findsOneWidget);
  });

  testWidgets('a dish that is not loaded is not called clear', (tester) async {
    final reader = _Reader(
      () async => [_avoids('a', {}), _avoids('b', {})],
    );
    await _open(tester, reader);
    expect(find.text(_clear), findsNothing);
    expect(find.text(_oldNote), findsOneWidget);
  });
}
