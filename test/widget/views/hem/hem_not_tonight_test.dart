// "Inte i kväll" on Hem: the button moves tonight's dinner to the day the
// app picks, the band says where it went and Ångra puts it back; a teen in a
// household week and a switched-off flag see no button.
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/views/hem/hem_not_tonight.dart';
import 'package:butlery/views/hem/hem_section.dart';

import '../../../infrastructure/builders/recipe_builder.dart';

// Thursday 9 July 2026 at 18:00.
final _now = DateTime(2026, 7, 9, 18);

Recipe _recipe() =>
    (RecipeBuilder()
          ..id = 'r1'
          ..title = 'Krämig svamppasta med timjan'
          ..timeMinutes = 45
          ..portions = 4)
        .build();

class _World {
  _World({String? householdId, List<DayOfWeek> slowLater = const []}) {
    plan =
        (householdId == null
                ? WeeklyMenuPlan.empty(userId: 'u1', date: _now)
                : WeeklyMenuPlan.emptyHousehold(
                    householdId: householdId,
                    date: _now,
                  ))
            .copyWith(
              entries: [
                dinner,
                for (final d in slowLater)
                  WeeklyMenuPlanEntry.create(
                    day: d,
                    slot: MealSlot.middag,
                    recipeId: 'r1',
                    recipeTitle: 'Långkok',
                  ),
              ],
            );
  }

  final dinner = WeeklyMenuPlanEntry.create(
    day: DayOfWeek.thu,
    slot: MealSlot.middag,
    recipeId: 'r1',
    recipeTitle: 'Krämig svamppasta med timjan',
  );
  late WeeklyMenuPlan plan;
  final writes = <HemDinnerMove>[];
  final strikes = <bool>[];

  Future<HemDishWrite> write(HemDinnerMove move) async {
    writes.add(move);
    plan = plan.copyWith(
      entries: [
        for (final e in plan.entries)
          if (e.id == move.entryId) e.copyWith(day: move.to) else e,
      ],
    );
    return HemDishWrite.saved;
  }
}

Future<HemDishWrite> _strike(
  _World world,
  HemDinnerStrike strike, {
  required bool undo,
}) async {
  world.strikes.add(undo);
  world.plan = world.plan.copyWith(
    entries: undo
        ? [...world.plan.entries, strike.entry]
        : [
            for (final e in world.plan.entries)
              if (e.id != strike.entry.id) e,
          ],
  );
  return HemDishWrite.saved;
}

Future<HemViewModel> _vm(
  _World world, {
  bool enabled = true,
  bool adult = true,
}) async {
  final vm = HemViewModel(
    readWeek: (_) async =>
        WeeklyMenuPlanRead(plan: world.plan, readFailed: false),
    recipeById: (id) => id == 'r1' ? _recipe() : null,
    pantry: () async => const [],
    isOnline: () => true,
    library: () => [_recipe()],
    householdPrefs: () async => UserAllergenPreferences.none,
    moveDinner: world.write,
    strikeDinner: (s, {required undo}) => _strike(world, s, undo: undo),
    moveEnabled: () => enabled,
    fixedDinnerDays: () => const {},
    isAdult: () => adult,
  );
  await withClock(Clock.fixed(_now), vm.load);
  return vm;
}

Widget _app(HemViewModel vm) => MaterialApp(
  theme: AppTheme.lightTheme,
  locale: const Locale('sv'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: SingleChildScrollView(
      child: HemSection(
        viewModel: vm,
        now: _now,
        firstName: 'Malin',
        libraryEmpty: false,
        isOnline: true,
        onStartCooking: (_, _) {},
        onOpenMenu: () {},
      ),
    ),
  ),
);

void main() {
  const button = HemTonightCard.notTonightKey;

  testWidgets('no evening fits: the person picks a day by hand', (
    tester,
  ) async {
    final world = _World(slowLater: DayOfWeek.values.skip(4).toList());
    final vm = await _vm(world);
    await withClock(Clock.fixed(_now), () async {
      await tester.pumpWidget(_app(vm));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(button));
      await tester.pumpAndSettle();

      expect(world.writes, isEmpty);
      expect(
        find.text('Ingen kväll passar av sig själv. Välj en dag'),
        findsOneWidget,
      );
      // U-13: the days stand in the sheet's white card.
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('hem-not-tonight-day-sat')),
          matching: find.byType(ButlerySheetCard),
        ),
        findsOneWidget,
      );
      expect(find.text('Lördag'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('hem-not-tonight-day-sat')));
      await tester.pumpAndSettle();

      expect(world.writes.single.to, DayOfWeek.sat);
      expect(find.textContaining('flyttad till lördag'), findsOneWidget);
    });
  });

  testWidgets('at large text the band puts its buttons under the words', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final vm = await _vm(_World());
    await withClock(Clock.fixed(_now), () async {
      await tester.pumpWidget(_app(vm));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(button));
      await tester.pumpAndSettle();

      final words = tester.getRect(find.textContaining('flyttad till fredag'));
      final undo = tester.getRect(find.byKey(HemDinnerMovedBand.undoKey));
      expect(undo.top, greaterThanOrEqualTo(words.bottom));
    });
  });

  testWidgets('Stryk takes the dinner out and Ångra puts it back', (
    tester,
  ) async {
    final world = _World(slowLater: DayOfWeek.values.skip(4).toList());
    final vm = await _vm(world);
    await withClock(Clock.fixed(_now), () async {
      await tester.pumpWidget(_app(vm));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(button));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(HemDinnerMovedBand.strikeKey));
      await tester.pumpAndSettle();

      expect(world.strikes, [false]);
      expect(world.plan.entries.any((e) => e.id == world.dinner.id), isFalse);
      expect(find.textContaining('struken från veckan'), findsOneWidget);
      expect(find.byKey(HemDinnerMovedBand.changeKey), findsNothing);

      await tester.tap(find.byKey(HemDinnerMovedBand.undoKey));
      await tester.pumpAndSettle();

      expect(world.strikes, [false, true]);
      expect(world.plan.entries.any((e) => e.id == world.dinner.id), isTrue);
      expect(find.byKey(HemDinnerMovedBand.bandKey), findsNothing);
    });
  });

  testWidgets('moves tonight to the next free day, band offers Ångra', (
    tester,
  ) async {
    final world = _World();
    final vm = await _vm(world);
    await withClock(Clock.fixed(_now), () async {
      await tester.pumpWidget(_app(vm));
      await tester.pumpAndSettle();
      expect(find.byKey(button), findsOneWidget);

      await tester.tap(find.byKey(button));
      await tester.pumpAndSettle();

      expect(world.writes.single.from, DayOfWeek.thu);
      expect(world.writes.single.to, DayOfWeek.fri);
      expect(find.byKey(HemDinnerMovedBand.bandKey), findsOneWidget);
      expect(find.textContaining('flyttad till fredag'), findsOneWidget);
      expect(find.byKey(button), findsNothing);

      await tester.tap(find.byKey(HemDinnerMovedBand.undoKey));
      await tester.pumpAndSettle();

      expect(world.writes.last.from, DayOfWeek.fri);
      expect(world.writes.last.to, DayOfWeek.thu);
      expect(find.byKey(HemDinnerMovedBand.bandKey), findsNothing);
      expect(find.byKey(button), findsOneWidget);
    });
  });

  testWidgets('Ändra moves it to the chosen day', (tester) async {
    final world = _World();
    final vm = await _vm(world);
    await withClock(Clock.fixed(_now), () async {
      await tester.pumpWidget(_app(vm));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(button));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(HemDinnerMovedBand.changeKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('hem-not-tonight-day-sun')));
      await tester.pumpAndSettle();

      expect(world.writes.last.from, DayOfWeek.fri);
      expect(world.writes.last.to, DayOfWeek.sun);
      expect(find.textContaining('flyttad till söndag'), findsOneWidget);
    });
  });

  testWidgets('no button with the flag off', (tester) async {
    final vm = await _vm(_World(), enabled: false);
    await withClock(Clock.fixed(_now), () async {
      await tester.pumpWidget(_app(vm));
      await tester.pumpAndSettle();
      expect(find.byKey(button), findsNothing);
    });
  });

  testWidgets('a teen in a household week sees no button, an adult does', (
    tester,
  ) async {
    final teen = await _vm(_World(householdId: 'h1'), adult: false);
    await withClock(Clock.fixed(_now), () async {
      await tester.pumpWidget(_app(teen));
      await tester.pumpAndSettle();
      expect(find.byKey(button), findsNothing);

      final adult = await _vm(_World(householdId: 'h1'));
      await tester.pumpWidget(_app(adult));
      await tester.pumpAndSettle();
      expect(find.byKey(button), findsOneWidget);
    });
  });
}
