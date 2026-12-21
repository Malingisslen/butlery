// What Hem shows once "Inte i kväll" or Stryk has emptied the evening: a safe
// quick suggestion in Ikväll, and a line when tomorrow's lunch was leftovers
// from the dinner. The week edits run through the real
// `WeeklyMenuPlanService` and `LunchboxFollow`; only its I/O is mocked.
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/views/hem/hem_not_tonight.dart';
import 'package:butlery/views/hem/hem_section.dart';

import '../../../infrastructure/builders/recipe_builder.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {}

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

final _sv = AppLocalizationsSv();

// Thursday 9 July 2026 at 18:00.
final _now = DateTime(2026, 7, 9, 18);

Recipe _recipe(String id, String title, int minutes) =>
    (RecipeBuilder()
          ..id = id
          ..title = title
          ..timeMinutes = minutes)
        .build();

final _tonight = _recipe('r1', 'Köttfärssås', 40);
final _quick = _recipe('r2', 'Tonfiskpasta', 20);

WeeklyMenuPlanEntry _dinner(String id, DayOfWeek day, [String recipe = 'r1']) =>
    WeeklyMenuPlanEntry(
      id: id,
      day: day,
      slot: MealSlot.middag,
      recipeId: recipe,
      recipeTitle: recipe,
    );

Lunchbox _leftovers(DayOfWeek from) =>
    Lunchbox(source: LunchboxSource.leftovers, fromDay: from, portions: 2);

final _fridayLunch = BoxSlots.lunch(DayOfWeek.fri);

class _World {
  _World({
    List<WeeklyMenuPlanEntry> others = const [],
    Map<BoxSlot, Lunchbox> boxes = const {},
    List<Recipe>? library,
  }) : library = library ?? [_tonight, _quick],
       plan = WeeklyMenuPlan.empty(userId: 'u1', date: _now).copyWith(
         entries: [_dinner('tonight', DayOfWeek.thu), ...others],
         lunchboxes: boxes,
       ) {
    final real = WeeklyMenuPlanService(
      repository: _MockRepo(),
      userService: _MockUserService(),
    );
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );
    when(() => service.save(any())).thenAnswer((inv) async {
      plan = inv.positionalArguments.single as WeeklyMenuPlan;
    });
    when(
      () => service.moveEntry(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
        toDay: any(named: 'toDay'),
        toSlot: any(named: 'toSlot'),
      ),
    ).thenAnswer(
      (i) => real.moveEntry(
        plan: i.namedArguments[#plan] as WeeklyMenuPlan,
        entryId: i.namedArguments[#entryId] as String,
        toDay: i.namedArguments[#toDay] as DayOfWeek,
        toSlot: i.namedArguments[#toSlot] as MealSlot,
      ),
    );
    when(
      () => service.removeEntry(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
      ),
    ).thenAnswer(
      (i) => real.removeEntry(
        plan: i.namedArguments[#plan] as WeeklyMenuPlan,
        entryId: i.namedArguments[#entryId] as String,
      ),
    );
    when(
      () => service.restoreEntry(
        plan: any(named: 'plan'),
        entry: any(named: 'entry'),
        lunchboxes: any(named: 'lunchboxes'),
      ),
    ).thenAnswer(
      (i) => real.restoreEntry(
        plan: i.namedArguments[#plan] as WeeklyMenuPlan,
        entry: i.namedArguments[#entry] as WeeklyMenuPlanEntry,
        lunchboxes: i.namedArguments[#lunchboxes] as Map<BoxSlot, Lunchbox>,
      ),
    );
  }

  final service = _MockService();
  final List<Recipe> library;
  WeeklyMenuPlan plan;

  Recipe? recipeById(String id) => library.where((r) => r.id == id).firstOrNull;

  Future<HemViewModel> viewModel() async {
    final vm = HemViewModel(
      readWeek: service.readWeek,
      recipeById: recipeById,
      pantryIngredientIds: () async => <String>{},
      isOnline: () => true,
      library: () => library,
      householdPrefs: () async => UserAllergenPreferences.none,
      replaceDish: (_) async => HemDishWrite.saved,
      moveDinner: (move) => hemMoveDinner(
        service,
        move,
        recipeById: recipeById,
        profile: () => null,
      ),
      strikeDinner: (strike, {required undo}) => hemStrikeDinner(
        service,
        strike,
        undo: undo,
        recipeById: recipeById,
        profile: () => null,
      ),
      moveEnabled: () => true,
      isAdult: () => true,
    );
    await vm.load();
    return vm;
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakePlan());
    registerFallbackValue(DateTime(2026));
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
    registerFallbackValue(_dinner('f', DayOfWeek.mon));
  });

  Future<void> run(
    WidgetTester tester,
    _World world,
    Future<void> Function(HemViewModel vm) body, {
    VoidCallback? onOpenMenu,
  }) => withClock(Clock.fixed(_now), () async {
    final vm = await world.viewModel();
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      MaterialApp(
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
              onStartCooking: (_) {},
              onOpenMenu: onOpenMenu ?? () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await body(vm);
  });

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  final notTonight = find.byKey(HemTonightCard.notTonightKey);
  final undo = find.byKey(HemDinnerMovedBand.undoKey);
  final quickEyebrow = find.textContaining(
    _sv.hemQuickTonight.toUpperCase(),
  );
  final lunchLine = find.text(_sv.hemNotTonightLunchTomorrow);

  group('the evening is freed', () {
    testWidgets('a quick suggestion stands in Ikväll until Ångra, also with '
        'the band closed', (tester) async {
      await run(tester, _World(), (vm) async {
        await tap(tester, notTonight);

        expect(vm.hero!.recipe!.id, 'r2');
        expect(quickEyebrow, findsOneWidget);
        expect(find.text(_sv.hemCookIt), findsOneWidget);
        // Only one other recipe, so there is nothing to change to.
        expect(find.text(_sv.hemSwapSuggestion), findsNothing);

        vm.dinnerMover.dismiss();
        await tester.pumpAndSettle();
        await vm.load();
        await tester.pumpAndSettle();
        expect(vm.hero!.forTonight, isTrue);
      });
    });

    testWidgets('Ångra brings the dinner back', (tester) async {
      await run(tester, _World(), (vm) async {
        await tap(tester, notTonight);
        await tap(tester, undo);

        expect(vm.hero!.entry!.id, 'tonight');
        expect(quickEyebrow, findsNothing);
      });
    });

    testWidgets('the next day the struck recipe is no longer held back', (
      tester,
    ) async {
      await run(tester, _World(), (vm) async {
        await vm.dinnerMover.strikeTonight();
        await tester.pumpAndSettle();
        expect(vm.hero!.forTonight, isTrue);

        await withClock(Clock.fixed(DateTime(2026, 7, 10, 18)), vm.load);
        await tester.pumpAndSettle();

        expect(vm.hero!.isSuggestion, isTrue);
        expect(vm.hero!.forTonight, isFalse);
      });
    });

    testWidgets('a move that is not saved frees nothing', (tester) async {
      final world = _World();
      when(() => world.service.save(any())).thenThrow(Exception('offline'));
      await run(tester, world, (vm) async {
        await tap(tester, notTonight);

        expect(vm.dinnerMover.freedRecipeId, isNull);
        expect(vm.hero!.entry!.id, 'tonight');
      });
    });

    testWidgets('a suggestion over the quick limit is not called quick', (
      tester,
    ) async {
      final library = [
        _recipe('r1', 'Köttfärssås', 90),
        _recipe('r2', 'Långkok', 90),
      ];
      await run(tester, _World(library: library), (vm) async {
        await tap(tester, notTonight);

        expect(vm.hero!.forTonight, isTrue);
        expect(quickEyebrow, findsNothing);
        expect(
          find.textContaining(_sv.hemSuggestion.toUpperCase()),
          findsOneWidget,
        );
      });
    });

    testWidgets('Byt förslag goes to another recipe, never the moved one', (
      tester,
    ) async {
      final third = _recipe('r3', 'Omelett', 15);
      await run(tester, _World(library: [_tonight, _quick, third]), (
        vm,
      ) async {
        await tap(tester, notTonight);
        final seen = {vm.hero!.recipe!.id};
        for (var i = 0; i < 3; i++) {
          await tap(tester, find.text(_sv.hemSwapSuggestion));
          seen.add(vm.hero!.recipe!.id);
        }

        expect(seen, {'r2', 'r3'});
      });
    });

    testWidgets('when the moved dish was the only quick one, a slower safe '
        'recipe stands in', (tester) async {
      final slow = _recipe('r2', 'Långkok', 90);
      await run(tester, _World(library: [_tonight, slow]), (vm) async {
        await tap(tester, notTonight);

        expect(vm.hero!.recipe!.id, 'r2');
        expect(vm.hero!.forTonight, isTrue);
        expect(quickEyebrow, findsNothing);
      });
    });

    testWidgets('with nothing else to suggest the next dinner shows', (
      tester,
    ) async {
      await run(tester, _World(library: [_tonight]), (vm) async {
        await tap(tester, notTonight);

        expect(vm.hero!.entry!.day, DayOfWeek.fri);
      });
    });

    testWidgets('two dinners that trade places leave tonight planned', (
      tester,
    ) async {
      final world = _World(
        others: [
          for (final d in [DayOfWeek.fri, DayOfWeek.sat, DayOfWeek.sun])
            _dinner(d.name, d, 'r2'),
        ],
      );
      await run(tester, world, (vm) async {
        await tap(tester, notTonight);

        expect(vm.hero!.entry!.id, 'fri');
        expect(vm.hero!.isTonight, isTrue);
      });
    });
  });

  group('leftover lunch', () {
    testWidgets('the line about a lost lunch opens the week menu', (
      tester,
    ) async {
      var opened = 0;
      final world = _World(boxes: {_fridayLunch: _leftovers(DayOfWeek.thu)});
      await run(tester, world, (vm) async {
        await tap(tester, notTonight);
        await tap(tester, lunchLine);

        expect(opened, 1);
      }, onOpenMenu: () => opened++);
    });

    testWidgets('a removed box is named, and Ångra of the move puts it back', (
      tester,
    ) async {
      final box = _leftovers(DayOfWeek.thu);
      // The dinner goes to Friday, where nothing is cooked before the lunch.
      final world = _World(boxes: {_fridayLunch: box});
      await run(tester, world, (vm) async {
        await tap(tester, notTonight);

        expect(vm.dinnerMover.moved!.to, DayOfWeek.fri);
        expect(world.plan.lunchboxes, isEmpty);
        expect(lunchLine, findsOneWidget);

        await tap(tester, undo);

        expect(world.plan.lunchboxes[_fridayLunch]!.fromDay, DayOfWeek.thu);
      });
    });

    testWidgets('a re-sourced box goes back to its dinner on Ångra', (
      tester,
    ) async {
      // Wednesday's dish suits a lunchbox, so it takes over as the source.
      final prep = _recipe('r2', 'Tonfiskpasta', 20);
      prep.core.tagResult = TagResult(
        tags: const {LunchboxSuitability.tag},
        allergenStatus: const {},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: _now,
        generatorVersion: kTagGeneratorVersion,
      );
      final world = _World(
        library: [_tonight, prep],
        others: [_dinner('wed', DayOfWeek.wed, 'r2')],
        boxes: {_fridayLunch: _leftovers(DayOfWeek.thu)},
      );
      await run(tester, world, (vm) async {
        await tap(tester, notTonight);
        expect(world.plan.lunchboxes[_fridayLunch]!.fromDay, DayOfWeek.wed);
        expect(lunchLine, findsOneWidget);

        await tap(tester, undo);

        expect(world.plan.lunchboxes[_fridayLunch]!.fromDay, DayOfWeek.thu);
      });
    });

    testWidgets('two lunches fed by tonight get a line each', (tester) async {
      final saturday = BoxSlots.lunch(DayOfWeek.sat);
      final world = _World(
        boxes: {
          _fridayLunch: _leftovers(DayOfWeek.thu),
          saturday: _leftovers(DayOfWeek.thu),
        },
      );
      await run(tester, world, (vm) async {
        await vm.dinnerMover.strikeTonight();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(HemDinnerMovedBand.lunchKey(DayOfWeek.fri)),
          findsOneWidget,
        );
        expect(
          find.byKey(HemDinnerMovedBand.lunchKey(DayOfWeek.sat)),
          findsOneWidget,
        );
      });
    });

    testWidgets('a box that follows the dinner to its new day says nothing', (
      tester,
    ) async {
      final sunday = BoxSlots.lunch(DayOfWeek.sun);
      final world = _World(boxes: {sunday: _leftovers(DayOfWeek.thu)});
      await run(tester, world, (vm) async {
        await tap(tester, notTonight);

        expect(world.plan.lunchboxes[sunday]!.fromDay, DayOfWeek.fri);
        expect(find.textContaining('var rester av den'), findsNothing);
      });
    });

    testWidgets('Stryk names the lunch by weekday when it is not tomorrow, and '
        'Ångra restores it', (tester) async {
      final saturday = BoxSlots.lunch(DayOfWeek.sat);
      final world = _World(boxes: {saturday: _leftovers(DayOfWeek.thu)});
      await run(tester, world, (vm) async {
        await vm.dinnerMover.strikeTonight();
        await tester.pumpAndSettle();

        expect(
          find.text(_sv.hemNotTonightLunchDay('lördag')),
          findsOneWidget,
        );

        await tap(tester, undo);

        expect(world.plan.lunchboxes[saturday]!.fromDay, DayOfWeek.thu);
      });
    });
  });
}
