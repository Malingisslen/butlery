/// Emulator lane entrypoint (BUT-1730).
///
/// `flutter test` only runs a file on a device when it lives under
/// `integration_test/`, and each file there is a separate app build. Running
/// the emulator-only suites from one file keeps the lane to a single build.
/// A new `emulatorOnlySkip` suite must be added here, or it runs nowhere.
///
/// Run with the Firestore emulator up on the host:
/// `flutter test integration_test/emulator_lane_test.dart -d emulator-5554
///  --dart-define=USE_EMULATOR=true --dart-define=FIREBASE_EMULATOR_HOST=10.0.2.2`
library;

import 'package:integration_test/integration_test.dart';

import '../test/integration/firebase/repositories/firebase_recipe_repository_public_recipes_integration_test.dart'
    as public_recipes;
import '../test/integration/firebase/repositories/firebase_shared_recipe_repository_integration_test.dart'
    as shared_recipes;
import '../test/integration/firebase/repositories/friends_repository_integration_test.dart'
    as friends;
import '../test/integration/firebase/repositories/messaging_repository_integration_test.dart'
    as messaging;
import '../test/integration/firebase/repositories/offline_writes_integration_test.dart'
    as offline_writes;
import '../test/integration/firebase/repositories/shopping_collaborative_mutation_integration_test.dart'
    as shopping_transactions;
import '../test/integration/firebase/repositories/shopping_repository_integration_test.dart'
    as shopping;
import '../test/integration/firebase/repositories/usual_weeks_integration_test.dart'
    as usual_weeks;
import '../test/integration/firebase/repositories/user_repository_integration_test.dart'
    as users;
import '../test/integration/firebase/services/notification_analytics_integration_test.dart'
    as notification_analytics;
import '../test/integration/firebase/services/user_settings_persistence_integration_test.dart'
    as user_settings;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  shopping_transactions.main();
  shared_recipes.main();
  notification_analytics.main();
  friends.main();
  messaging.main();
  shopping.main();
  users.main();
  public_recipes.main();
  offline_writes.main();
  user_settings.main();
  usual_weeks.main();
}
