/// The week stores, the router in front of them, the household week's
/// listener service (BUT-2561), the household's dish wishes and its members'
/// trips, called from `ContentModule`.
library;

import 'package:get_it/get_it.dart';

import 'package:butlery/core/di/home_household_from_locator.dart';
import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_dish_wish_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_trip_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';
import 'package:butlery/repositories/firebase/firebase_week_review_repository.dart';
import 'package:butlery/repositories/firebase/firebase_weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/household_absence_store.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/household_week_owner_resolver.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_dish_wish_repository.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/repositories/interfaces/own_upcoming_weeks_reader.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/week_plan_router.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';
import 'package:butlery/services/family/household_recipe_pool_service.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/family/own_trip_store.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/household_week_live_service.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/viewmodels/menu/portion_household_reader.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

abstract final class WeekPlanRegistrations {
  /// Concrete types for the two stores; only the router is registered under
  /// [WeeklyMenuPlanRepository], so every reader of the week goes through it.
  static void register(GetIt container) {
    // The boxes the person's picker shows, asked at save time: the pantry's
    // scope registers per signed-in scope, after this module.
    Future<String?> mealBoxHousehold(String userId) async =>
        container.isRegistered<HouseholdPantryScope>()
        ? container<HouseholdPantryScope>().mealBoxHouseholdIdFor(userId)
        : null;
    container.registerLazySingleton<FirebaseWeeklyMenuPlanRepository>(
      () => FirebaseWeeklyMenuPlanRepository(
        authRepository: container<AuthRepository>(),
        auditRepository: container<FirebaseAuditRepository>(),
        mealBoxHousehold: mealBoxHousehold,
      ),
    );
    // The person's own weeks, never the household's: the router would hand
    // back the household week the sheet is shown over.
    container.registerLazySingleton<OwnUpcomingWeeksReader>(
      () => container<FirebaseWeeklyMenuPlanRepository>(),
    );
    container.registerLazySingleton<FirebaseHouseholdWeekPlanRepository>(
      () => FirebaseHouseholdWeekPlanRepository(
        authRepository: container<AuthRepository>(),
        auditRepository: container<FirebaseAuditRepository>(),
        mealBoxHousehold: mealBoxHousehold,
        homeHouseholdFor: homeHouseholdFromProfile(container),
      ),
    );
    // Hushållet del 6b: the household's dish wishes.
    container.registerLazySingleton<HouseholdDishWishRepository>(
      () => FirebaseHouseholdDishWishRepository(
        authRepository: container<AuthRepository>(),
        auditRepository: container<FirebaseAuditRepository>(),
      ),
    );
    container.registerLazySingleton<HouseholdDishWishService>(() {
      final service = HouseholdDishWishService(
        repository: container<HouseholdDishWishRepository>(),
      );
      // A saved household week takes its wished dishes. Followed from the
      // first use on: before it this session knows no wish to delete.
      if (container.isRegistered<WeeklyMenuPlanService>()) {
        service.followSavedWeeks(
          container<WeeklyMenuPlanService>().savedHouseholdWeeks,
        );
      }
      return service;
    });
    // "Ta med nästa vecka" (BUT-2541), with a household and without.
    container.registerLazySingleton<NextWeekService>(
      () => NextWeekService(
        currentUserId: () => container.isRegistered<PermissionService>()
            ? container<PermissionService>().currentUserId
            : null,
        isAdult: () =>
            container<OwnProfileReader>().currentUserProfile?.isAccountAdult ??
            false,
        householdIdFor: (userId) =>
            container<HouseholdWeekScope>().householdIdFor(userId),
        wishes: () => container<HouseholdDishWishService>(),
        recipes: () => container<UnifiedRecipeService>(),
        sharedRecipesFor: (userId) async =>
            container.isRegistered<HouseholdRecipePoolService>()
            ? container<HouseholdRecipePoolService>().sharedRecipesFor(userId)
            : const [],
      ),
    );
    // Hushållet del 5b: the members' trips, and the person's own trip kept
    // on the device. The uid only keys that copy and names the traveller.
    container.registerLazySingleton<OwnTripStore>(() => const OwnTripStore());
    container.registerLazySingleton<HouseholdTripRepository>(
      () => FirebaseHouseholdTripRepository(
        authRepository: container<AuthRepository>(),
        auditRepository: container<FirebaseAuditRepository>(),
      ),
    );
    container.registerLazySingleton<HouseholdTripService>(
      () => HouseholdTripService(
        repository: container<HouseholdTripRepository>(),
        store: container<OwnTripStore>(),
        currentUserId: () => container.isRegistered<PermissionService>()
            ? container<PermissionService>().currentUserId
            : null,
      ),
    );
    container.registerLazySingleton<HouseholdWeekScope>(() {
      final resolve = HouseholdWeekOwnerResolver(
        lookup:
            container<FirebaseHouseholdWeekPlanRepository>().householdWeekOwner,
        start:
            container<FirebaseHouseholdWeekPlanRepository>().startHouseholdWeek,
        // The profile role registers after this module; read at call time.
        isAdult: () =>
            container<OwnProfileReader>().currentUserProfile?.isAccountAdult ??
            false,
      ).call;
      return HouseholdWeekScope(
        enabled: () => container<FeatureFlagService>().isEnabled(
          FeatureFlags.enableHouseholdWeek,
        ),
        resolve: (userId) async {
          final householdId = await resolve(userId);
          // This is where the app learns that no household week applies to
          // the person any more (they left, or the household is gone): the
          // trip copy goes with it. A copy from another household is thrown
          // away by `ownTrip` itself.
          if (householdId == null) {
            container<HouseholdTripService>().forgetHousehold();
          }
          return householdId;
        },
        absence: HouseholdAbsenceStore(
          HouseholdAbsenceKind.week,
          currentUserId: () => container<AuthRepository>().currentUserId,
        ),
      );
    });
    // One router: the week reads and the household week's listener must
    // agree on which household is in scope.
    WeekPlanRouter? router;
    WeekPlanRouter routerOf() => router ??= WeekPlanRouter(
      personal: container<FirebaseWeeklyMenuPlanRepository>(),
      household: container<FirebaseHouseholdWeekPlanRepository>(),
      scope: container<HouseholdWeekScope>(),
      householdWatcher: container<FirebaseHouseholdWeekPlanRepository>().live,
    );
    container.registerLazySingleton<WeeklyMenuPlanRepository>(routerOf);
    // Hushållet del 8 "Hur gick veckan": the week the router would show, the
    // pantry "Lagat idag" takes from, and the recipes Hem has loaded.
    container.registerLazySingleton<WeekReviewRepository>(
      () => FirebaseWeekReviewRepository(
        authRepository: container<AuthRepository>(),
        auditRepository: container<FirebaseAuditRepository>(),
      ),
    );
    container.registerLazySingleton<WeekReviewService>(
      () => WeekReviewService(
        repository: container<WeekReviewRepository>(),
        enabled: () => container<FeatureFlagService>().isEnabled(
          FeatureFlags.enableWeekReview,
        ),
        currentUserId: () => container.isRegistered<PermissionService>()
            ? container<PermissionService>().currentUserId
            : null,
        weekHouseholdIdFor: (userId) =>
            container<HouseholdWeekScope>().householdIdFor(userId),
        pantryHouseholdIdFor: (userId) async =>
            container.isRegistered<HouseholdPantryScope>()
            ? container<HouseholdPantryScope>().householdIdFor(userId)
            : null,
        readPantry: (userId) => container<PantryService>().getAll(userId),
        householdSize: leftoverHouseholdSize,
        portionHousehold: (week) =>
            container<PortionHouseholdReader>().forPlan(week),
        nextWeek: () => container<NextWeekService>(),
        libraryRecipe: (recipeId) =>
            container<UnifiedRecipeService>().libraryRecipeById(recipeId),
        otherRecipe: (ownerId, recipeId) => container<UnifiedRecipeService>()
            .fetchFriendRecipe(ownerId: ownerId, recipeId: recipeId),
      ),
      dispose: (service) => service.dispose(),
    );
    container.registerLazySingleton<HouseholdWeekLiveService>(
      () => HouseholdWeekLiveService(
        watcher: routerOf(),
        // The same id the week read is made for (`WeeklyMenuPlanService`).
        currentUserId: () =>
            container<OwnProfileReader>().currentUserProfile?.uid,
        accountChanges: container<AuthRepository>().authStateChanges().map(
          (user) => user?.uid,
        ),
      ),
    );
  }
}
