// At 200 % text on a small phone (360 × 640), the logout dialog and the
// deletion's re-authentication step fit: nothing overflows and the primary
// button is drawn.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/profile/dialogs/profile_dialogs.dart';

void main() {
  final sv = AppLocalizationsSv();

  Future<void> open(
    WidgetTester tester,
    Future<Object?> Function(BuildContext context) show,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        theme: AppTheme.lightTheme,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        // Above the navigator, so the dialog route gets the large text too.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => show(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('logout fits', (tester) async {
    await open(tester, ProfileDialogs.showLogoutDialog);

    expect(tester.takeException(), isNull);
    expect(find.widgetWithText(FilledButton, sv.profileLogout), findsOneWidget);
  });

  testWidgets('the password dialog fits', (tester) async {
    await open(tester, ProfileDialogs.showPasswordDialog);

    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('the deletion re-authentication step fits', (tester) async {
    await open(tester, ProfileDialogs.showDeletionReauthStep);

    expect(tester.takeException(), isNull);
    expect(
      find.widgetWithText(FilledButton, sv.accountDeletionReauthConfirm),
      findsOneWidget,
    );
  });
}
