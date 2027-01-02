/// V-284: each of the two weeks follows the household's allergies, and who is
/// away per meal where that choice is on, read for that week. The real week
/// menu view, generator, household and roster services; the fakes are the
/// repositories and the other adult's profile.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/operations/friend_categories_operations.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/calendar_header.dart';
import 'package:butlery/widgets/menu/calendar/tray_dish_sheet.dart';
import 'package:butlery/widgets/menu/calendar/tray_place_sheet.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_week_text.dart';
import 'package:butlery/widgets/menu/veckomeny_cloche_reveal.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../test_support/week_wish_fixtures.dart';
import 'veckomeny_flow_harness.dart';

const _wish = '14 middagar på två veckor';
const _erik = 'erik';
final _first = IsoWeekUtils.weekStartOf(flowMonday);
final _second = DateTime(_first.year, _first.month, _first.day + 7);

class _Flags extends Mock implements FeatureFlagService {
  @override
  bool isEnabled(String featureName) =>
      featureName == FeatureFlags.enableHouseholdAllergenSharing;
}

class _Permission extends Mock implements PermissionService {
  @override
  String? get currentUserId => flowUserId;
}

class _Categories extends Mock implements FriendsCategoriesOperations {
  @override
  List<FriendCategory> get categoriesList => [
    FriendCategory(
      id: 'group',
      ownerId: flowUserId,
      name: 'Hemma',
      friendUserIds: const [_erik],
      isHousehold: true,
    ),
  ];
}

class _Friends extends Mock implements UnifiedFriendsService {
  @override
  final FriendsCategoriesOperations categories = _Categories();

  @override
  bool get groupsKnown => true;
  @override
  bool get isInitialized => true;
}

class _Households extends Mock implements HouseholdRepository {
  final _home = Household(
    id: 'home',
    name: 'Hemma',
    members: [
      for (final id in [flowUserId, _erik])
        HouseholdMember(
          userId: id,
          permission: SharedListPermission.admin,
          addedAt: DateTime(2026),
        ),
    ],
    createdBy: flowUserId,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  @override
  Future<Household?> getActiveForUser(String userId) async => _home;
  @override
  Future<List<Household>> getForUser(String userId) async => [_home];
  @override
  Future<Household?> read(String id) async => _home;
}

class _Diners extends Mock implements DinerProfileRepository {
  @override
  Future<List<DinerProfile>> getByHousehold(String householdId) async =>
      const [];
}

/// What Erik has told the household he avoids.
class _Shares extends Mock implements HouseholdAllergenShareRepository {
  Set<String> eriks = const {'nötter'};
  int reads = 0;

  @override
  Future<List<HouseholdAllergenShare>> getByHousehold(
    String householdId,
  ) async {
    reads++;
    return [
      HouseholdAllergenShare(
        householdId: householdId,
        userId: _erik,
        trackedAllergens: eriks,
        noAllergies: eriks.isEmpty,
        trackedDietary: const {},
        includeUnknownInMenu: true,
        consentGranted: true,
        consentVersion: HouseholdAllergenShare.currentConsentVersion,
        consentGrantedAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    ];
  }
}

class _Trips extends Fake implements HouseholdTripRepository {
  List<HouseholdTrip> stored = const [];

  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async => stored;
}

/// Erik's own settings are his alone, so his profile says nothing of them.
class _Profiles extends Mock implements UserService {
  _Profiles(this._own);

  final UserProfile _own;

  UserProfile _profile(String uid) => uid == flowUserId
      ? _own
      : UserProfile(
          uid: uid,
          displayName: 'Erik',
          email: 'erik@example.com',
          joinedAt: DateTime(2026),
          lastActiveAt: DateTime(2026),
        );

  @override
  UserProfile? get currentUserProfile => _own;
  @override
  Future<ProfileLookup> lookupUserProfile(String userId) async =>
      ProfileLookup.found(_profile(userId));
  @override
  Future<ProfileBatchLookup> getUserProfiles(List<String> userIds) async =>
      ProfileBatchLookup(
        profiles: [for (final id in userIds) _profile(id)],
        missingIds: const {},
        unavailableIds: const {},
      );
}

/// Calls [saved] after each save, which lies between the two weeks' passes.
class _SavesTold extends Fake implements WeeklyMenuPlanRepository {
  _SavesTold(this._own);

  final MemoryPlanRepository _own;
  void Function(WeeklyMenuPlan plan)? saved;

  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) => _own.fetchForWeek(userId: userId, weekStart: weekStart);

  @override
  Future<void> save(WeeklyMenuPlan plan) async {
    await _own.save(plan);
    saved?.call(plan);
  }

  @override
  Future<void> saveWithMealBoxTakes(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
  ) => save(plan);
}

void main() {
  late VeckomenyFlowHarness h;
  late _Shares shares;
  late _SavesTold saves;
  late _Trips trips;

  tearDown(() => h.tearDown());

  /// [safe] dishes without nuts and [nuts] with.
  Future<void> setUpWith({
    required int safe,
    required int nuts,
    int unknown = 0,
    bool perMeal = false,
  }) async {
    h = VeckomenyFlowHarness();
    await h.setUp(
      library: [
        for (var i = 1; i <= safe; i++) wishRecipe('safe$i'),
        for (var i = 1; i <= nuts; i++)
          wishRecipe('nuts$i', nuts: TriState.contains),
        for (var i = 1; i <= unknown; i++)
          wishRecipe('unknown$i', nuts: TriState.unknown),
      ],
      weekRepository: (own) => saves = _SavesTold(own),
      mealAllergens: true,
      householdTrips: HouseholdTripService(
        repository: trips = _Trips(),
        currentUserId: () => flowUserId,
      ),
    );
    h.wishProfile.profile = h.wishProfile.profile.copyWith(
      useMealAllergenScope: perMeal,
    );
    final profiles = _Profiles(h.user);
    final households = _Households();
    final diners = _Diners();
    TestServiceLocator.registerMock<FeatureFlagService>(_Flags());
    TestServiceLocator.registerMock<PermissionService>(_Permission());
    TestServiceLocator.registerMock<HouseholdRepository>(households);
    TestServiceLocator.registerMock<DinerProfileRepository>(diners);
    TestServiceLocator.registerMock<HouseholdAllergenShareRepository>(
      shares = _Shares(),
    );
    TestServiceLocator.registerMock<HouseholdRosterService>(
      HouseholdRosterService(
        householdRepository: households,
        dinerProfileRepository: diners,
        userService: profiles,
      ),
    );
    TestServiceLocator.registerMock<HouseholdService>(
      HouseholdService(
        friendsService: _Friends(),
        userService: profiles,
        links: householdLinksFromLocator(),
      ),
    );
    TestServiceLocator.registerMock<MenuService>(
      MenuService(
        lexiconProvider: const CodeLexiconProvider(),
        random: Random(3),
        recurringRules: () => const [],
        readsWeeks: () => true,
      ),
    );
  }

  /// An empty [week] where Erik is away at middag on [days].
  void erikAway(
    DateTime week,
    Iterable<DayOfWeek> days, {
    String? householdId,
  }) {
    final plan = WeeklyMenuPlan(
      id: IsoWeekUtils.weekIdFor(flowUserId, week),
      userId: flowUserId,
      weekStartDate: week,
      entries: const [],
      presenceBySlot: {
        for (final d in days)
          d: {
            MealSlot.middag: const [flowUserId],
          },
      },
      awayBySlot: {
        for (final d in days)
          d: {
            MealSlot.middag: const [_erik],
          },
      },
      createdAt: flowMonday,
      updatedAt: flowMonday,
      householdId: householdId,
    );
    h.repository.plans[plan.id] = plan;
  }

  List<WeeklyMenuPlanEntry> dishes(DateTime week) =>
      h.repository.plans[IsoWeekUtils.weekIdFor(flowUserId, week)]?.entries ??
      const [];

  List<DayOfWeek> nutDays(DateTime week) => [
    for (final e in dishes(week))
      if (e.recipeId.startsWith('nuts')) e.day,
  ];

  WeeklyMenuPlanViewModel calendar(WidgetTester tester) =>
      Provider.of<WeeklyMenuPlanViewModel>(
        tester.element(find.byType(TextField).first),
        listen: false,
      );

  Future<void> ask(WidgetTester tester, [String wish = _wish]) async {
    await h.pump(tester);
    await tester.pumpAndSettle();
    await h.generate(tester, wish);
    await tester.pumpAndSettle();
  }

  testWidgetsOnMonday('what another adult has shared is kept out of both '
      'weeks, though it leaves too few dishes', (tester) async {
    await setUpWith(safe: 9, nuts: 20);
    await ask(tester);

    expect(dishes(_first), hasLength(7));
    expect(dishes(_second), hasLength(7), reason: 'dishes come again');
    expect(nutDays(_first), isEmpty);
    expect(nutDays(_second), isEmpty);
  });

  testWidgetsOnMonday('an allergy shared once the first week is filled holds '
      'in the second', (tester) async {
    await setUpWith(safe: 10, nuts: 20);
    shares.eriks = const {};
    saves.saved = (_) => shares.eriks = const {'nötter'};
    await ask(tester);

    expect(nutDays(_first), isNotEmpty, reason: 'premise: nobody avoids nuts');
    expect(dishes(_second), hasLength(7));
    expect(nutDays(_second), isEmpty);
  });

  testWidgetsOnMonday('the dishes without a place are free of it too', (
    tester,
  ) async {
    await setUpWith(safe: 18, nuts: 20);
    await ask(tester, '17 middagar');

    final waiting = calendar(tester).overflow;
    expect(dishes(_first), hasLength(7));
    expect(dishes(_second), hasLength(7));
    expect(waiting, hasLength(3));
    expect([for (final r in waiting) r.id], everyElement(startsWith('safe')));
  });

  group('with allergies per meal,', () {
    testWidgetsOnMonday('someone away the first week and home the second is '
        'followed in the second', (tester) async {
      await setUpWith(safe: 9, nuts: 20, perMeal: true);
      erikAway(_first, DayOfWeek.values);
      await ask(tester);

      expect(nutDays(_first), isNotEmpty, reason: 'premise: he is away');
      expect(dishes(_second), hasLength(7));
      expect(nutDays(_second), isEmpty);
    });

    testWidgetsOnMonday('someone away on a day of the second week leaves only '
        'that middag free for what he avoids', (tester) async {
      await setUpWith(safe: 9, nuts: 20, perMeal: true);
      erikAway(_second, [DayOfWeek.thu]);
      await ask(tester);

      expect(dishes(_first), hasLength(7));
      expect(nutDays(_first), isEmpty);
      expect(nutDays(_second), [DayOfWeek.thu]);
    });

    testWidgetsOnMonday('someone marked home from another device while the '
        'first week is filled gets no dish he avoids', (tester) async {
      await setUpWith(safe: 9, nuts: 20, perMeal: true);
      erikAway(_second, DayOfWeek.values);
      final id = IsoWeekUtils.weekIdFor(flowUserId, _second);
      saves.saved = (_) {
        saves.saved = null;
        final away = h.repository.plans[id]!;
        h.repository.plans[id] = away
            .copyWith(presenceBySlot: const {}, awayBySlot: const {})
            .nextRevision();
      };
      await ask(tester);

      expect(dishes(_first), hasLength(7), reason: 'premise');
      expect(h.repository.plans[id]!.awayBySlot, isEmpty, reason: 'premise');
      expect(
        dishes(_second),
        isEmpty,
        reason: 'chosen while he was away, so the save is refused',
      );
      expect(
        find.text('7 rätter placerade. Nästa vecka gick inte att fylla.'),
        findsOneWidget,
      );
    });

    testWidgetsOnMonday('a trip in the second week frees its days there and '
        'none in the first', (tester) async {
      await setUpWith(safe: 9, nuts: 20, perMeal: true);
      for (final week in [_first, _second]) {
        erikAway(week, const [], householdId: 'home');
      }
      final thursday = DateTime(_second.year, _second.month, _second.day + 3);
      trips.stored = [
        HouseholdTrip(uid: _erik, from: thursday, to: thursday),
      ];
      await ask(tester);

      expect(dishes(_first), hasLength(7));
      expect(nutDays(_first), isEmpty);
      expect(nutDays(_second), [DayOfWeek.thu]);
    });

    testWidgetsOnMonday('a dish only the second week could take waits in the '
        'tray, and is marked where he eats', (tester) async {
      await setUpWith(safe: 9, nuts: 20, perMeal: true);
      erikAway(_second, [DayOfWeek.thu]);
      await ask(tester);

      final vm = calendar(tester);
      expect(vm.currentWeekStart, _first, reason: 'premise');
      final waiting = vm.overflow.firstWhere((r) => r.id.startsWith('nuts'));
      // Lunch of the first week, where he is home.
      await vm.assignFromOverflow(
        recipe: waiting,
        day: DayOfWeek.thu,
        slot: MealSlot.lunch,
      );
      await tester.pumpAndSettle();

      final entry = dishes(
        _first,
      ).singleWhere((e) => e.recipeId == waiting.id);
      expect(vm.isAllergenUnsafe(entry.id), isTrue);
    });

    group('a tray dish placed by hand (BUT-2857)', () {
      /// The tray holds a dish with nuts. Erik is home both weeks but for the
      /// second week's Thursday middag.
      Future<WeeklyMenuPlanViewModel> trayWithNuts(WidgetTester tester) async {
        await setUpWith(safe: 9, nuts: 20, perMeal: true);
        erikAway(_second, [DayOfWeek.thu]);
        await ask(tester);
        // The lifted cloche lies over the calendar for a moment.
        await tester.pump(VeckomenyClocheReveal.hold);
        await tester.pumpAndSettle();
        final vm = calendar(tester);
        expect(vm.currentWeekStart, _first, reason: 'premise');
        return vm;
      }

      Recipe nutDish(WeeklyMenuPlanViewModel vm) =>
          vm.overflow.firstWhere((r) => r.id.startsWith('nuts'));

      Future<void> dragTo(
        WidgetTester tester,
        Recipe recipe,
        DayOfWeek day,
        MealSlot slot,
      ) async {
        final chip = find.byKey(OverflowTray.chipKey(recipe.id));
        final cell = find.byKey(
          ValueKey('test-menu-slot-${day.name}-${slot.name}'),
        );
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        final drag = await tester.startGesture(tester.getCenter(chip));
        await tester.pump(const Duration(milliseconds: 600));
        await drag.moveTo(tester.getCenter(cell));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
      }

      Future<void> tapText(WidgetTester tester, String text) async {
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      testWidgetsOnMonday('dragged where he eats is asked about; Avbryt leaves '
          'the week and the tray, Lägg ändå places and marks it', (
        tester,
      ) async {
        final vm = await trayWithNuts(tester);
        final dish = nutDish(vm);
        final reads = shares.reads;

        await dragTo(tester, dish, DayOfWeek.mon, MealSlot.lunch);
        expect(find.text('Lägg ändå?'), findsOneWidget);
        expect(
          find.text('Innehåller nötter för de som äter måndag lunch.'),
          findsOneWidget,
        );
        expect(shares.reads, reads, reason: 'the marks had read it');
        await tapText(tester, 'Avbryt');
        expect(vm.plan!.entryAt(DayOfWeek.mon, MealSlot.lunch), isNull);
        expect(vm.overflow, contains(dish));

        await dragTo(tester, dish, DayOfWeek.mon, MealSlot.lunch);
        await tapText(tester, 'Lägg ändå');
        final entry = vm.plan!.entryAt(DayOfWeek.mon, MealSlot.lunch)!;
        expect(entry.recipeId, dish.id);
        expect(vm.isAllergenUnsafe(entry.id), isTrue);
        expect(vm.overflow, isNot(contains(dish)));
      });

      Future<void> tapDish(WidgetTester tester, Recipe recipe) async {
        final chip = find.byKey(OverflowTray.chipKey(recipe.id));
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }

      Future<void> replace(
        WidgetTester tester,
        Recipe recipe,
        WeeklyMenuPlanEntry entry,
      ) async {
        await tapDish(tester, recipe);
        final row = find.byKey(TrayDishSheet.replaceKey(entry.id));
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        await tester.tap(row);
        await tester.pumpAndSettle();
      }

      testWidgetsOnMonday('Ersätt asks in the second week too, and only where '
          'he eats', (tester) async {
        final vm = await trayWithNuts(tester);
        await vm.loadWeek(_second);
        await tester.pumpAndSettle();
        final dish = nutDish(vm);
        final thursday = vm.plan!.entryAt(DayOfWeek.thu, MealSlot.middag)!;
        final other = vm.plan!.entries.firstWhere((e) => e.id != thursday.id);
        final day = usualWeekdayName(other.day, 'sv');

        await replace(tester, dish, other);
        expect(
          find.text('Innehåller nötter för de som äter $day middag.'),
          findsOneWidget,
        );
        await tapText(tester, 'Avbryt');
        expect(
          vm.plan!.entries.firstWhere((e) => e.id == other.id).recipeId,
          other.recipeId,
        );

        await replace(tester, dish, thursday);
        expect(find.text('Lägg ändå?'), findsNothing);
        final placed = vm.plan!.entryAt(DayOfWeek.thu, MealSlot.middag)!;
        expect(placed.recipeId, dish.id);
        expect(vm.isAllergenUnsafe(placed.id), isFalse);
      });

      testWidgetsOnMonday(
        'a dish nobody could check is called Ej bedömd, never '
        'contains, when a place is tapped',
        (tester) async {
          await setUpWith(safe: 9, nuts: 0, unknown: 1, perMeal: true);
          await h.pump(tester);
          await tester.pumpAndSettle();
          final vm = calendar(tester);
          final placing = vm.trayForPlacingSelf({
            'middag': [
              wishRecipe('unknown1', nuts: TriState.unknown),
              wishRecipe('safe1'),
            ],
          });
          await tester.pumpAndSettle();
          expect(await placing, 2, reason: 'premise');

          Future<void> place(String id, DayOfWeek day) async {
            final cell = find.byKey(
              ValueKey('test-menu-slot-${day.name}-middag'),
            );
            await tester.ensureVisible(cell);
            await tester.pumpAndSettle();
            await tester.tap(cell);
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(TrayPlaceSheet.dishKey(id)));
            await tester.pumpAndSettle();
          }

          await place('safe1', DayOfWeek.mon);
          expect(find.text('Lägg ändå?'), findsNothing);
          expect(vm.plan!.entryAt(DayOfWeek.mon, MealSlot.middag), isNotNull);

          await place('unknown1', DayOfWeek.tue);
          expect(
            find.text('Ej bedömd för allergier för de som äter tisdag middag.'),
            findsOneWidget,
          );
          expect(find.textContaining('Innehåller'), findsNothing);
          await tapText(tester, 'Lägg ändå');
          final entry = vm.plan!.entryAt(DayOfWeek.tue, MealSlot.middag)!;
          expect(vm.isAllergenUnchecked(entry.id), isTrue);
        },
      );

      testWidgetsOnMonday(
        'with the choice off a drag asks nothing, as before',
        (
          tester,
        ) async {
          final vm = await trayWithNuts(tester);
          h.wishProfile.profile = h.wishProfile.profile.copyWith(
            useMealAllergenScope: false,
          );
          final dish = nutDish(vm);
          await dragTo(tester, dish, DayOfWeek.mon, MealSlot.lunch);

          expect(find.text('Lägg ändå?'), findsNothing);
          expect(
            vm.plan!.entryAt(DayOfWeek.mon, MealSlot.lunch)!.recipeId,
            dish.id,
          );
        },
      );

      testWidgetsOnMonday('a box that follows the dish is marked and not asked '
          'about (V-63)', (tester) async {
        final vm = await trayWithNuts(tester);
        await vm.loadWeek(_second);
        await tester.pumpAndSettle();
        await vm.setBox(
          (day: DayOfWeek.fri, slot: MealSlot.lunch),
          const Lunchbox(
            source: LunchboxSource.leftovers,
            fromDay: DayOfWeek.thu,
            takerIds: [_erik],
          ),
        );
        await tester.pumpAndSettle();
        final dish = nutDish(vm);

        await replace(
          tester,
          dish,
          vm.plan!.entryAt(DayOfWeek.thu, MealSlot.middag)!,
        );
        expect(find.text('Lägg ändå?'), findsNothing);
        expect(
          vm.boxVerdict(DayOfWeek.fri, MealSlot.lunch),
          LunchboxVerdict.unsafe,
        );
      });
    });
  });
}
