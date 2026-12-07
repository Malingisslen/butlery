/// The week stores and the router in front of them (BUT-2561), called from
/// `ContentModule`.
library;

import 'package:get_it/get_it.dart';

import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';
import 'package:butlery/repositories/firebase/firebase_weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/household_week_owner_resolver.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/week_plan_router.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

abstract final class WeekPlanRegistrations {
  /// Concrete types for the two stores; only the router is registered under
  /// [WeeklyMenuPlanRepository], so every reader of the week goes through it.
  static void register(GetIt container) {
    container.registerLazySingleton<FirebaseWeeklyMenuPlanRepository>(
      () => FirebaseWeeklyMenuPlanRepository(
        authRepository: container<AuthRepository>(),
        auditRepository: container<FirebaseAuditRepository>(),
      ),
    );
    container.registerLazySingleton<FirebaseHouseholdWeekPlanRepository>(
      () => FirebaseHouseholdWeekPlanRepository(
        authRepository: container<AuthRepository>(),
        auditRepository: container<FirebaseAuditRepository>(),
      ),
    );
    container.registerLazySingleton<HouseholdWeekScope>(
      () => HouseholdWeekScope(
        enabled: () => container<FeatureFlagService>().isEnabled(
          FeatureFlags.enableHouseholdWeek,
        ),
        resolve: HouseholdWeekOwnerResolver(
          lookup: container<FirebaseHouseholdWeekPlanRepository>()
              .householdWeekOwner,
          start: container<FirebaseHouseholdWeekPlanRepository>()
              .startHouseholdWeek,
          // The profile role registers after this module; read at call time.
          isAdult: () =>
              container<OwnProfileReader>()
                  .currentUserProfile
                  ?.isAccountAdult ??
              false,
        ).call,
      ),
    );
    container.registerLazySingleton<WeeklyMenuPlanRepository>(
      () => WeekPlanRouter(
        personal: container<FirebaseWeeklyMenuPlanRepository>(),
        household: container<FirebaseHouseholdWeekPlanRepository>(),
        scope: container<HouseholdWeekScope>(),
      ),
    );
  }
}
