/// Cooking mode with the household notice, the sign-in error above the form's
/// button, and the question about an under-15 birth year. Linux only, like the other baselines here.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/viewmodels/auth_viewmodel.dart';
import 'package:butlery/views/auth_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../design_states/hosts/review_hosts_a.dart' show reviewAHosts;
import '../design_states/hosts/task_hosts.dart' show cookingHost;
import '../design_states/state_harness.dart';
import '../design_states/state_host.dart';
import '../design_states/state_hosts.dart' show registerHostFallbacks;
import '../design_states/state_runner.dart';
import 'linux_golden_helper.dart';

class _Auth extends MockAuthService {
  @override
  bool isProviderOffered(SignInProvider provider) => true;
}

late _Auth _auth;

final _signInError = StateHost(
  build: (ctx) async {
    _auth = _Auth()..setAuthState(isAuthenticated: false, isLoading: false);
    TestServiceLocator.registerMock<AuthService>(_auth);
    TestServiceLocator.registerMock<AuthViewModel>(
      AuthViewModel(authService: _auth),
    );
    return const AuthView();
  },
  reach: (tester, ctx) async {
    _auth
      ..setAuthState(
        isAuthenticated: false,
        isLoading: false,
        error: 'Fel e-postadress eller lösenord. Kontrollera dina uppgifter.',
      )
      ..notifyListeners();
    await tester.pumpAndSettle();
  },
);

final _ageConfirm = StateHost(
  build: reviewAHosts['OnboardingView']!.build,
  reach: (tester, ctx) async {
    await tester.enterText(find.byType(TextField).first, '2015');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('onboarding.next')));
    await tester.pumpAndSettle();
  },
);

void main() {
  refuseUpdateOffLinux();
  final skip = !(linuxGoldensCompareHere || goldenSmokeRun);

  setUpAll(() async {
    registerHostFallbacks();
    await loadGoldenFonts();
  });

  for (final (name, host, size) in [
    (
      'lagning_hushall',
      cookingHost(
        householdAllergens: UserAllergenPreferences.none.copyWith(
          trackedAllergens: const {'laktos', 'nötter'},
        ),
      ),
      const Size(360, 800),
    ),
    ('inloggning_fel', _signInError, const Size(360, 740)),
    ('introduktion_alder_fraga', _ageConfirm, const Size(360, 800)),
  ]) {
    for (final mode in Brightness.values) {
      final file = '${name}_${mode.name}';
      testWidgets(file, (tester) async {
        await atFixedClock(tester, () async {
          final run = await pumpState(
            tester,
            StateRow(
              view: name,
              state: 'DEFAULT',
              drawing: '-',
              evidence: '-',
              host: '-',
              hostFile: '-',
              hostNote: null,
              block288Category: '-',
              ownerNow: null,
            ),
            mode,
            host: host,
            size: size,
          );
          if (linuxGoldensCompareHere) {
            await expectScreenGolden('goldens/$file.png');
          }
          await finishState(tester, run);
          expect(run.capture.overflows, isEmpty);
        });
      }, skip: skip);
    }
  }
}
