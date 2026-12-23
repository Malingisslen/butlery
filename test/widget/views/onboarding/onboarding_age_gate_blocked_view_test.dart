/// The page for someone under 15: the logo without a rule under it, a box
/// with the card's corners and a button with the app's rounded shape.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/onboarding/onboarding_age_gate_blocked_view.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/widgets/onboarding/onboarding_parts.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _Auth extends MockAuthService {
  final calls = <String>[];

  @override
  Future<void> deleteCurrentAuthUser() async => calls.add('delete');

  @override
  Future<void> signOut() async => calls.add('signOut');
}

void main() {
  final sv = AppLocalizationsSv();

  testWidgets('no rule under the logo, rounded box and button', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Theme(
          data: AppTheme.lightTheme,
          child: const OnboardingAgeGateBlockedView(),
        ),
      ),
    );

    expect(find.byType(OnboardingPlateRule), findsNothing);
    final box = tester.widget<ButleryOutlinedBox>(
      find
          .ancestor(
            of: find.text(sv.onboardingAgeGateParentTitle),
            matching: find.byType(ButleryOutlinedBox),
          )
          .first,
    );
    expect(box.radius, AppDimensions.radiusCard);
    final button = tester.widget<ButtonStyleButton>(
      find.descendant(
        of: find.byKey(const Key('onboarding_age_gate_signout_button')),
        matching: find.bySubtype<ButtonStyleButton>(),
        matchRoot: true,
      ),
    );
    final context = tester.element(find.text(sv.onboardingAgeGateSignOut));
    final shape =
        button.style?.shape?.resolve({}) ??
        Theme.of(context).filledButtonTheme.style?.shape?.resolve({}) ??
        Theme.of(context).elevatedButtonTheme.style?.shape?.resolve({});
    expect(
      (shape! as RoundedRectangleBorder).borderRadius,
      isNot(BorderRadius.zero),
    );
  });

  testWidgets('the sign-out button removes the account, then signs out', (
    tester,
  ) async {
    await GetIt.instance.reset();
    ServiceLocator.reset();
    final auth = _Auth();
    final container = DIContainer();
    container.container.registerSingleton<AuthService>(auth);
    ServiceLocator.initialize(container);
    addTearDown(() async {
      ServiceLocator.reset();
      await GetIt.instance.reset();
    });

    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const OnboardingAgeGateBlockedView(),
      ),
    );
    await tester.tap(find.text(sv.onboardingAgeGateSignOut));
    await tester.pump();

    expect(auth.calls, ['delete', 'signOut']);
  });
}
