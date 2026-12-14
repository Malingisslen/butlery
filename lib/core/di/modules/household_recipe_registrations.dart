/// The household's shared recipe collections (BUT-2561 del 3b), called from
/// `SocialModule` after the household repository.
library;

import 'package:get_it/get_it.dart';

import 'package:butlery/repositories/firebase/firebase_household_recipe_index_repository.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_recipe_index_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_recipe_pool_service.dart';

abstract final class HouseholdRecipeRegistrations {
  static void register(GetIt container) {
    container.registerLazySingleton<HouseholdRecipeIndexRepository>(
      () => FirebaseHouseholdRecipeIndexRepository(
        authRepository: container<AuthRepository>(),
      ),
    );
    container.registerLazySingleton<HouseholdRecipePoolService>(
      () => HouseholdRecipePoolService(
        // ContentModule registers the week scope; read at call time.
        householdIdFor: (uid) =>
            container<HouseholdWeekScope>().householdIdFor(uid),
        readHousehold: (id) => container<HouseholdRepository>().read(id),
        indexRepository: container<HouseholdRecipeIndexRepository>(),
      ),
      dispose: (s) => s.dispose(),
    );
  }
}
