/// Unit tests for [MenuPlacementViewModel] (BUT-1241).
///
/// Behavior under test (the view's contract):
///  * init loads the week and pre-selects the first unplaced item
///  * baseEntriesOverride replaces the loaded entries for the original week
///    (the ÄNDRA-redo path) but NOT for other weeks
///  * isEligible — only empty cells of the selected item's slot; övrigt is
///    always eligible; nothing is eligible without a selection
///  * placeSelectedAt mutates only the in-memory plan (no save), marks the
///    item placed, and auto-advances the selection
///  * tapItem on a placed item un-places it and re-selects it
///  * placeRemainingAutomatically distributes only the unplaced items and
///    maps the new entries back onto them; overflow count is returned
///  * confirm persists exactly ONE save and returns the placed count;
///    with zero placements it returns null and never saves
///  * week navigation resets every placement
///
/// The repository-facing service methods (readWeek / save) are mocked; the
/// pure placement methods (addEntry / removeEntry /
/// distributeFromGeneratedMenu) are delegated to a real
/// [WeeklyMenuPlanService] so the tests exercise genuine placement
/// semantics instead of restating stubs.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/menu/menu_placement_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';
import 'package:butlery/core/l10n/app_locale.dart';

/// BUT-1939: the viewmodels read through `readWeek`, which carries the
/// `readFailed` bit beside the plan. Every stub here answers a SUCCESSFUL
/// read; the refusal cases build their own with `readFailed: true`.
WeeklyMenuPlanRead _read(WeeklyMenuPlan plan) =>
    WeeklyMenuPlanRead(plan: plan, readFailed: false);

class _MockWeeklyMenuPlanService extends Mock
    implements WeeklyMenuPlanService {}

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

// Monday of ISO week 15, 2026 — a fixed past week so the distribution
// anchor is deterministic (Monday, not "today").
final _weekStart = DateTime(2026, 4, 6);

WeeklyMenuPlan _plan({List<WeeklyMenuPlanEntry> entries = const []}) {
  final now = DateTime(2026, 4, 1, 12);
  return WeeklyMenuPlan(
    id: IsoWeekUtils.weekIdFor('u-1', _weekStart),
    userId: 'u-1',
    weekStartDate: _weekStart,
    entries: entries,
    createdAt: now,
    updatedAt: now,
  );
}

WeeklyMenuPlanEntry _entry({
  required DayOfWeek day,
  required MealSlot slot,
  String id = 'pre-1',
  String recipeId = 'pre-r1',
  String title = 'Befintlig rätt',
}) {
  return WeeklyMenuPlanEntry(
    id: id,
    day: day,
    slot: slot,
    recipeId: recipeId,
    recipeTitle: title,
  );
}

Recipe _recipe(String id, {String mealType = 'lunch'}) {
  return RecipeFactory.build(
    id: id,
    title: 'Recept $id',
    description: '',
    ingredients: const [],
    instructions: const [],
    mealType: mealType,
  );
}

Recipe _nutDish(String id, {TriState nuts = TriState.contains}) {
  final base = RecipeFactory.build(id: id, title: id, mealType: 'middag');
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

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakeWeeklyMenuPlan());
    registerFallbackValue(RecipeFactory.build(id: 'fallback'));
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
    registerFallbackValue(DateTime(2026));
  });

  late _MockWeeklyMenuPlanService service;
  late WeeklyMenuPlanService realService;
  late List<WeeklyMenuPlan> savedPlans;

  /// Delegates the pure placement methods of the mocked service to a real
  /// instance so placement semantics stay genuine.
  void delegatePureMethods() {
    when(
      () => service.addEntry(
        plan: any(named: 'plan'),
        day: any(named: 'day'),
        slot: any(named: 'slot'),
        recipe: any(named: 'recipe'),
      ),
    ).thenAnswer(
      (inv) => realService.addEntry(
        plan: inv.namedArguments[#plan] as WeeklyMenuPlan,
        day: inv.namedArguments[#day] as DayOfWeek,
        slot: inv.namedArguments[#slot] as MealSlot,
        recipe: inv.namedArguments[#recipe] as Recipe,
      ),
    );
    when(
      () => service.removeEntry(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
      ),
    ).thenAnswer(
      (inv) => realService.removeEntry(
        plan: inv.namedArguments[#plan] as WeeklyMenuPlan,
        entryId: inv.namedArguments[#entryId] as String,
      ),
    );
    when(
      () => service.distributeFromGeneratedMenu(
        generated: any(named: 'generated'),
        weekStart: any(named: 'weekStart'),
        existing: any(named: 'existing'),
        now: any(named: 'now'),
        dayPins: any(named: 'dayPins'),
        dinnerDays: any(named: 'dinnerDays'),
      ),
    ).thenAnswer(
      (inv) => realService.distributeFromGeneratedMenu(
        generated: inv.namedArguments[#generated] as Map<String, List<Recipe>>,
        weekStart: inv.namedArguments[#weekStart] as DateTime,
        existing: inv.namedArguments[#existing] as WeeklyMenuPlan?,
        // Force the Monday anchor regardless of when the suite runs.
        now: _weekStart,
        dayPins: const [],
        dinnerDays: inv.namedArguments[#dinnerDays] as Set<int>?,
      ),
    );
  }

  setUp(() {
    service = _MockWeeklyMenuPlanService();
    final userService = _MockUserService();
    when(() => userService.currentUserProfile).thenReturn(null);
    realService = WeeklyMenuPlanService(
      repository: _MockRepo(),
      userService: userService,
    );
    savedPlans = [];
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: _plan(), readFailed: false),
    );
    when(() => service.saveRevisionQueued(any())).thenAnswer((inv) async {
      savedPlans.add(inv.positionalArguments.first as WeeklyMenuPlan);
    });
    delegatePureMethods();
  });

  MenuPlacementViewModel buildVm({
    Map<String, List<Recipe>>? generated,
    bool startFromEmptyWeek = false,
    ParsedMenuRequest? parsedRequest,
  }) {
    return MenuPlacementViewModel(
      service: service,
      parsedRequest: parsedRequest,
      generated:
          generated ??
          {
            'lunch': [_recipe('l1'), _recipe('l2')],
            'middag': [_recipe('m1', mealType: 'middag')],
          },
      weekStart: _weekStart,
      startFromEmptyWeek: startFromEmptyWeek,
    );
  }

  group('entryTitle', () {
    final entry = _entry(
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'r-9',
      title: 'Gammalt namn',
    );

    MenuPlacementViewModel vmWith(Recipe? Function(String id)? lookup) =>
        MenuPlacementViewModel(
          service: service,
          generated: const {},
          weekStart: _weekStart,
          recipeById: lookup,
        );

    test('shows the current title of a loaded recipe', () {
      final vm = vmWith(
        (id) => id == 'r-9' ? RecipeFactory.build(id: id, title: 'Nytt') : null,
      );
      addTearDown(vm.dispose);

      expect(vm.entryTitle(entry), 'Nytt');
    });

    test('falls back to the stored title when the recipe is not loaded', () {
      final vm = vmWith((_) => null);
      addTearDown(vm.dispose);

      expect(vm.entryTitle(entry), 'Gammalt namn');
    });

    test('falls back to the stored title with no lookup at all', () {
      final vm = vmWith(null);
      addTearDown(vm.dispose);

      expect(vm.entryTitle(entry), 'Gammalt namn');
    });
  });

  group('init', () {
    test('loads the week and selects the first unplaced item', () async {
      final vm = buildVm();
      await vm.init();

      expect(vm.plan, isNotNull);
      expect(vm.totalCount, 3);
      expect(vm.placedCount, 0);
      expect(vm.selectedIndex, 0);
      expect(vm.selectedItem!.recipe.id, 'l1');
    });

    test(
      'startFromEmptyWeek hides the saved entries (ÄNDRA redo path)',
      () async {
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => _read(
            _plan(
              entries: [
                _entry(day: DayOfWeek.mon, slot: MealSlot.lunch),
              ],
            ),
          ),
        );
        final vm = buildVm(startFromEmptyWeek: true);
        await vm.init();

        // The saved auto layout is hidden; the working week starts empty.
        expect(vm.plan!.entries, isEmpty);
      },
    );
  });

  group('a failed READ never becomes a save (BUT-1939)', () {
    test(
      'confirm() refuses and says why',
      () async {
        // `getWeek` used to spell a failed read as an EMPTY plan. A placement
        // session saves the WHOLE week in one write.
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: _plan(), readFailed: true),
        );
        final vm = buildVm();
        await vm.init();

        expect(vm.plan, isNull, reason: 'a failed read must publish no plan');
        expect(vm.error, equals(weeklyPlanReadFailedMessage));
        verify(() => service.readWeek(any())).called(1);

        // The save half of this guard cannot be pinned: a failed read leaves
        // `_plan` null, so the null guard below always subsumes it. The message
        // is the only observable, which is what the `clearError()` pair pins.
        final result = await vm.confirm();

        expect(result, isNull);
        expect(savedPlans, isEmpty, reason: 'nothing may be written');
        // The message survives a `clearError()` between the failed load and
        // the confirm — the guard re-states it rather than relying on the
        // error set during the load.
        vm.clearError();
        await vm.confirm();
        expect(vm.error, equals(weeklyPlanReadFailedMessage));
      },
    );

    test('a later SUCCESSFUL read clears the refusal', () async {
      var failNext = true;
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(
          plan: _plan(),
          readFailed: failNext,
        ),
      );
      final vm = buildVm();
      await vm.init();
      expect(vm.plan, isNull);

      failNext = false;
      await vm.init();

      expect(vm.plan, isNotNull);
      expect(vm.error, isNull);

      // Drive the refused action again. Without `_readFailed = false` on the
      // success path, confirm() would refuse forever after one transient read
      // failure — a lockout no other assertion here would catch.
      vm.placeSelectedAt(DayOfWeek.mon);
      final result = await vm.confirm();

      expect(result, isNotNull);
      expect(savedPlans, isNotEmpty);
    });
  });

  group('eligibility', () {
    test('only empty cells of the selected slot are eligible', () async {
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => _read(
          _plan(
            entries: [
              _entry(day: DayOfWeek.mon, slot: MealSlot.lunch),
            ],
          ),
        ),
      );
      final vm = buildVm();
      await vm.init();

      // Selected item is a lunch recipe.
      expect(
        vm.isEligible(DayOfWeek.mon, MealSlot.lunch),
        isFalse,
        reason: 'mon lunch is occupied',
      );
      expect(vm.isEligible(DayOfWeek.tue, MealSlot.lunch), isTrue);
      expect(
        vm.isEligible(DayOfWeek.tue, MealSlot.middag),
        isFalse,
        reason: 'wrong slot for the selected item',
      );
    });

    test('a day holding a lunchbox takes no lunch dish but still a middag '
        '(BUT-2486)', () async {
      final withBox = _plan().withLunchbox(
        DayOfWeek.mon,
        const Lunchbox(source: LunchboxSource.suggestion, recipeId: 'x'),
      );
      when(
        () => service.readWeek(any()),
      ).thenAnswer((_) async => _read(withBox));

      final lunchVm = buildVm(
        generated: {
          'lunch': [_recipe('l1')],
        },
      );
      await lunchVm.init();
      expect(
        lunchVm.isEligible(DayOfWeek.mon, MealSlot.lunch),
        isFalse,
        reason: 'the box is mon lunch',
      );
      expect(lunchVm.isEligible(DayOfWeek.tue, MealSlot.lunch), isTrue);

      final middagVm = buildVm(
        generated: {
          'middag': [_recipe('m1', mealType: 'middag')],
        },
      );
      await middagVm.init();
      expect(middagVm.isEligible(DayOfWeek.mon, MealSlot.middag), isTrue);
    });

    test('nothing is eligible without a selection', () async {
      final vm = buildVm();
      await vm.init();
      vm.tapItem(0); // toggles the auto-selection off

      expect(vm.selectedItem, isNull);
      expect(vm.isEligible(DayOfWeek.tue, MealSlot.lunch), isFalse);
    });

    test('övrigt is eligible even when the day already has entries', () async {
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => _read(
          _plan(
            entries: [
              _entry(day: DayOfWeek.mon, slot: MealSlot.ovrigt),
            ],
          ),
        ),
      );
      final vm = buildVm(
        generated: {
          'dessert': [_recipe('d1', mealType: 'dessert')],
        },
      );
      await vm.init();

      expect(vm.selectedItem!.slot, MealSlot.ovrigt);
      expect(vm.isEligible(DayOfWeek.mon, MealSlot.ovrigt), isTrue);
    });
  });

  group('placeSelectedAt', () {
    test('places in memory, advances selection, and never saves', () async {
      final vm = buildVm();
      await vm.init();

      vm.placeSelectedAt(DayOfWeek.wed);

      expect(vm.placedCount, 1);
      expect(vm.items[0].isPlaced, isTrue);
      expect(vm.plan!.entryAt(DayOfWeek.wed, MealSlot.lunch)!.recipeId, 'l1');
      expect(vm.selectedIndex, 1, reason: 'auto-advanced to next unplaced');
      expect(savedPlans, isEmpty, reason: 'nothing persists before confirm');
    });

    test('ignores ineligible targets', () async {
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => _read(
          _plan(
            entries: [
              _entry(day: DayOfWeek.mon, slot: MealSlot.lunch),
            ],
          ),
        ),
      );
      final vm = buildVm();
      await vm.init();

      vm.placeSelectedAt(DayOfWeek.mon); // occupied

      expect(vm.placedCount, 0);
      expect(vm.plan!.entries, hasLength(1));
    });
  });

  group('un-placing', () {
    test(
      'tapItem on a placed item removes its entry and re-selects it',
      () async {
        final vm = buildVm();
        await vm.init();
        vm.placeSelectedAt(DayOfWeek.wed);

        vm.tapItem(0);

        expect(vm.items[0].isPlaced, isFalse);
        expect(vm.plan!.entryAt(DayOfWeek.wed, MealSlot.lunch), isNull);
        expect(vm.selectedIndex, 0);
      },
    );

    test('unplaceEntry resolves the owning item from the grid side', () async {
      final vm = buildVm();
      await vm.init();
      vm.placeSelectedAt(DayOfWeek.wed);
      final entryId = vm.items[0].placedEntryId!;

      expect(vm.isSessionEntry(entryId), isTrue);
      vm.unplaceEntry(entryId);

      expect(vm.items[0].isPlaced, isFalse);
      expect(vm.isSessionEntry(entryId), isFalse);
    });
  });

  group('placeRemainingAutomatically', () {
    test('distributes only unplaced items and maps entries back', () async {
      final vm = buildVm();
      await vm.init();
      // Hand-place the first lunch on Wednesday.
      vm.placeSelectedAt(DayOfWeek.wed);

      final overflow = vm.placeRemainingAutomatically();

      expect(overflow, 0);
      expect(vm.allPlaced, isTrue);
      // Remaining lunch fills Monday (first empty from the Mon anchor —
      // Wednesday is taken by the manual placement).
      expect(vm.plan!.entryAt(DayOfWeek.mon, MealSlot.lunch)!.recipeId, 'l2');
      expect(vm.plan!.entryAt(DayOfWeek.mon, MealSlot.middag)!.recipeId, 'm1');
      // Every item knows its entry.
      expect(vm.items.every((i) => i.placedEntryId != null), isTrue);
      expect(savedPlans, isEmpty);
    });

    test(
      'returns the overflow count when the week cannot fit everything',
      () async {
        // 8 lunches into 7 days → 1 overflow.
        final vm = buildVm(
          generated: {
            'lunch': [for (var i = 0; i < 8; i++) _recipe('l$i')],
          },
        );
        await vm.init();

        final overflow = vm.placeRemainingAutomatically();

        expect(overflow, 1);
        expect(vm.placedCount, 7);
        expect(vm.allPlaced, isFalse);
      },
    );

    test('a middag goes only on the usual week\'s middag days', () async {
      final vm = buildVm(
        generated: {
          'middag': [
            _recipe('m1', mealType: 'middag'),
            _recipe('m2', mealType: 'middag'),
          ],
        },
        parsedRequest: const ParsedMenuRequest(
          slotRequests: [],
          globalAllergenAvoid: {},
          globalDietaryRequire: {},
          dayPins: [],
          dinnerDays: {3},
          trace: ExtractionTrace(),
          rawPrompt: '',
        ),
      );
      await vm.init();

      final overflow = vm.placeRemainingAutomatically();

      expect(overflow, 1);
      expect(
        vm.plan!.entries
            .where((e) => e.slot == MealSlot.middag)
            .map((e) => e.day),
        [DayOfWeek.wed],
      );
    });
  });

  group('confirm', () {
    test('persists exactly one save and returns the placed count, the saved '
        'plan, and the session entry ids', () async {
      final vm = buildVm();
      await vm.init();
      vm.placeSelectedAt(DayOfWeek.wed);
      vm.placeRemainingAutomatically();

      final result = await vm.confirm();

      expect(result?.placed, 3);
      expect(savedPlans, hasLength(1));
      expect(savedPlans.single.entries, hasLength(3));
      expect(
        result?.plan,
        same(savedPlans.single),
        reason: 'callers adopt the persisted plan without a re-read',
      );
      expect(
        result?.sessionEntryIds,
        savedPlans.single.entries.map((e) => e.id).toSet(),
      );
    });

    test(
      'saves and returns a revision built on the read week (BUT-2215)',
      () async {
        // The week menu adopts the returned plan and builds its next edit on
        // it, so a plan without the saved revision would make that edit a
        // false conflict.
        final read = _plan().nextRevision();
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: read, readFailed: false),
        );
        final vm = buildVm();
        await vm.init();
        final readRevId = vm.plan!.revId;
        expect(readRevId, isNotNull, reason: 'premise: the read week has one');
        vm.placeSelectedAt(DayOfWeek.wed);

        final result = await vm.confirm();

        final saved = savedPlans.single;
        expect(saved.baseRevId, readRevId);
        expect(saved.revId, isNotNull);
        expect(saved.revId, isNot(readRevId));
        expect(result?.plan, same(saved));
      },
    );

    test('with zero placements returns null and never saves', () async {
      final vm = buildVm();
      await vm.init();

      final result = await vm.confirm();

      expect(result, isNull);
      expect(savedPlans, isEmpty);
    });

    test('returns null and surfaces the error when the save fails', () async {
      when(
        () => service.saveRevisionQueued(any()),
      ).thenThrow(Exception('boom'));
      final vm = buildVm();
      await vm.init();
      vm.placeSelectedAt(DayOfWeek.wed);

      final result = await vm.confirm();

      expect(result, isNull);
      expect(vm.hasError, isTrue);
      expect(vm.error, AppLocale.current.weeklyMenuSaveError);
    });
  });

  group('week navigation', () {
    test('moving to another week resets every placement', () async {
      final vm = buildVm();
      await vm.init();
      vm.placeSelectedAt(DayOfWeek.wed);
      expect(vm.placedCount, 1);

      await vm.nextWeek();

      expect(vm.placedCount, 0);
      expect(vm.selectedIndex, 0);
      final nextWeek = _weekStart.add(const Duration(days: 7));
      verify(() => service.readWeek(nextWeek)).called(1);
    });

    test(
      'redo sessions (startFromEmptyWeek) cannot navigate weeks — redoing '
      'this week\'s layout on another week would duplicate the menu',
      () async {
        final vm = buildVm(startFromEmptyWeek: true);
        await vm.init();
        expect(vm.canNavigateWeeks, isFalse);
        vm.placeSelectedAt(DayOfWeek.wed);

        await vm.nextWeek();

        // Still on the original week, placement intact, no extra fetch.
        expect(vm.weekStart, _weekStart);
        expect(vm.placedCount, 1);
        verify(() => service.readWeek(any())).called(1);
      },
    );
  });

  // BUT-2362: with the per-meal choice on, the pool can hold dishes only some
  // meals can take, so "Placera resten automatiskt" must keep to those meals.
  group('Placera resten automatiskt keeps to the meals a dish is safe at '
      '(BUT-2362)', () {
    final nutDish = _nutDish('nutdish');
    final soup = _nutDish('soup', nuts: TriState.free);

    // The household reacts to nuts; only Thursday middag has nobody who does.
    Future<MealAllergenScope> thursdayScope(WeeklyMenuPlan _) async =>
        MealAllergenScope(
          household: const UserAllergenPreferences(
            trackedAllergens: {'nötter'},
            trackedDietary: {},
          ),
          byMeal: {
            (DayOfWeek.thu, MealSlot.middag): UserAllergenPreferences.none,
          },
        );

    Future<Map<String, DayOfWeek>> placed({required bool scopeOn}) async {
      when(
        () => service.distributeFromGeneratedMenu(
          generated: any(named: 'generated'),
          weekStart: any(named: 'weekStart'),
          existing: any(named: 'existing'),
          now: any(named: 'now'),
          dayPins: any(named: 'dayPins'),
          allowedAt: any(named: 'allowedAt'),
        ),
      ).thenAnswer(
        (inv) => realService.distributeFromGeneratedMenu(
          generated:
              inv.namedArguments[#generated] as Map<String, List<Recipe>>,
          weekStart: inv.namedArguments[#weekStart] as DateTime,
          existing: inv.namedArguments[#existing] as WeeklyMenuPlan?,
          now: _weekStart,
          dayPins: const [],
          allowedAt:
              inv.namedArguments[#allowedAt]
                  as bool Function(Recipe, DayOfWeek, MealSlot)?,
        ),
      );
      final vm = MenuPlacementViewModel(
        service: service,
        generated: {
          'middag': [nutDish, soup],
        },
        weekStart: _weekStart,
        readDislikes: () async => {},
        allergenScope: thursdayScope,
        allergenScopeOn: () => scopeOn,
      );
      await vm.init();
      vm.placeRemainingAutomatically();
      return {for (final e in vm.plan!.entries) e.recipeId: e.day};
    }

    test('a nut dish goes only where the person who cannot eat it is away, '
        'and a nut-free dish still takes the first day', () async {
      final days = await placed(scopeOn: true);

      expect(days['nutdish'], DayOfWeek.thu);
      expect(days['soup'], DayOfWeek.mon);
    });

    test('with the choice off, placement ignores the scope', () async {
      final days = await placed(scopeOn: false);

      expect(days['nutdish'], DayOfWeek.mon);
      expect(days['soup'], DayOfWeek.tue);
    });
  });

  // BUT-1625: "Placera resten automatiskt" runs the real distribution, so a
  // dislike moves a dish off a day the member is home onto a day they are
  // away.
  group('Placera resten automatiskt respects who is home (BUT-1625)', () {
    const kid = 'kid';
    const parent = 'parent';
    final onionDish = RecipeFactory.build(
      id: 'onion',
      title: 'Löksoppa',
      mealType: 'middag',
      ingredients: const ['1 gul lök, hackad'],
    );
    final plainDish = RecipeFactory.build(
      id: 'plain',
      title: 'Pasta',
      mealType: 'middag',
      ingredients: const ['400 g pasta'],
    );

    // Same delegation as the harness, but forwarding `dislikes`.
    void delegateWithDislikes() {
      when(
        () => service.distributeFromGeneratedMenu(
          generated: any(named: 'generated'),
          weekStart: any(named: 'weekStart'),
          existing: any(named: 'existing'),
          now: any(named: 'now'),
          dayPins: any(named: 'dayPins'),
          dislikes: any(named: 'dislikes'),
        ),
      ).thenAnswer(
        (inv) => realService.distributeFromGeneratedMenu(
          generated:
              inv.namedArguments[#generated] as Map<String, List<Recipe>>,
          weekStart: inv.namedArguments[#weekStart] as DateTime,
          existing: inv.namedArguments[#existing] as WeeklyMenuPlan?,
          now: _weekStart,
          dayPins: const [],
          dislikes: inv.namedArguments[#dislikes] as MealDislikes?,
        ),
      );
    }

    WeeklyMenuPlan weekWithKidAwayWednesday() => _plan().copyWith(
      presenceBySlot: {
        DayOfWeek.wed: {
          MealSlot.middag: [parent],
        },
      },
    );

    MenuPlacementViewModel buildWith(
      Future<Map<String, Set<String>>> Function() readDislikes,
    ) => MenuPlacementViewModel(
      service: service,
      generated: {
        'middag': [onionDish, plainDish],
      },
      weekStart: _weekStart,
      readDislikes: readDislikes,
    );

    Map<String, DayOfWeek> placedDays(MenuPlacementViewModel vm) => {
      for (final e in vm.plan!.entries) e.recipeId: e.day,
    };

    setUp(() {
      delegateWithDislikes();
      when(
        () => service.readWeek(any()),
      ).thenAnswer((_) async => _read(weekWithKidAwayWednesday()));
    });

    test('the disliked dish goes to the day the member is away', () async {
      final vm = buildWith(
        () async => {
          kid: {'lök'},
        },
      );
      await vm.init();

      vm.placeRemainingAutomatically();

      expect(placedDays(vm), {
        'onion': DayOfWeek.wed,
        'plain': DayOfWeek.mon,
      });
    });

    test('with no dislikes the same week fills in plain order', () async {
      final vm = buildWith(() async => {});
      await vm.init();

      vm.placeRemainingAutomatically();

      expect(placedDays(vm), {
        'onion': DayOfWeek.mon,
        'plain': DayOfWeek.tue,
      });
    });

    test('the roster is read again on every week load and the newest answer '
        'is used', () async {
      var calls = 0;
      final vm = buildWith(() async {
        calls++;
        return calls == 1
            ? <String, Set<String>>{}
            : {
                kid: {'lök'},
              };
      });
      await vm.init();
      expect(calls, 1);

      await vm.nextWeek();
      expect(calls, 2);
      vm.placeRemainingAutomatically();

      // Only the second load saw the dislike.
      expect(placedDays(vm)['onion'], DayOfWeek.wed);
    });
  });
}
