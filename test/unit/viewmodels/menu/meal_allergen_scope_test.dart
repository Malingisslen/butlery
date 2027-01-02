/// BUT-2362: the per-meal allergen scope — which allergens a dish has to
/// avoid at each meal, and the generator seam that keeps a dish some meal
/// can still take in the pool.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';
import 'package:butlery/viewmodels/menu/trip_overlay.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/service_mocks.dart';
import '../../../test_support/base_unit_test.dart';

Recipe _dish(
  String id, {
  Map<String, TriState> allergen = const {},
  String mealType = 'Middag',
}) {
  final base = RecipeFactory.build(id: id, title: id, mealType: mealType);
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: allergen,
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
const _nothing = UserAllergenPreferences.none;

final _nutDish = _dish('nuts', allergen: {'nötter': TriState.contains});
final _safeDish = _dish('safe', allergen: {'nötter': TriState.free});

class _MockRoster extends Mock implements HouseholdRosterService {}

class _MockHouseholdRepo extends Mock implements HouseholdRepository {}

class _MockPermission extends Mock implements PermissionService {}

class _MockUsers extends Mock implements UserService {}

/// A real in-memory stand-in for the household: [hasHousehold] and the
/// whole-household read are switchable, and the per-meal read records every
/// call so the test can count how many distinct away sets were resolved.
class _FakeHousehold extends Fake implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => hasHousehold;

  @override
  bool get groupsUnknown => false;

  _FakeHousehold({required this.everyone});

  final UserAllergenPreferences everyone;
  bool inHousehold = true;
  bool wholeReadThrows = false;
  bool wholeReadDegraded = false;
  int? mealReadThrowsOnCall;
  bool mealReadDegraded = false;
  int mealReads = 0;

  static const accountPrefs = {
    'u1': UserAllergenPreferences(
      trackedAllergens: {'selleri'},
      trackedDietary: {},
    ),
    'u2': UserAllergenPreferences(
      trackedAllergens: {'mjölk'},
      trackedDietary: {},
    ),
    'teen': UserAllergenPreferences(
      trackedAllergens: {'jordnötter'},
      trackedDietary: {},
    ),
  };

  @override
  bool get hasHousehold => inHousehold;

  @override
  List<String> getHouseholdMemberIds() => ['u1', 'u2'];

  @override
  Future<HouseholdAllergenAggregate> aggregateAllergenPreferences() async {
    if (wholeReadThrows) throw StateError('household unreadable');
    if (wholeReadDegraded) {
      return HouseholdAllergenAggregate.degraded(
        preferences: everyone,
        missingMemberIds: const ['u2'],
      );
    }
    return HouseholdAllergenAggregate.complete(everyone);
  }

  @override
  Future<HouseholdAllergenAggregate> aggregateAllergenPreferencesFor(
    Set<String> memberIds,
  ) async {
    mealReads++;
    if (mealReads == mealReadThrowsOnCall) throw StateError('profile read');
    if (mealReadDegraded) {
      // What the real service answers when a member's profile cannot be
      // read: their allergens widened with the floor, roster incomplete.
      return HouseholdAllergenAggregate.degraded(
        preferences: HouseholdService.widenWithSafetyFloor(
          UserAllergenPreferences(
            trackedAllergens: {
              for (final id in memberIds)
                ...?accountPrefs[id]?.trackedAllergens,
            },
            trackedDietary: const {},
          ),
        ),
        missingMemberIds: memberIds.toList(),
      );
    }
    return HouseholdAllergenAggregate.complete(
      UserAllergenPreferences(
        trackedAllergens: {
          for (final id in memberIds) ...?accountPrefs[id]?.trackedAllergens,
        },
        trackedDietary: const {},
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MealAllergenScope', () {
    // The kid who reacts to nuts is away at Tuesday middag only.
    final scope = MealAllergenScope(
      household: _nuts,
      byMeal: {(DayOfWeek.tue, MealSlot.middag): _nothing},
    );

    test('a meal with someone away follows the people still home', () {
      expect(scope.safeAt(_nutDish, DayOfWeek.tue, MealSlot.middag), isTrue);
    });

    test('every other meal follows the whole household', () {
      expect(scope.safeAt(_nutDish, DayOfWeek.mon, MealSlot.middag), isFalse);
      expect(scope.safeAt(_nutDish, DayOfWeek.tue, MealSlot.lunch), isFalse);
    });

    test('knownPrefsAt answers for a meal that was read also when the '
        'household was not', () {
      final scope = MealAllergenScope(
        household: _nuts,
        byMeal: {(DayOfWeek.tue, MealSlot.middag): _nothing},
        isComplete: false,
      );

      expect(scope.knownPrefsAt(DayOfWeek.tue, MealSlot.middag), _nothing);
      expect(scope.knownPrefsAt(DayOfWeek.wed, MealSlot.middag), isNull);
      expect(scope.knownPrefsAt(DayOfWeek.tue, MealSlot.ovrigt), isNull);
    });

    test('övrigt follows the whole household on every day', () {
      final ovrigtScope = MealAllergenScope(
        household: _nuts,
        byMeal: {(DayOfWeek.tue, MealSlot.ovrigt): _nothing},
      );
      expect(
        ovrigtScope.safeAt(_nutDish, DayOfWeek.tue, MealSlot.ovrigt),
        isFalse,
      );
    });

    test('safeAtSomeMeal looks only from fromDay on, and never at övrigt', () {
      expect(scope.safeAtSomeMeal(_nutDish, MealSlot.middag), isTrue);
      expect(
        scope.safeAtSomeMeal(
          _nutDish,
          MealSlot.middag,
          fromDay: DayOfWeek.wed,
        ),
        isFalse,
      );
      expect(scope.safeAtSomeMeal(_nutDish, MealSlot.ovrigt), isFalse);
      expect(scope.safeAtSomeMeal(_safeDish, MealSlot.ovrigt), isTrue);
    });

    test(
      'an unknown allergen status is judged as menu generation judges it',
      () {
        final unknown = _dish(
          'unknown',
          allergen: {'nötter': TriState.unknown},
        );
        final cautious = MealAllergenScope(
          household: const UserAllergenPreferences(
            trackedAllergens: {'nötter'},
            trackedDietary: {},
            includeUnknownInMenu: false,
          ),
        );
        final lenient = MealAllergenScope(
          household: const UserAllergenPreferences(
            trackedAllergens: {'nötter'},
            trackedDietary: {},
            includeUnknownInMenu: true,
          ),
        );
        expect(cautious.safeForHousehold(unknown), isFalse);
        expect(lenient.safeForHousehold(unknown), isTrue);
      },
    );

    test('entryVerdicts marks the entries someone at that meal cannot eat, '
        'and a recipe it cannot find is unchecked', () {
      final week = WeeklyMenuPlan.empty(
        userId: 'u1',
        date: DateTime(2026, 3, 2),
      );
      final onTue = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.tue,
        slot: MealSlot.middag,
        recipeId: 'nuts',
        recipeTitle: 'nuts',
      );
      final onMon = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'nuts',
        recipeTitle: 'nuts',
      );
      final gone = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.wed,
        slot: MealSlot.middag,
        recipeId: 'deleted',
        recipeTitle: 'deleted',
      );
      final plan = week.copyWith(entries: [onTue, onMon, gone]);

      final verdicts = scope.entryVerdicts(
        plan,
        (id) => id == 'nuts' ? _nutDish : null,
      );

      expect(verdicts.unsafe, {onMon.id});
      expect(verdicts.unchecked, {gone.id});
    });

    test('somebody whose allergens could not be read leaves every dish and '
        'box unchecked', () {
      final onMon = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'safe',
        recipeTitle: 'safe',
      );
      final plan =
          WeeklyMenuPlan.empty(
            userId: 'u1',
            date: DateTime(2026, 3, 2),
          ).copyWith(
            entries: [onMon],
            lunchboxes: {
              for (final slot in MealSlot.values)
                (day: DayOfWeek.wed, slot: slot): const Lunchbox(
                  source: LunchboxSource.prepDay,
                  recipeId: 'safe',
                ),
            },
          );
      MealAllergenScope scope({required bool isComplete}) => MealAllergenScope(
        household: _nuts,
        isComplete: isComplete,
      );

      expect(
        scope(
          isComplete: true,
        ).householdVerdicts(plan, (_) => _safeDish).unchecked,
        isEmpty,
      );
      expect(
        scope(
          isComplete: true,
        ).lunchboxVerdicts(plan, (_) => _safeDish).unjudged,
        isEmpty,
      );
      final guess = scope(isComplete: false);
      expect(guess.householdVerdicts(plan, (_) => _safeDish).unchecked, {
        onMon.id,
      });
      expect(guess.lunchboxVerdicts(plan, (_) => _safeDish).unjudged, {
        for (final slot in MealSlot.values) (day: DayOfWeek.wed, slot: slot),
      });
    });

    test('a recipe it cannot find is not marked when nobody avoids '
        'anything', () {
      final plan =
          WeeklyMenuPlan.empty(
            userId: 'u1',
            date: DateTime(2026, 3, 2),
          ).copyWith(
            entries: [
              WeeklyMenuPlanEntry.create(
                day: DayOfWeek.wed,
                slot: MealSlot.middag,
                recipeId: 'deleted',
                recipeTitle: 'deleted',
              ),
            ],
          );

      final verdicts = MealAllergenScope(
        household: UserAllergenPreferences.none,
      ).entryVerdicts(plan, (_) => null);

      expect(verdicts.unchecked, isEmpty);
    });

    group('a dish whose allergen is unknown', () {
      final unknownDish = _dish(
        'unknown',
        allergen: {'nötter': TriState.unknown},
      );
      final monEntry = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'unknown',
        recipeTitle: 'unknown',
      );
      final plan = WeeklyMenuPlan.empty(
        userId: 'u1',
        date: DateTime(2026, 3, 2),
      ).copyWith(entries: [monEntry]);

      MealAllergenScope scopeWith({required bool includeUnknown}) =>
          MealAllergenScope(
            household: UserAllergenPreferences(
              trackedAllergens: const {'nötter'},
              trackedDietary: const {},
              includeUnknownInMenu: includeUnknown,
            ),
          );

      test('is unchecked, not unsafe, when unknown dishes are left out', () {
        final verdicts = scopeWith(
          includeUnknown: false,
        ).entryVerdicts(plan, (_) => unknownDish);

        expect(verdicts.unchecked, {monEntry.id});
        expect(verdicts.unsafe, isEmpty);
      });

      test('is unchecked also when the menu may suggest unknown dishes', () {
        final verdicts = scopeWith(
          includeUnknown: true,
        ).entryVerdicts(plan, (_) => unknownDish);

        expect(verdicts.unchecked, {monEntry.id});
        expect(verdicts.unsafe, isEmpty);
      });

      test(
        'is still refused by placement when unknown dishes are left out',
        () {
          expect(
            scopeWith(
              includeUnknown: false,
            ).safeAt(unknownDish, DayOfWeek.mon, MealSlot.middag),
            isFalse,
          );
          expect(
            scopeWith(
              includeUnknown: true,
            ).safeAt(unknownDish, DayOfWeek.mon, MealSlot.middag),
            isTrue,
          );
        },
      );

      test(
        'a contains dish stays unsafe whatever the unknown setting says',
        () {
          final nutEntry = WeeklyMenuPlanEntry.create(
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'nuts',
            recipeTitle: 'nuts',
          );
          final nutPlan = plan.copyWith(entries: [nutEntry]);

          for (final includeUnknown in [false, true]) {
            final verdicts = scopeWith(
              includeUnknown: includeUnknown,
            ).entryVerdicts(nutPlan, (_) => _nutDish);

            expect(verdicts.unsafe, {nutEntry.id});
            expect(verdicts.unchecked, isEmpty);
          }
        },
      );
    });
  });

  group('MenuGenerator.mealScopedIds (BUT-2362)', () {
    setUpAll(() => TestServiceLocator.initialize());
    tearDownAll(() => TestServiceLocator.reset());

    MenuGenerator generator() {
      final users = MockUserService();
      stubOwnPreferences(users, _nuts, useHouseholdAllergens: false);
      final recipes = MockUnifiedRecipeService()
        ..setRecipeState(isInitialized: true, recipes: [_safeDish, _nutDish]);
      return MenuGenerator(
        menuService: MockMenuService(),
        recipeService: recipes,
        userService: users,
        filterByAllergens: true,
      );
    }

    test('without a source the pool is the household-safe pool', () async {
      final pool = await generator().getAvailableRecipesAsync();
      expect(pool.map((r) => r.id), ['safe']);
    });

    test('a dish the source says some meal can take stays in the pool, and '
        'the source is only shown what the household filter removed', () async {
      final g = generator();
      List<String>? asked;
      g.mealScopedIds = (removed) async {
        asked = removed.map((r) => r.id).toList();
        return {'nuts'};
      };

      final pool = await g.getAvailableRecipesAsync();

      expect(asked, ['nuts']);
      expect(pool.map((r) => r.id), ['safe', 'nuts']);
    });

    test(
      'an id the source returns that was never removed adds nothing',
      () async {
        final g = generator()..mealScopedIds = (_) async => {'other'};
        final pool = await g.getAvailableRecipesAsync();
        expect(pool.map((r) => r.id), ['safe']);
      },
    );

    test('a source that throws keeps the household-safe pool', () async {
      final g = generator()
        ..mealScopedIds = (_) async => throw StateError('offline');
      final pool = await g.getAvailableRecipesAsync();
      expect(pool.map((r) => r.id), ['safe']);
    });
  });

  group('MealAllergenScope lunchboxes (BUT-2486)', () {
    const milk = UserAllergenPreferences(
      trackedAllergens: {'mjölk'},
      trackedDietary: {},
    );
    final milkDish = _dish('milk', allergen: {'mjölk': TriState.contains});
    // Free of both allergens in play, so it passes every filter below.
    final plainDish = _dish(
      'plain',
      allergen: {'nötter': TriState.free, 'mjölk': TriState.free},
    );

    WeeklyMenuPlan week({
      Map<BoxSlot, Lunchbox> boxes = const {},
      List<WeeklyMenuPlanEntry> entries = const [],
    }) => WeeklyMenuPlan.empty(
      userId: 'u1',
      date: DateTime(2026, 3, 2),
    ).copyWith(entries: entries, lunchboxes: boxes);

    test('a dish a scoped meal\'s own eater cannot eat is unsafe, not '
        'unchecked, when unknown dishes are left out', () {
      // The household tracks nuts only; the Monday middag's eaters track
      // milk. Only the meal's own prefs see the milk.
      final strictMilk = milk.copyWith(includeUnknownInMenu: false);
      final strictNuts = _nuts.copyWith(includeUnknownInMenu: false);
      final entry = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'milk',
        recipeTitle: 'milk',
      );
      final scope = MealAllergenScope(
        household: strictNuts,
        byMeal: {(DayOfWeek.mon, MealSlot.middag): strictMilk},
      );

      final verdicts = scope.entryVerdicts(
        week(entries: [entry]),
        (_) => milkDish,
      );

      expect(verdicts.unsafe, {entry.id});
      expect(verdicts.unchecked, isEmpty);
    });

    test('a box with no takers entry follows the household', () {
      final scope = MealAllergenScope(household: _nuts);
      expect(scope.safeForLunchbox(_nutDish, DayOfWeek.mon), isFalse);
      expect(scope.safeForLunchbox(plainDish, DayOfWeek.mon), isTrue);
    });

    test('takers who stand alone are judged by their own allergens only; '
        'the household\'s are ignored', () {
      final scope = MealAllergenScope(
        household: _nuts,
        byLunchbox: {
          BoxSlots.lunch(DayOfWeek.mon): const LunchboxTakerPrefs(
            milk,
            alone: true,
          ),
        },
      );

      expect(scope.safeForLunchbox(_nutDish, DayOfWeek.mon), isTrue);
      expect(scope.safeForLunchbox(milkDish, DayOfWeek.mon), isFalse);
      // Another day has no takers entry and still follows the household.
      expect(scope.safeForLunchbox(_nutDish, DayOfWeek.tue), isFalse);
    });

    test('takers who do not stand alone must pass the household AND their '
        'own allergens', () {
      final scope = MealAllergenScope(
        household: _nuts,
        byLunchbox: {
          BoxSlots.lunch(DayOfWeek.mon): const LunchboxTakerPrefs(
            milk,
            alone: false,
          ),
        },
      );

      expect(scope.safeForLunchbox(_nutDish, DayOfWeek.mon), isFalse);
      expect(scope.safeForLunchbox(milkDish, DayOfWeek.mon), isFalse);
      expect(scope.safeForLunchbox(plainDish, DayOfWeek.mon), isTrue);
    });

    test('a taker\'s allergen still flags when the household filter tracks '
        'nothing', () {
      final scope = MealAllergenScope(
        household: _nothing,
        byLunchbox: {
          BoxSlots.lunch(DayOfWeek.mon): const LunchboxTakerPrefs(
            milk,
            alone: false,
          ),
        },
      );

      expect(scope.safeForLunchbox(milkDish, DayOfWeek.mon), isFalse);
      expect(scope.safeForLunchbox(_nutDish, DayOfWeek.mon), isTrue);
    });

    test('same-week leftovers are judged by the middag they follow', () {
      final plan = week(
        boxes: {
          BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
            source: LunchboxSource.leftovers,
            fromDay: DayOfWeek.mon,
          ),
        },
        entries: [
          WeeklyMenuPlanEntry.create(
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'milk',
            recipeTitle: 'milk',
          ),
        ],
      );
      final scope = MealAllergenScope(
        household: _nothing,
        byLunchbox: {
          BoxSlots.lunch(DayOfWeek.tue): const LunchboxTakerPrefs(
            milk,
            alone: true,
          ),
        },
      );

      final verdicts = scope.lunchboxVerdicts(
        plan,
        (id) => id == 'milk' ? milkDish : null,
      );

      expect(verdicts.unsafe, {BoxSlots.lunch(DayOfWeek.tue)});
      expect(verdicts.unjudged, isEmpty);
    });

    test('a safe box is in neither set, an unknown recipe or a leftovers box '
        'with no middag is unjudged and never unsafe', () {
      final plan = week(
        boxes: {
          BoxSlots.lunch(DayOfWeek.mon): const Lunchbox(
            source: LunchboxSource.prepDay,
            recipeId: 'plain',
          ),
          BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
            source: LunchboxSource.suggestion,
            recipeId: 'deleted',
          ),
          BoxSlots.lunch(DayOfWeek.wed): const Lunchbox(
            source: LunchboxSource.leftovers,
            fromDay: DayOfWeek.tue,
          ),
          BoxSlots.lunch(DayOfWeek.thu): const Lunchbox(
            source: LunchboxSource.prepDay,
          ),
          BoxSlots.lunch(DayOfWeek.fri): const Lunchbox(
            source: LunchboxSource.prepDay,
            recipeId: 'nuts',
          ),
        },
      );
      final scope = MealAllergenScope(household: _nuts);

      final verdicts = scope.lunchboxVerdicts(
        plan,
        (id) => switch (id) {
          'plain' => plainDish,
          'nuts' => _nutDish,
          _ => null,
        },
      );

      expect(verdicts.unsafe, {BoxSlots.lunch(DayOfWeek.fri)});
      expect(verdicts.unjudged, {
        BoxSlots.lunch(DayOfWeek.tue),
        BoxSlots.lunch(DayOfWeek.wed),
        BoxSlots.lunch(DayOfWeek.thu),
      });
    });

    group('lunchboxVerdicts with an unknown allergen', () {
      final unknownDish = _dish(
        'unknown',
        allergen: {'nötter': TriState.unknown},
      );
      final plan =
          WeeklyMenuPlan.empty(
            userId: 'u1',
            date: DateTime(2026, 3, 2),
          ).copyWith(
            lunchboxes: {
              BoxSlots.lunch(DayOfWeek.mon): const Lunchbox(
                source: LunchboxSource.prepDay,
                recipeId: 'unknown',
              ),
              BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
                source: LunchboxSource.prepDay,
                recipeId: 'nuts',
              ),
            },
          );
      Recipe? recipeFor(String id) => switch (id) {
        'unknown' => unknownDish,
        'nuts' => _nutDish,
        _ => null,
      };

      test('a box that is only unchecked is unjudged, and a contains box '
          'stays unsafe', () {
        final verdicts = MealAllergenScope(
          household: const UserAllergenPreferences(
            trackedAllergens: {'nötter'},
            trackedDietary: {},
            includeUnknownInMenu: false,
          ),
        ).lunchboxVerdicts(plan, recipeFor);

        expect(verdicts.unjudged, {BoxSlots.lunch(DayOfWeek.mon)});
        expect(verdicts.unsafe, {BoxSlots.lunch(DayOfWeek.tue)});
      });

      test('the unknown box is unjudged also when the menu may suggest '
          'unknown dishes', () {
        final verdicts = MealAllergenScope(
          household: const UserAllergenPreferences(
            trackedAllergens: {'nötter'},
            trackedDietary: {},
            includeUnknownInMenu: true,
          ),
        ).lunchboxVerdicts(plan, recipeFor);

        expect(verdicts.unjudged, {BoxSlots.lunch(DayOfWeek.mon)});
        expect(verdicts.unsafe, {BoxSlots.lunch(DayOfWeek.tue)});
      });
    });
  });

  group('MealAllergenScope boxes at middag and övrigt (meny-inkop)', () {
    const monMiddag = (day: DayOfWeek.mon, slot: MealSlot.middag);
    const monLunch = (day: DayOfWeek.mon, slot: MealSlot.lunch);
    const monOvrigt = (day: DayOfWeek.mon, slot: MealSlot.ovrigt);
    const tueMiddag = (day: DayOfWeek.tue, slot: MealSlot.middag);
    final plainDish = _dish('plain', allergen: {'nötter': TriState.free});
    Recipe? recipes(String id) => switch (id) {
      'nuts' => _nutDish,
      'plain' => plainDish,
      _ => null,
    };
    const nutBox = Lunchbox(source: LunchboxSource.prepDay, recipeId: 'nuts');

    WeeklyMenuPlan week(Map<BoxSlot, Lunchbox> boxes) => WeeklyMenuPlan.empty(
      userId: 'u1',
      date: DateTime(2026, 3, 2),
    ).copyWith(lunchboxes: boxes);

    test('an unsafe middag box does not mark the lunch box of the same day, '
        'and the other way round', () {
      final plan = week({monLunch: nutBox, monMiddag: nutBox});

      final middagOnly = MealAllergenScope(
        household: _nothing,
        byLunchbox: {monMiddag: const LunchboxTakerPrefs(_nuts, alone: true)},
      ).lunchboxVerdicts(plan, recipes);
      final lunchOnly = MealAllergenScope(
        household: _nothing,
        byLunchbox: {monLunch: const LunchboxTakerPrefs(_nuts, alone: true)},
      ).lunchboxVerdicts(plan, recipes);

      expect(middagOnly.unsafe, {monMiddag});
      expect(middagOnly.unjudged, isEmpty);
      expect(lunchOnly.unsafe, {monLunch});
      expect(lunchOnly.unjudged, isEmpty);
    });

    test('a middag box fails the middag\'s own filter even when everyone '
        'named on the box can eat it', () {
      // Mon's middag is eaten by someone who avoids nuts; the box's takers
      // are not. The same box on another day's middag, and at lunch, is
      // judged by what those meals follow and stays safe.
      final scope = MealAllergenScope(
        household: _nothing,
        byMeal: {(DayOfWeek.mon, MealSlot.middag): _nuts},
        byLunchbox: {
          monMiddag: const LunchboxTakerPrefs(_nothing, alone: true),
          monLunch: const LunchboxTakerPrefs(_nothing, alone: true),
          tueMiddag: const LunchboxTakerPrefs(_nothing, alone: true),
        },
      );

      expect(scope.safeForBox(_nutDish, monMiddag), isFalse);
      expect(scope.safeForBox(_nutDish, tueMiddag), isTrue);
      expect(scope.safeForBox(_nutDish, monLunch), isTrue);
      expect(scope.safeForBox(plainDish, monMiddag), isTrue);
    });

    test('a middag box also fails when its takers cannot eat it although '
        'the middag\'s filter lets it through', () {
      final scope = MealAllergenScope(
        household: _nothing,
        byLunchbox: {monMiddag: const LunchboxTakerPrefs(_nuts, alone: true)},
      );

      expect(scope.safeAt(_nutDish, DayOfWeek.mon, MealSlot.middag), isTrue);
      expect(scope.safeForBox(_nutDish, monMiddag), isFalse);
    });

    test('a box at övrigt follows the whole household and its takers', () {
      final byHousehold = MealAllergenScope(
        household: _nuts,
        byMeal: {(DayOfWeek.mon, MealSlot.middag): _nothing},
      );
      final byTakers = MealAllergenScope(
        household: _nothing,
        byLunchbox: {monOvrigt: const LunchboxTakerPrefs(_nuts, alone: true)},
      );

      expect(byHousehold.safeForBox(_nutDish, monOvrigt), isFalse);
      expect(byHousehold.safeForBox(plainDish, monOvrigt), isTrue);
      expect(byTakers.safeForBox(_nutDish, monOvrigt), isFalse);
      expect(byTakers.safeForBox(plainDish, monOvrigt), isTrue);
    });

    test('a lunch is still judged by the household and its takers, never by '
        'the middag filter of its day', () {
      final scope = MealAllergenScope(
        household: _nothing,
        byMeal: {(DayOfWeek.mon, MealSlot.lunch): _nuts},
        byLunchbox: {monLunch: const LunchboxTakerPrefs(_nuts, alone: true)},
      );

      expect(scope.safeForBox(_nutDish, monLunch), isFalse);
      expect(scope.safeForLunchbox(_nutDish, DayOfWeek.mon), isFalse);
      expect(scope.safeForBox(plainDish, monLunch), isTrue);
    });

    test('a dish that cannot be found, or leftovers from a day with no '
        'middag, leave a middag or övrigt box unjudged and never safe or '
        'unsafe', () {
      final plan = week({
        monMiddag: const Lunchbox(
          source: LunchboxSource.suggestion,
          recipeId: 'deleted',
        ),
        monOvrigt: const Lunchbox(source: LunchboxSource.prepDay),
        tueMiddag: const Lunchbox(
          source: LunchboxSource.leftovers,
          fromDay: DayOfWeek.mon,
        ),
        (day: DayOfWeek.wed, slot: MealSlot.ovrigt): nutBox,
      });
      final scope = MealAllergenScope(household: _nuts);

      final verdicts = scope.lunchboxVerdicts(plan, recipes);

      expect(verdicts.unjudged, {monMiddag, monOvrigt, tueMiddag});
      expect(
        verdicts.unsafe,
        {(day: DayOfWeek.wed, slot: MealSlot.ovrigt)},
        reason: 'a found, unsafe dish is the one judged box',
      );
    });
  });

  group('MealAllergenScope.resolve (BUT-2362)', () {
    const kid = 'm-kid';
    const kid2 = 'm-kid2';

    late _MockUsers users;
    late _MockRoster roster;
    late _FakeHousehold household;

    setUpAll(() => BaseUnitTest.setupUnitWithProductionLocator());
    tearDownAll(() async {
      await TestServiceLocator.reset();
      await BaseUnitTest.teardownUnit();
    });

    HouseholdRosterMember child(String id, String allergen) =>
        HouseholdRosterMember(
          memberId: id,
          type: HouseholdMemberType.profile,
          displayName: id,
          isMinor: true,
          allergenPreferences: UserAllergenPreferences(
            trackedAllergens: {allergen},
            trackedDietary: const {},
          ),
        );

    void useProfile({
      bool scope = true,
      bool householdAllergens = true,
    }) {
      when(() => users.currentUserProfile).thenReturn(
        UserProfile(
          uid: 'u1',
          displayName: 'Jag',
          email: 'u1@example.com',
          joinedAt: DateTime(2026),
          lastActiveAt: DateTime(2026),
          allergenPreferences: const UserAllergenPreferences(
            trackedAllergens: {'selleri'},
            trackedDietary: {},
          ),
          useMealAllergenScope: scope,
          useHouseholdAllergens: householdAllergens,
          settingsMerged: true,
        ),
      );
    }

    // Mon lunch and Mon middag share one away set; Tue middag has another.
    WeeklyMenuPlan planWithAway() {
      final base = WeeklyMenuPlan.empty(
        userId: 'u1',
        date: DateTime(2026, 3, 2),
      );
      return base.copyWith(
        awayBySlot: {
          DayOfWeek.mon: {
            MealSlot.lunch: [kid],
            MealSlot.middag: [kid],
          },
          DayOfWeek.tue: {
            MealSlot.middag: [kid2],
          },
        },
      );
    }

    WeeklyMenuPlan withPresence(WeeklyMenuPlan plan) => plan.copyWith(
      presenceBySlot: {
        DayOfWeek.mon: {
          MealSlot.lunch: ['u1', 'u2', kid2],
          MealSlot.middag: ['u1', 'u2', kid2],
        },
        DayOfWeek.tue: {
          MealSlot.middag: ['u1', 'u2', kid],
        },
      },
    );

    Future<MealAllergenScope> resolve({WeeklyMenuPlan? plan}) =>
        MealAllergenScope.resolve(
          userService: users,
          plan: plan ?? withPresence(planWithAway()),
        );

    setUp(() {
      users = _MockUsers();
      useProfile();
      when(() => users.lookupUserProfile('u1')).thenAnswer(
        (_) async => ProfileLookup.found(users.currentUserProfile!),
      );

      final perm = _MockPermission();
      when(() => perm.currentUserId).thenReturn('u1');
      final hhRepo = _MockHouseholdRepo();
      when(() => hhRepo.getActiveForUser('u1')).thenAnswer(
        (_) async => Household(
          id: 'hh1',
          name: Household.defaultName,
          members: const [],
          createdBy: 'u1',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      roster = _MockRoster();
      when(() => roster.tryGetRoster('hh1')).thenAnswer(
        (_) async => [
          HouseholdRosterMember.fromUser(userId: 'u1', displayName: 'Jag'),
          HouseholdRosterMember.fromUser(userId: 'u2', displayName: 'Partner'),
          child(kid, 'sesam'),
          child(kid2, 'fisk'),
        ],
      );
      household = _FakeHousehold(
        everyone: const UserAllergenPreferences(
          trackedAllergens: {'selleri', 'mjölk', 'sesam', 'fisk'},
          trackedDietary: {},
        ),
      );

      TestServiceLocator.registerSingleton<UserService>(users);
      TestServiceLocator.registerSingleton<PermissionService>(perm);
      TestServiceLocator.registerSingleton<HouseholdRepository>(hhRepo);
      TestServiceLocator.registerSingleton<HouseholdRosterService>(roster);
      TestServiceLocator.registerSingleton<HouseholdService>(household);
    });

    group('isOn needs all three of the choice, household allergens and a '
        'household', () {
      test('all three hold', () {
        expect(MealAllergenScope.isOn(users), isTrue);
      });

      test('a stored choice with household allergens off is ignored', () {
        useProfile(householdAllergens: false);
        expect(MealAllergenScope.isOn(users), isFalse);
      });

      test('the choice itself off', () {
        useProfile(scope: false);
        expect(MealAllergenScope.isOn(users), isFalse);
      });

      test('no household', () {
        household.inHousehold = false;
        expect(MealAllergenScope.isOn(users), isFalse);
      });

      test('no household service registered', () {
        TestServiceLocator.unregister<HouseholdService>();
        expect(MealAllergenScope.isOn(users), isFalse);
      });
    });

    test('each distinct away set is resolved once, and meals with different '
        'away sets get different allergens', () async {
      final scope = await resolve();

      expect(household.mealReads, 2);
      expect(
        scope.prefsAt(DayOfWeek.mon, MealSlot.lunch).trackedAllergens,
        {'selleri', 'mjölk', 'fisk'},
      );
      expect(
        scope.prefsAt(DayOfWeek.mon, MealSlot.middag).trackedAllergens,
        {'selleri', 'mjölk', 'fisk'},
      );
      expect(
        scope.prefsAt(DayOfWeek.tue, MealSlot.middag).trackedAllergens,
        {'selleri', 'mjölk', 'sesam'},
      );
      // A meal nobody is away from follows everyone.
      expect(
        scope.prefsAt(DayOfWeek.wed, MealSlot.middag).trackedAllergens,
        {'selleri', 'mjölk', 'sesam', 'fisk'},
      );
    });

    test('the id of someone removed from the household never takes a real '
        'person\'s allergens away (BUT-2729)', () async {
      Map<DayOfWeek, Map<MealSlot, List<String>>> monday(List<String> ids) => {
        DayOfWeek.mon: {MealSlot.middag: ids},
      };
      Lunchbox boxFor(List<String> ids) => Lunchbox(
        source: LunchboxSource.prepDay,
        recipeId: 'x',
        takerIds: ids,
      );
      final empty = WeeklyMenuPlan.empty(
        userId: 'u1',
        date: DateTime(2026, 3, 2),
      );
      const everyone = {'selleri', 'mjölk', 'sesam', 'fisk'};

      final present = await resolve(
        plan: empty.copyWith(
          presenceBySlot: monday(['u1', 'u2', kid, kid2, 'gone']),
        ),
      );
      final away = await resolve(
        plan: empty.copyWith(awayBySlot: monday(['gone'])),
      );
      for (final scope in [present, away]) {
        expect(
          scope.prefsAt(DayOfWeek.mon, MealSlot.middag).trackedAllergens,
          everyone,
        );
      }

      final box = await resolve(
        plan: empty.copyWith(
          lunchboxes: {
            BoxSlots.lunch(DayOfWeek.mon): boxFor(['u2', 'gone']),
            BoxSlots.lunch(DayOfWeek.tue): boxFor(['gone']),
          },
        ),
      );
      final milk = _dish('milk', allergen: {'mjölk': TriState.contains});
      expect(box.safeForLunchbox(milk, DayOfWeek.mon), isFalse);
      expect(box.safeForLunchbox(milk, DayOfWeek.tue), isFalse);

      when(() => roster.tryGetRoster('hh1')).thenAnswer((_) async => null);
      final unread = await resolve(
        plan: empty.copyWith(awayBySlot: monday(['gone'])),
      );
      expect(
        unread.prefsAt(DayOfWeek.mon, MealSlot.middag).trackedAllergens,
        containsAll(everyone),
      );
    });

    test('a teen\'s trip laid over the week takes them out of lunch and '
        'middag on its days, as an adult\'s unticking does (hushållet del '
        '5b, kort 10)', () async {
      when(() => roster.tryGetRoster('hh1')).thenAnswer(
        (_) async => [
          HouseholdRosterMember.fromUser(userId: 'u1', displayName: 'Jag'),
          HouseholdRosterMember.fromUser(userId: 'u2', displayName: 'Partner'),
          const HouseholdRosterMember(
            memberId: 'teen',
            type: HouseholdMemberType.user,
            displayName: 'Tonåring',
            isMinor: true,
          ),
        ],
      );
      final week = WeeklyMenuPlan(
        id: 'hh1_2026-W10',
        userId: 'hh1',
        weekStartDate: DateTime(2026, 3, 2),
        entries: const [],
        createdAt: DateTime(2026, 3, 1),
        updatedAt: DateTime(2026, 3, 1),
        householdId: 'hh1',
      );
      final overlaid = applyTrips(
        week,
        trips: [
          HouseholdTrip(
            uid: 'teen',
            from: DateTime(2026, 3, 3),
            to: DateTime(2026, 3, 3),
          ),
        ],
        rosterIds: const ['u1', 'u2', 'teen'],
      );

      final stored = await resolve(plan: week);
      expect(stored.isScoped, isFalse, reason: 'premise: nobody away');

      final scope = await resolve(plan: overlaid);
      for (final slot in kPresenceSlots) {
        expect(
          scope.prefsAt(DayOfWeek.tue, slot).trackedAllergens,
          {'selleri', 'mjölk'},
        );
      }
      expect(
        scope.prefsAt(DayOfWeek.mon, MealSlot.middag),
        same(scope.household),
      );
      expect(
        scope.prefsAt(DayOfWeek.tue, MealSlot.ovrigt),
        same(scope.household),
      );
    });

    test('a meal with someone away AND more eating than are ticked follows '
        'the whole household, since the extra guests are unknown', () async {
      final guests = withPresence(planWithAway()).copyWith(
        eaterCounts: {
          // Three ticked at Tue middag; five eating.
          DayOfWeek.tue: {MealSlot.middag: 5},
        },
      );

      final scope = await resolve(plan: guests);

      expect(
        scope.prefsAt(DayOfWeek.tue, MealSlot.middag).trackedAllergens,
        {'selleri', 'mjölk', 'sesam', 'fisk'},
      );
    });

    test(
      'who eats by the usual week never narrows a check (BUT-2539)',
      () async {
        Future<List<Set<String>>> prefs(UsualEaters usual) async {
          final scope = await resolve(
            plan: withPresence(planWithAway()).copyWith(usualEaters: usual),
          );
          return [
            for (final day in DayOfWeek.values)
              for (final slot in MealSlot.values)
                scope.prefsAt(day, slot).trackedAllergens.toSet(),
          ];
        }

        final without = await prefs(const {});
        final one = MealEaters.members(const ['nobody-with-an-allergy']);
        final withUsual = await prefs({
          for (final day in DayOfWeek.values)
            day: {for (final slot in kPresenceSlots) slot: one},
        });

        expect(
          withUsual,
          without,
        );
      },
    );

    test('a count equal to the ticked members keeps the meal scoped to who '
        'is home', () async {
      final sameAsTicked = withPresence(planWithAway()).copyWith(
        eaterCounts: {
          DayOfWeek.tue: {MealSlot.middag: 3},
        },
      );

      final scope = await resolve(plan: sameAsTicked);

      expect(
        scope.prefsAt(DayOfWeek.tue, MealSlot.middag).trackedAllergens,
        {'selleri', 'mjölk', 'sesam'},
      );
    });

    test(
      'a meal whose people cannot be read follows the whole household',
      () async {
        when(() => roster.tryGetRoster('hh1')).thenAnswer((_) async => null);

        final scope = await resolve();

        expect(scope.isScoped, isFalse);
        expect(
          scope.prefsAt(DayOfWeek.mon, MealSlot.lunch),
          same(scope.household),
        );
        expect(
          scope.prefsAt(DayOfWeek.tue, MealSlot.middag),
          same(scope.household),
        );
      },
    );

    test('a read that throws for one meal leaves only that meal on the '
        'household', () async {
      household.mealReadThrowsOnCall = 2;

      final scope = await resolve();

      expect(
        scope.prefsAt(DayOfWeek.mon, MealSlot.lunch).trackedAllergens,
        {'selleri', 'mjölk', 'fisk'},
      );
      expect(
        scope.prefsAt(DayOfWeek.tue, MealSlot.middag),
        same(scope.household),
      );
    });

    test(
      'with the choice off no meal is scoped and nobody is looked up',
      () async {
        useProfile(scope: false);

        final scope = await resolve();

        expect(scope.isScoped, isFalse);
        expect(household.mealReads, 0);
        expect(scope.isComplete, isTrue);
        expect(
          scope.knownPrefsAt(DayOfWeek.mon, MealSlot.middag),
          same(scope.household),
        );
        expect(
          scope.prefsAt(DayOfWeek.mon, MealSlot.lunch),
          same(scope.household),
        );
        expect(scope.household.trackedAllergens, {
          'selleri',
          'mjölk',
          'sesam',
          'fisk',
        });
      },
    );

    test('a member or the own settings not read makes the scope incomplete, '
        'so nothing is known for the household (BUT-2540)', () async {
      household.wholeReadDegraded = true;
      final missing = await resolve();
      expect(missing.isComplete, isFalse);
      expect(missing.knownPrefsAt(DayOfWeek.sun, MealSlot.middag), isNull);

      household.wholeReadDegraded = false;
      expect((await resolve()).isComplete, isTrue);

      when(() => users.currentUserProfile).thenReturn(
        UserProfile(
          uid: 'u1',
          displayName: 'Jag',
          email: 'u1@example.com',
          joinedAt: DateTime(2026),
          lastActiveAt: DateTime(2026),
        ),
      );
      expect((await resolve()).isComplete, isFalse);
    });

    test('an unreadable household is the user\'s own allergens with the '
        'common-allergen floor', () async {
      household.wholeReadThrows = true;
      final expected = HouseholdService.widenWithSafetyFloor(
        const UserAllergenPreferences(
          trackedAllergens: {'selleri'},
          trackedDietary: {},
        ),
      );

      final scope = await resolve();

      expect(scope.household.trackedAllergens, expected.trackedAllergens);
      expect(scope.household.trackedAllergens, contains('selleri'));
      expect(scope.household.includeUnknownInMenu, isFalse);
      // A caller that adds a dish on its own must not act on the floor.
      expect(scope.isComplete, isFalse);
      expect(scope.knownPrefsAt(DayOfWeek.sun, MealSlot.middag), isNull);

      // BUT-2761: a dish free of everything that was read is not called free.
      final dinner = WeeklyMenuPlanEntry.create(
        day: DayOfWeek.sun,
        slot: MealSlot.middag,
        recipeId: 'free',
        recipeTitle: 'free',
      );
      final free = _dish(
        'free',
        allergen: {
          for (final key in scope.household.trackedAllergens)
            key: TriState.free,
        },
      );
      expect(
        scope
            .householdVerdicts(
              WeeklyMenuPlan.empty(
                userId: 'u1',
                date: DateTime(2026, 3, 2),
              ).copyWith(entries: [dinner]),
              (_) => free,
            )
            .unchecked,
        {dinner.id},
      );
    });

    group('lunchbox takers (BUT-2486)', () {
      // A floor allergen no one in the fake household tracks, so only the
      // floor can make a dish containing it unsafe.
      final floorOnlyAllergen =
          HouseholdService.widenWithSafetyFloor(
            UserAllergenPreferences.none,
          ).trackedAllergens.difference(const {
            'selleri',
            'mjölk',
            'sesam',
            'fisk',
          }).first;
      final floorAllergens = HouseholdService.widenWithSafetyFloor(
        UserAllergenPreferences.none,
      ).trackedAllergens;
      final floorDish = _dish(
        'floor',
        allergen: {floorOnlyAllergen: TriState.contains},
      );
      final milkDish = _dish('milk', allergen: {'mjölk': TriState.contains});

      WeeklyMenuPlan boxPlan() =>
          WeeklyMenuPlan.empty(
            userId: 'u1',
            date: DateTime(2026, 3, 2),
          ).copyWith(
            lunchboxes: {
              BoxSlots.lunch(DayOfWeek.mon): const Lunchbox(
                source: LunchboxSource.prepDay,
                recipeId: 'x',
                takerIds: ['u2'],
              ),
            },
          );

      test('read takers stand alone: their allergens, no floor, no '
          'household', () async {
        final scope = await resolve(plan: boxPlan());

        expect(scope.safeForLunchbox(milkDish, DayOfWeek.mon), isFalse);
        expect(scope.safeForLunchbox(floorDish, DayOfWeek.mon), isTrue);
        expect(
          scope.safeForLunchbox(
            _dish('sesam', allergen: {'sesam': TriState.contains}),
            DayOfWeek.mon,
          ),
          isTrue,
        );
      });

      test('takers whose profile read degrades get their allergens plus '
          'the floor, and the household filter too', () async {
        household.mealReadDegraded = true;

        final scope = await resolve(plan: boxPlan());

        expect(household.mealReads, 1);
        expect(scope.safeForLunchbox(floorDish, DayOfWeek.mon), isFalse);
        expect(scope.safeForLunchbox(milkDish, DayOfWeek.mon), isFalse);
        // isComplete: false means not alone, so a household allergen the
        // taker's own list lacks still flags.
        expect(
          scope.safeForLunchbox(
            _dish('sesam', allergen: {'sesam': TriState.contains}),
            DayOfWeek.mon,
          ),
          isFalse,
        );
      });

      test('a read that throws gives the whole household widened with the '
          'floor, not the floor alone', () async {
        household.mealReadThrowsOnCall = 1;
        final householdOnly = const {
          'selleri',
          'mjölk',
          'sesam',
          'fisk',
        }.difference(floorAllergens);
        expect(householdOnly, isNotEmpty, reason: 'fixture premise');
        final householdOnlyDish = _dish(
          'hh',
          allergen: {householdOnly.first: TriState.contains},
        );

        final scope = await resolve(plan: boxPlan());

        expect(household.mealReads, 1);
        expect(scope.safeForLunchbox(floorDish, DayOfWeek.mon), isFalse);
        expect(
          scope.safeForLunchbox(householdOnlyDish, DayOfWeek.mon),
          isFalse,
        );
      });

      test('with household allergens switched off, a named taker\'s allergen '
          'the user lacks still makes the box unsafe', () async {
        useProfile(householdAllergens: false);

        final scope = await resolve(plan: boxPlan());

        expect(scope.safeForLunchbox(milkDish, DayOfWeek.mon), isFalse);
      });

      test('with the per-meal choice off a named taker is judged with the '
          'household filter, not alone', () async {
        useProfile(scope: false);

        final scope = await resolve(plan: boxPlan());

        // Household has fisk; u2's own list does not. Alone would pass it.
        expect(
          scope.safeForLunchbox(
            _dish('fish', allergen: {'fisk': TriState.contains}),
            DayOfWeek.mon,
          ),
          isFalse,
        );
        expect(scope.safeForLunchbox(milkDish, DayOfWeek.mon), isFalse);
      });
    });
  });
}
