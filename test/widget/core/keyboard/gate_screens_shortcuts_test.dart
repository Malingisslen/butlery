// BUT-2727: Ctrl/Cmd+K opened the ingredient search on top of the introduction,
// the birth-year step included. The search and tab shortcuts work only once the
// main menu is there; the screens before it are asked with the real key layer.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/keyboard/app_actions.dart';
import 'package:butlery/core/keyboard/app_keyboard_layer.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/auth/provider_terms_viewmodel.dart';
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/views/auth/email_verification_view.dart';
import 'package:butlery/views/auth/provider_terms_view.dart';
import 'package:butlery/views/onboarding/onboarding_view.dart';
import 'package:butlery/widgets/common/feedback_fab.dart' show appNavigatorKey;
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';

import '../../../infrastructure/helpers/offline_banner_support.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _Users extends Mock implements UserService {}

class _Auth extends MockAuthService {
  @override
  String? get providerFirstName => 'Malin';

  @override
  bool get providerAccountCreatedHere => true;
}

void main() {
  late _Auth auth;
  late List<String?> opened;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await GetIt.instance.reset();
    prod.ServiceLocator.reset();
    opened = [];
    mainTabSwitchRequest.value = 0;
    auth = _Auth()..setAuthState(isAuthenticated: true);
    when(() => auth.reloadUser()).thenAnswer((_) async {});
    GetIt.instance
      ..registerFactory<OnboardingViewModel>(OnboardingViewModel.new)
      ..registerSingleton<AuthService>(auth);
    prod.ServiceLocator.initialize(DIContainer());
    ensureOfflineService();
  });

  tearDown(() async {
    mainTabSwitchRequest.value = 0;
    prod.ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Future<void> pumpApp(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: appNavigatorKey,
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        builder: (context, child) => AppKeyboardLayer(child: child!),
        onGenerateRoute: (settings) {
          opened.add(settings.name);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('opened')),
          );
        },
        home: home,
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 500));
  }

  final gates = <String, Widget Function()>{
    'the birth-year step': () => const OnboardingView(),
    'a later step of the introduction': () =>
        const OnboardingView(initialPage: 2),
    'the terms step': () => ProviderTermsView(
      viewModel: ProviderTermsViewModel(
        authService: auth,
        userService: _Users(),
      ),
    ),
    'the e-mail confirmation': () =>
        const EmailVerificationView(email: 'anna@example.com'),
  };

  for (final gate in gates.entries) {
    testWidgets('no shortcut leads away from ${gate.key}', (tester) async {
      await pumpApp(tester, gate.value());

      await press(tester, LogicalKeyboardKey.keyK);
      expect(opened, isEmpty);

      for (final key in [
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit4,
      ]) {
        await press(tester, key);
        expect(mainTabSwitchRequest.value, 0);
      }
    });
  }

  testWidgets('a page opened over the introduction is not closed by a tab '
      'shortcut', (tester) async {
    await pumpApp(tester, const OnboardingView(initialPage: 2));
    appNavigatorKey.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('on'))),
    );
    await tester.pump(const Duration(milliseconds: 500));

    await press(tester, LogicalKeyboardKey.digit2);

    expect(find.text('on'), findsOneWidget);
  });

  testWidgets('with the main menu there both work, and stop once it is gone', (
    tester,
  ) async {
    await pumpApp(
      tester,
      LayoutScaffolds.mainMenu(tabBuilder: (i) => Text('tab $i')),
    );
    await press(tester, LogicalKeyboardKey.digit3);
    expect(mainTabSwitchRequest.value, 2);
    await press(tester, LogicalKeyboardKey.keyK);
    expect(opened, [Routes.ingredientSearch]);

    await pumpApp(tester, const OnboardingView());
    appNavigatorKey.currentState!.popUntil((route) => route.isFirst);
    await tester.pump(const Duration(milliseconds: 500));
    opened.clear();
    await press(tester, LogicalKeyboardKey.keyK);
    expect(opened, isEmpty);
  });
}
