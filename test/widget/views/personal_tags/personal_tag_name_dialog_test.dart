import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/personal_tags/personal_tag_name_dialog.dart';

Widget _host(Future<String?> Function(String) submit) => MaterialApp(
  theme: AppTheme.lightTheme,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('sv'),
  home: Scaffold(
    body: PersonalTagNameSheet(
      title: 'Skapa grupp',
      fieldLabel: 'Namn',
      confirmLabel: 'Skapa',
      emptyMessage: 'Gruppnamn krävs',
      submit: submit,
    ),
  ),
);

void main() {
  testWidgets('a failure stays in the sheet and keeps the typed name', (
    tester,
  ) async {
    await tester.pumpWidget(_host((_) async => 'Det gick inte'));
    await tester.enterText(find.byType(TextField), 'Frukost');
    await tester.tap(find.text('Skapa'));
    await tester.pumpAndSettle();

    expect(find.text('Det gick inte'), findsOneWidget);
    expect(find.text('Frukost'), findsOneWidget);
    expect(find.byType(PersonalTagNameSheet), findsOneWidget);
  });

  testWidgets('an empty name says so and does not submit', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      _host((_) async {
        calls++;
        return null;
      }),
    );
    await tester.tap(find.text('Skapa'));
    await tester.pumpAndSettle();

    expect(find.text('Gruppnamn krävs'), findsOneWidget);
    expect(calls, 0);
  });

  Widget opener() => MaterialApp(
    theme: AppTheme.lightTheme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('sv'),
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showPersonalTagNameSheet(
            context,
            title: 'Skapa grupp',
            fieldLabel: 'Namn',
            confirmLabel: 'Skapa',
            emptyMessage: 'Gruppnamn krävs',
            submit: (_) async => null,
          ),
          child: const Text('öppna'),
        ),
      ),
    ),
  );

  testWidgets('opens as a sheet with a close button, never a dialog', (
    tester,
  ) async {
    await tester.pumpWidget(opener());
    await tester.tap(find.text('öppna'));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Skapa grupp'), findsOneWidget);
    expect(find.byTooltip('Stäng'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Frukost');
    await tester.tap(find.text('Skapa'));
    await tester.pumpAndSettle();
    expect(find.byType(PersonalTagNameSheet), findsNothing);
  });

  testWidgets('the close button does nothing while the name is being saved, '
      'and closes the sheet once the save is done', (tester) async {
    final saving = Completer<String?>();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPersonalTagNameSheet(
                context,
                title: 'Skapa grupp',
                fieldLabel: 'Namn',
                confirmLabel: 'Skapa',
                emptyMessage: 'Gruppnamn krävs',
                submit: (_) => saving.future,
              ),
              child: const Text('öppna'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('öppna'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Frukost');
    await tester.tap(find.text('Skapa'));
    // The spinner animates for as long as the save is held.
    await tester.pump();

    await tester.tap(find.byTooltip('Stäng'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(PersonalTagNameSheet), findsOneWidget);

    saving.complete(null);
    await tester.pumpAndSettle();
    expect(find.byType(PersonalTagNameSheet), findsNothing);
  });

  testWidgets('fits at 320 dp and 200 % text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(opener());
    await tester.tap(find.text('öppna'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Skapa grupp'), findsOneWidget);
    await tester.ensureVisible(find.text('Skapa'));
    expect(find.text('Skapa'), findsOneWidget);
  });
}
