// HEM-HERO: what Hem shows above the library.

import 'package:fake_async/fake_async.dart';
import 'dart:async';
import 'package:clock/clock.dart';
import 'package:mocktail/mocktail.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../test_support/week_wish_fixtures.dart';
import '../../../test_support/pantry_rows.dart';

// Thursday 9 July 2026, evening.
final _thursday = DateTime(2026, 7, 9, 18);

WeeklyMenuPlanEntry _dinner(DayOfWeek day, String recipeId) =>
    WeeklyMenuPlanEntry.create(
      day: day,
      slot: MealSlot.middag,
      recipeId: recipeId,
      recipeTitle: 'Rätt $recipeId',
    );

WeeklyMenuPlan _plan(List<WeeklyMenuPlanEntry> entries) =>
    WeeklyMenuPlan.empty(userId: 'u1', date: _thursday).copyWith(
      entries: entries,
    );

Recipe _recipe(String id, {List<String>? ingredients}) {
  final builder = RecipeBuilder()
    ..id = id
    ..title = 'Recept $id';
  if (ingredients != null) builder.ingredients = ingredients;
  return builder.build();
}

Recipe _tagged(
  String id,
  TriState gluten, {
  int? minutes,
  TriState? vegetarian,
}) {
  final recipe =
      (RecipeBuilder()
            ..id = id
            ..title = 'Recept $id'
            ..withTagResult(
              TagResult(
                tags: const {},
                allergenStatus: {'gluten': gluten},
                dietaryStatus: {'vegetarisk': ?vegetarian},
                coverage: 1.0,
                generatedAt: DateTime(2026, 1, 1),
                generatorVersion: kTagGeneratorVersion,
                hasCoverageAnomaly: false,
              ),
            ))
          .build();
  recipe.core.timeMinutes = minutes;
  return recipe;
}

const _glutenAllergy = UserAllergenPreferences(
  trackedAllergens: {'gluten'},
  trackedDietary: {},
  includeUnknownInMenu: true,
);

HemViewModel _vm({
  required WeeklyMenuPlanRead Function() read,
  Map<String, Recipe> recipes = const {},
  List<String> pantry = const [],
  bool online = true,
  List<Recipe>? library,
  UserAllergenPreferences? prefs = UserAllergenPreferences.none,
}) => HemViewModel(
  readWeek: (_) async => read(),
  recipeById: (id) => recipes[id],
  pantry: () async => [for (final name in pantry) pantryRow(name)],
  isOnline: () => online,
  library: library == null ? null : () => library,
  householdPrefs: library == null ? null : () async => prefs,
);

WeeklyMenuPlanRead _emptyWeek() =>
    WeeklyMenuPlanRead(plan: _plan(const []), readFailed: false);

class _MockUserService extends Mock implements UserService {}

class _MockProfile extends Mock implements UserProfile {}

class _PlanService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _PlanRepo extends Mock implements WeeklyMenuPlanRepository {}

class _Users extends Mock implements UserService {}

void main() {
  setUpAll(() {
    registerFallbackValue(DateTime(2026));
    registerFallbackValue(
      WeeklyMenuPlan.empty(userId: 'u', date: DateTime(2026)),
    );
  });
  group('hemHeroEntry', () {
    test("today's dinner is tonight", () {
      final picked = hemHeroEntry(
        _plan([
          _dinner(DayOfWeek.fri, 'b'),
          _dinner(DayOfWeek.thu, 'a'),
        ]),
        _thursday,
      );
      expect(picked?.entry.recipeId, 'a');
      expect(picked?.isTonight, isTrue);
    });

    test('lunch today is not tonight; the next dinner is, by weekday', () {
      final plan = _plan([
        WeeklyMenuPlanEntry.create(
          day: DayOfWeek.thu,
          slot: MealSlot.lunch,
          recipeId: 'lunch',
          recipeTitle: 'Lunch',
        ),
        _dinner(DayOfWeek.sat, 'sat'),
        _dinner(DayOfWeek.fri, 'fri'),
      ]);
      final picked = hemHeroEntry(plan, _thursday);
      expect(picked?.entry.recipeId, 'fri');
      expect(picked?.isTonight, isFalse);
    });

    test('an earlier day is never picked', () {
      expect(
        hemHeroEntry(_plan([_dinner(DayOfWeek.mon, 'mon')]), _thursday),
        isNull,
      );
    });

    test('a plan for another week is never read as this week', () {
      final nextWeek = _thursday.add(const Duration(days: 7));
      expect(
        hemHeroEntry(_plan([_dinner(DayOfWeek.fri, 'x')]), nextWeek),
        isNull,
      );
    });
  });

  group('HemViewModel', () {
    test('starts loading, then shows tonight with its recipe', () async {
      final vm = _vm(
        read: () => WeeklyMenuPlanRead(
          plan: _plan([_dinner(DayOfWeek.thu, 'a')]),
          readFailed: false,
        ),
        recipes: {
          'a': _recipe('a', ingredients: ['400 g x']),
        },
        pantry: ['x'],
      );
      expect(vm.status, HemPlanStatus.loading);
      await withClock(Clock.fixed(_thursday), vm.load);
      expect(vm.status, HemPlanStatus.ready);
      expect(vm.hero?.isTonight, isTrue);
      expect(vm.hero?.recipe?.id, 'a');
      expect(vm.hero?.allInPantry, isTrue);
      expect(vm.fetchedAt, _thursday);
      vm.dispose();
    });

    test('a failed read is the error state, and a retry can recover', () async {
      var fail = true;
      final vm = _vm(
        read: () => WeeklyMenuPlanRead(
          plan: _plan([_dinner(DayOfWeek.thu, 'a')]),
          readFailed: fail,
        ),
      );
      await withClock(Clock.fixed(_thursday), vm.load);
      expect(vm.status, HemPlanStatus.failed);
      expect(vm.hero, isNull);

      fail = false;
      await withClock(Clock.fixed(_thursday), vm.load);
      expect(vm.status, HemPlanStatus.ready);
      expect(vm.hero?.entry?.recipeId, 'a');
      vm.dispose();
    });

    test('a plan read offline carries no fetch time of its own', () async {
      final vm = _vm(
        read: () => WeeklyMenuPlanRead(
          plan: _plan([_dinner(DayOfWeek.thu, 'a')]),
          readFailed: false,
        ),
        online: false,
      );
      await withClock(Clock.fixed(_thursday), vm.load);
      expect(vm.status, HemPlanStatus.ready);
      expect(vm.fetchedAt, isNull);
      vm.dispose();
    });

    test('a recipe the library cannot answer for still shows the plan, '
        'without a pantry claim', () async {
      final vm = _vm(
        read: () => WeeklyMenuPlanRead(
          plan: _plan([_dinner(DayOfWeek.thu, 'gone')]),
          readFailed: false,
        ),
        pantry: ['x'],
      );
      await withClock(Clock.fixed(_thursday), vm.load);
      expect(vm.hero?.recipe, isNull);
      expect(vm.hero?.entry?.recipeTitle, 'Rätt gone');
      expect(vm.hero?.allInPantry, isFalse);
      vm.dispose();
    });

    test('a planned dish with one item missing is not "allt i '
        'skafferiet"', () async {
      final vm = _vm(
        read: () => WeeklyMenuPlanRead(
          plan: _plan([_dinner(DayOfWeek.thu, 'a')]),
          readFailed: false,
        ),
        recipes: {
          'a': _recipe('a', ingredients: ['400 g x', '2 dl y']),
        },
        pantry: ['x'],
      );
      await withClock(Clock.fixed(_thursday), vm.load);
      expect(vm.hero?.recipe?.id, 'a');
      expect(vm.hero?.allInPantry, isFalse);
      vm.dispose();
    });

    test('an empty week has no hero without a library', () async {
      final vm = _vm(
        read: () => WeeklyMenuPlanRead(plan: _plan([]), readFailed: false),
      );
      await withClock(Clock.fixed(_thursday), vm.load);
      expect(vm.status, HemPlanStatus.ready);
      expect(vm.hero, isNull);
      vm.dispose();
    });

    test('the recipe arrives after the week: the hero gets it', () async {
      // The week is read before the library has loaded (cold start), then
      // the library fills in. The card must not stay title-only.
      final recipes = <String, Recipe>{};
      final vm = _vm(
        read: () => WeeklyMenuPlanRead(
          plan: _plan([_dinner(DayOfWeek.thu, 'a')]),
          readFailed: false,
        ),
        recipes: recipes,
        pantry: ['x'],
      );
      await withClock(Clock.fixed(_thursday), vm.load);
      expect(vm.hero?.entry?.recipeId, 'a');
      expect(vm.hero?.recipe, isNull);

      var notified = 0;
      vm.addListener(() => notified++);
      await vm.resolveRecipe();
      expect(notified, 0, reason: 'nothing to fill in yet');

      recipes['a'] = _recipe('a', ingredients: ['400 g x']);
      await vm.resolveRecipe();
      expect(vm.hero?.recipe?.id, 'a');
      expect(vm.hero?.isTonight, isTrue);
      expect(vm.hero?.allInPantry, isTrue);
      expect(notified, 1);

      await vm.resolveRecipe();
      expect(notified, 1, reason: 'a resolved hero is left alone');
      vm.dispose();
    });
  });

  group('hemHouseholdPrefs', () {
    final user = _MockUserService();
    Future<(UserAllergenPreferences, MenuPrefSource)> complete(
      OwnProfileReader _,
    ) async => (_glutenAllergy, MenuPrefSource.household);

    test('no profile loaded gives nothing', () async {
      when(() => user.currentUserProfile).thenReturn(null);
      expect(await hemHouseholdPrefs(user, resolve: complete), isNull);
    });

    test('a failing read gives nothing', () async {
      when(() => user.currentUserProfile).thenReturn(_MockProfile());
      expect(
        await hemHouseholdPrefs(user, resolve: (_) => throw StateError('x')),
        isNull,
      );
    });

    test('an incomplete roster gives nothing', () async {
      when(() => user.currentUserProfile).thenReturn(_MockProfile());
      expect(
        await hemHouseholdPrefs(
          user,
          resolve: (_) async =>
              (_glutenAllergy, MenuPrefSource.householdIncomplete),
        ),
        isNull,
      );
    });

    test('a complete household gives its preferences', () async {
      when(() => user.currentUserProfile).thenReturn(_MockProfile());
      expect(
        await hemHouseholdPrefs(user, resolve: complete),
        _glutenAllergy,
      );
    });
  });

  group('hemPrefsOrNull', () {
    test('an incomplete roster gives no preferences to suggest by', () {
      for (final source in MenuPrefSource.values) {
        final prefs = hemPrefsOrNull(_glutenAllergy, source);
        expect(
          prefs == null,
          source.isRosterIncomplete,
          reason: '$source',
        );
      }
    });
  });

  group('hemSuggestionPool', () {
    test('an allergy household gets only recipes proven free, even when it '
        'allows unknown in the menu', () {
      final pool = hemSuggestionPool([
        _tagged('free', TriState.free),
        _tagged('contains', TriState.contains),
        _tagged('unknown', TriState.unknown),
        _recipe('untagged'),
      ], _glutenAllergy);
      expect(pool.map((r) => r.id), ['free']);
    });

    test('a household without a requirement may be suggested anything', () {
      final pool = hemSuggestionPool([
        _recipe('b'),
        _recipe('a'),
      ], UserAllergenPreferences.none);
      expect(pool.map((r) => r.id), ['a', 'b']);
    });

    test('a dietary requirement counts unknown as unsafe too', () {
      const vegetarian = UserAllergenPreferences(
        trackedAllergens: {},
        trackedDietary: {'vegetarisk'},
        includeUnknownInMenu: true,
      );
      final pool = hemSuggestionPool([
        _tagged('free', TriState.free, vegetarian: TriState.free),
        _tagged('contains', TriState.free, vegetarian: TriState.contains),
        _tagged('unknown', TriState.free, vegetarian: TriState.unknown),
        _recipe('untagged'),
      ], vegetarian);
      expect(pool.map((r) => r.id), ['free']);
    });

    test('45 minutes is still quick, 46 is not', () {
      final pool = hemSuggestionPool([
        _tagged('edge', TriState.free, minutes: 45),
        _tagged('over', TriState.free, minutes: 46),
      ], _glutenAllergy);
      expect(pool.map((r) => r.id), ['edge']);
    });

    test('quick dishes come alone when there are any', () {
      final pool = hemSuggestionPool([
        _tagged('slow', TriState.free, minutes: 90),
        _tagged('quick', TriState.free, minutes: 30),
      ], _glutenAllergy);
      expect(pool.map((r) => r.id), ['quick']);
    });
  });

  group('HemViewModel suggestion (row 3)', () {
    test('an empty week suggests a safe library recipe', () async {
      final vm = _vm(
        read: _emptyWeek,
        library: [
          _tagged('contains', TriState.contains),
          _tagged('free', TriState.free),
        ],
        prefs: _glutenAllergy,
      );
      await withClock(Clock.fixed(_thursday), vm.load);
      expect(vm.hero?.isSuggestion, isTrue);
      expect(vm.hero?.isTonight, isFalse);
      expect(vm.hero?.recipe?.id, 'free');
      expect(vm.canSwapSuggestion, isFalse);
      vm.dispose();
    });

    test(
      'nothing is suggested when the household cannot be resolved',
      () async {
        final vm = _vm(
          read: _emptyWeek,
          library: [_tagged('free', TriState.free)],
          prefs: null,
        );
        await withClock(Clock.fixed(_thursday), vm.load);
        expect(vm.hero, isNull);
        vm.dispose();
      },
    );

    test('nothing is suggested when no recipe is safe', () async {
      final vm = _vm(
        read: _emptyWeek,
        library: [_tagged('unknown', TriState.unknown)],
        prefs: _glutenAllergy,
      );
      await withClock(Clock.fixed(_thursday), vm.load);
      expect(vm.hero, isNull);
      vm.dispose();
    });

    test('a planned dinner wins over a suggestion', () async {
      final vm = _vm(
        read: () => WeeklyMenuPlanRead(
          plan: _plan([_dinner(DayOfWeek.thu, 'a')]),
          readFailed: false,
        ),
        recipes: {'a': _recipe('a')},
        library: [_recipe('a'), _recipe('b')],
      );
      await withClock(Clock.fixed(_thursday), vm.load);
      expect(vm.hero?.isSuggestion, isFalse);
      expect(vm.hero?.isTonight, isTrue);
      vm.dispose();
    });

    test(
      'a library that lands after the week still gets a suggestion',
      () async {
        final library = <Recipe>[];
        final vm = HemViewModel(
          readWeek: (_) async => _emptyWeek(),
          recipeById: (_) => null,
          pantry: () async => const [],
          isOnline: () => true,
          library: () => library,
          householdPrefs: () async => UserAllergenPreferences.none,
        );
        await withClock(Clock.fixed(_thursday), vm.load);
        expect(vm.hero, isNull);
        library.add(_recipe('late'));
        await withClock(Clock.fixed(_thursday), vm.resolveRecipe);
        expect(vm.hero?.recipe?.id, 'late');
        vm.dispose();
      },
    );

    test('the same dish all day, another tomorrow', () async {
      final vm = _vm(
        read: _emptyWeek,
        library: [_recipe('a'), _recipe('b'), _recipe('c')],
      );
      await withClock(Clock.fixed(_thursday), vm.load);
      final today = vm.hero?.recipe?.id;
      await withClock(
        Clock.fixed(_thursday.add(const Duration(hours: 2))),
        vm.load,
      );
      expect(vm.hero?.recipe?.id, today);
      await withClock(
        Clock.fixed(_thursday.add(const Duration(days: 1))),
        vm.load,
      );
      expect(vm.hero?.recipe?.id, isNot(today));
      vm.dispose();
    });

    test('"Byt förslag" steps through the safe pool', () async {
      final vm = _vm(
        read: _emptyWeek,
        library: [_recipe('a'), _recipe('b'), _recipe('c')],
      );
      await withClock(Clock.fixed(_thursday), vm.load);
      expect(vm.canSwapSuggestion, isTrue);
      final seen = <String?>{vm.hero?.recipe?.id};
      await withClock(Clock.fixed(_thursday), vm.nextSuggestion);
      seen.add(vm.hero?.recipe?.id);
      await withClock(Clock.fixed(_thursday), vm.nextSuggestion);
      seen.add(vm.hero?.recipe?.id);
      expect(seen, {'a', 'b', 'c'});
      vm.dispose();
    });
  });

  test('hemReplaceDish: the reversed swap puts the old dish back with its '
      'swapped rows', () async {
    const swap = EntryVariant(
      kind: EntryVariantKind.swap,
      ingredientIndex: 0,
      lineHash: 'h',
      chosen: '2 dl havregrädde',
    );
    final entry = _dinner(
      DayOfWeek.thu,
      'cur',
    ).copyWith(variants: const [swap]);
    final real = WeeklyMenuPlanService(
      repository: _PlanRepo(),
      userService: _Users(),
    );
    final plans = _PlanService();
    var stored = _plan([entry]);
    when(() => plans.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: stored, readFailed: false),
    );
    when(
      () => plans.replaceEntryRecipe(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
        variants: any(named: 'variants'),
      ),
    ).thenAnswer(
      (inv) => real.replaceEntryRecipe(
        plan: inv.namedArguments[#plan] as WeeklyMenuPlan,
        entryId: inv.namedArguments[#entryId] as String,
        recipeId: inv.namedArguments[#recipeId] as String,
        recipeTitle: inv.namedArguments[#recipeTitle] as String,
        recipeImageUrl: inv.namedArguments[#recipeImageUrl] as String?,
        variants: inv.namedArguments[#variants] as List<EntryVariant>,
      ),
    );
    when(() => plans.save(any())).thenAnswer((inv) async {
      stored = inv.positionalArguments.first as WeeklyMenuPlan;
    });
    Future<void> write(HemDishSwap s) =>
        hemReplaceDish(plans, s, recipeById: (_) => null, profile: () => null);
    final change = hemDishSwapTo(
      stored.weekStartDate,
      entry,
      _tagged('new', TriState.free),
    );

    await write(change);
    expect(stored.entries.single.variants, isEmpty, reason: 'premise');
    await write(change.reversed);

    expect(stored.entries.single.recipeId, 'cur');
    expect(stored.entries.single.variants, const [swap]);
  });

  group('HemViewModel "Byt rätt" with a cook (del 7)', () {
    const kid = HouseholdRosterMember(
      memberId: 'kid',
      type: HouseholdMemberType.profile,
      displayName: 'Elsa',
      isMinor: true,
    );
    final adult = HouseholdRosterMember.fromUser(
      userId: 'adult',
      displayName: 'Erik',
    );

    ({HemViewModel vm, List<HemDishSwap> swaps, List<int> reads}) build(
      String? cookId,
      List<Recipe> library, {
      UserAllergenPreferences prefs = UserAllergenPreferences.none,
      bool rosterUnread = false,
    }) {
      final swaps = <HemDishSwap>[];
      final reads = <int>[];
      final entry = _dinner(DayOfWeek.thu, 'cur').withCook(cookId);
      final vm = HemViewModel(
        readWeek: (_) async =>
            WeeklyMenuPlanRead(plan: _plan([entry]), readFailed: false),
        recipeById: (_) => null,
        pantry: () async => const [],
        isOnline: () => true,
        library: () => library,
        householdPrefs: () async => prefs,
        replaceDish: (swap) async {
          swaps.add(swap);
          return HemDishWrite.saved;
        },
        householdRoster: () async {
          reads.add(1);
          return rosterUnread ? null : [kid, adult];
        },
      );
      return (vm: vm, swaps: swaps, reads: reads);
    }

    Future<Set<String>> swapTargets(
      HemViewModel vm,
      List<HemDishSwap> swaps,
    ) async {
      for (var i = 0; i < 6; i++) {
        final result = await withClock(
          Clock.fixed(_thursday),
          vm.swapPlannedDish,
        );
        expect(result.status, HemSwapStatus.swapped);
      }
      return {for (final s in swaps) s.to.recipeId};
    }

    test('a child cook is offered only dishes of at most 30 minutes', () async {
      final h = build('kid', [
        _tagged('cur', TriState.free, minutes: 20),
        _tagged('q20', TriState.free, minutes: 20),
        _tagged('q30', TriState.free, minutes: 30),
        _tagged('s31', TriState.free, minutes: 31),
        _tagged('s40', TriState.free, minutes: 40),
        _tagged('none', TriState.free),
      ]);
      await withClock(Clock.fixed(_thursday), h.vm.load);
      expect(h.vm.canSwapDish, isTrue);
      expect(await swapTargets(h.vm, h.swaps), {'q20', 'q30'});
      expect(h.reads, hasLength(1), reason: 'one roster read per load');
      h.vm.dispose();
    });

    // Accepted (BUT-2729): `readHouseholdRoster` answers null as soon as one
    // of two households is unread. It is about cooking time, never allergens.
    test('a child cook while the roster is unread is offered the whole safe '
        'pool', () async {
      final h = build(
        'kid',
        [
          _tagged('cur', TriState.free, minutes: 20),
          _tagged('q20', TriState.free, minutes: 20),
          _tagged('s40', TriState.free, minutes: 40),
          _tagged('glutenQuick', TriState.contains, minutes: 15),
        ],
        prefs: _glutenAllergy,
        rosterUnread: true,
      );
      await withClock(Clock.fixed(_thursday), h.vm.load);
      expect(await swapTargets(h.vm, h.swaps), {'q20', 's40'});
      h.vm.dispose();
    });

    test('no quick safe dish for a child cook: no swap, no slower fallback, '
        'and the allergen filter still holds', () async {
      final h = build('kid', [
        _tagged('cur', TriState.free, minutes: 20),
        _tagged('glutenQuick', TriState.contains, minutes: 15),
        _tagged('slowFree', TriState.free, minutes: 40),
      ], prefs: _glutenAllergy);
      await withClock(Clock.fixed(_thursday), h.vm.load);
      expect(h.vm.canSwapDish, isFalse);
      final result = await withClock(
        Clock.fixed(_thursday),
        h.vm.swapPlannedDish,
      );
      expect(result.status, HemSwapStatus.unchanged);
      expect(h.swaps, isEmpty);
      h.vm.dispose();
    });

    test('an adult cook, or no cook, is offered the whole safe pool', () async {
      final library = [
        _tagged('cur', TriState.free, minutes: 20),
        _tagged('q20', TriState.free, minutes: 20),
        _tagged('s40', TriState.free, minutes: 40),
      ];
      for (final cook in ['adult', null]) {
        final h = build(cook, library);
        await withClock(Clock.fixed(_thursday), h.vm.load);
        expect(h.vm.canSwapDish, isTrue, reason: '$cook');
        expect(
          await swapTargets(h.vm, h.swaps),
          {'q20', 's40'},
          reason: '$cook',
        );
        expect(
          h.reads,
          hasLength(cook == null ? 0 : 1),
          reason: 'the roster is read only for a dish with a cook',
        );
        h.vm.dispose();
      }
    });
  });

  group('HemViewModel "Byt rätt" keeps the week\'s wish (BUT-2628)', () {
    Future<({HemViewModel vm, List<HemDishSwap> swaps, List<DateTime> weeks})>
    build(String wish, List<Recipe> library) async {
      final lexicon = await const CodeLexiconProvider().load();
      final swaps = <HemDishSwap>[];
      final weeks = <DateTime>[];
      final vm = HemViewModel(
        readWeek: (_) async => WeeklyMenuPlanRead(
          plan: _plan([_dinner(DayOfWeek.thu, 'cur')]),
          readFailed: false,
        ),
        recipeById: (_) => null,
        pantry: () async => const [],
        isOnline: () => true,
        library: () => library,
        householdPrefs: () async => UserAllergenPreferences.none,
        replaceDish: (swap) async {
          swaps.add(swap);
          return HemDishWrite.saved;
        },
        weekWish: (week) async {
          weeks.add(week);
          return WeekWish([MenuConstraintParser.parse(wish, lexicon)]);
        },
      );
      await withClock(Clock.fixed(_thursday), vm.load);
      return (vm: vm, swaps: swaps, weeks: weeks);
    }

    test('"utan nötter": every swap lands on the nut-free dish', () async {
      final h = await build('utan nötter', [
        wishRecipe('cur'),
        cashewWok(),
        safeVeg(),
      ]);
      expect(h.weeks, [_plan(const []).weekStartDate]);

      for (var i = 0; i < 4; i++) {
        await withClock(Clock.fixed(_thursday), h.vm.swapPlannedDish);
      }

      expect({for (final s in h.swaps) s.to.recipeId}, {'safe'});
      h.vm.dispose();
    });

    test('a wish made after Hem was loaded holds at the next swap', () async {
      final lexicon = await const CodeLexiconProvider().load();
      var wish = WeekWish.none;
      final swaps = <HemDishSwap>[];
      final vm = HemViewModel(
        readWeek: (_) async => WeeklyMenuPlanRead(
          plan: _plan([_dinner(DayOfWeek.thu, 'cur')]),
          readFailed: false,
        ),
        recipeById: (_) => null,
        pantry: () async => const [],
        isOnline: () => true,
        library: () => [wishRecipe('cur'), cashewWok()],
        householdPrefs: () async => UserAllergenPreferences.none,
        replaceDish: (swap) async {
          swaps.add(swap);
          return HemDishWrite.saved;
        },
        weekWish: (_) async => wish,
      );
      await withClock(Clock.fixed(_thursday), vm.load);
      expect(vm.canSwapDish, isTrue, reason: 'premise: no wish yet');

      wish = WeekWish([MenuConstraintParser.parse('utan nötter', lexicon)]);
      await withClock(Clock.fixed(_thursday), vm.swapPlannedDish);

      expect(swaps, isEmpty);
      vm.dispose();
    });

    test('only the cashew wok to swap to: no swap is offered', () async {
      final h = await build('utan nötter', [wishRecipe('cur'), cashewWok()]);

      expect(h.vm.canSwapDish, isFalse);
      final result = await withClock(
        Clock.fixed(_thursday),
        h.vm.swapPlannedDish,
      );
      expect(result.status, HemSwapStatus.unchanged);
      expect(h.swaps, isEmpty);
      h.vm.dispose();
    });

    test(
      '"vegetariskt, max 30 min" swaps to no meat and nothing slow',
      () async {
        final h = await build('vegetariskt, max 30 min', [
          wishRecipe('cur'),
          meatDish(),
          slowVeg(),
          safeVeg(),
        ]);

        for (var i = 0; i < 4; i++) {
          await withClock(Clock.fixed(_thursday), h.vm.swapPlannedDish);
        }

        expect({for (final s in h.swaps) s.to.recipeId}, {'safe'});
        h.vm.dispose();
      },
    );
  });

  test('a week saved elsewhere is read again, once for a burst', () {
    fakeAsync((async) {
      final saved = StreamController<void>.broadcast();
      var reads = 0;
      final vm = HemViewModel(
        readWeek: (_) async {
          reads++;
          return _emptyWeek();
        },
        recipeById: (_) => null,
        pantry: () async => const [],
        isOnline: () => true,
        weekSaved: saved.stream,
      );
      saved.add(null);
      async.elapse(const Duration(seconds: 2));
      expect(reads, 0, reason: 'nothing is read before the first load');

      vm.load();
      async.flushMicrotasks();
      saved
        ..add(null)
        ..add(null);
      async.elapse(const Duration(seconds: 2));
      expect(reads, 2);
      vm.dispose();
      saved.close();
    });
  });
}
