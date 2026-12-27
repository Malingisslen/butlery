// The dialog asks for UsageTallyService with `tryGet`, so a dropped
// registration would stop the count without any other test noticing.
import 'package:butlery/core/di/modules/core_module.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/analytics/usage_tally_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Consents extends Fake implements ConsentService {
  final asked = <ConsentPurpose>[];

  @override
  Future<bool> hasConsent(ConsentPurpose purpose) async {
    asked.add(purpose);
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the core module registers the count behind the consent to '
      'analytics', () async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
    SharedPreferences.setMockInitialValues({});
    final container = GetIt.asNewInstance();
    await CoreModule().configure(container);
    // Registered after the module, as the signed-in user's scope is.
    final consents = _Consents();
    container.registerSingleton<ConsentService>(consents);

    await container<UsageTallyService>().countAllergyQuestion(
      AllergyQuestionAnswer.yes,
    );

    expect(consents.asked, [ConsentPurpose.analytics]);
  });
}
