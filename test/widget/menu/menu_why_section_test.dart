import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/menu/menu_pick_reasons.dart';
import 'package:butlery/services/menu/wish_tally.dart';
import 'package:butlery/widgets/menu/menu_why_section.dart';

Widget _wrap(Widget child) => MaterialApp(
  locale: const Locale('sv'),
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  testWidgets('Varför? opens and closes the reasons', (tester) async {
    await tester.pumpWidget(
      _wrap(const MenuWhyToggle(reasons: [MenuPickReason.pantry])),
    );
    expect(find.text('Använder ingredienser du har hemma'), findsNothing);
    await tester.tap(find.text('Varför?'));
    await tester.pump();
    expect(find.text('Använder ingredienser du har hemma'), findsOneWidget);
    await tester.tap(find.text('Varför?'));
    await tester.pump();
    expect(find.text('Använder ingredienser du har hemma'), findsNothing);
  });

  testWidgets('no reasons says it was chance, never invents one', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const MenuWhyToggle(reasons: [])));
    await tester.tap(find.text('Varför?'));
    await tester.pump();
    expect(
      find.text('Inget särskilt skäl: den drogs bland dina recept.'),
      findsOneWidget,
    );
  });

  testWidgets('a safe card and a dish not cooked before are named so', (
    tester,
  ) async {
    for (final (reason, text) in [
      (MenuPickReason.safeCard, 'Säkert kort'),
      (MenuPickReason.brandNew, 'Ny, inte lagad förut'),
    ]) {
      await tester.pumpWidget(
        _wrap(MenuWhyToggle(key: ValueKey(reason), reasons: [reason])),
      );
      await tester.tap(find.text('Varför?'));
      await tester.pump();
      expect(find.text(text), findsOneWidget, reason: '$reason');
    }
  });

  testWidgets('the note says how many are safe cards and how they become '
      'more', (tester) async {
    await tester.pumpWidget(
      _wrap(const MenuWishTallyNote(tally: WishTally(met: 3, of: 5))),
    );
    expect(
      find.text(
        '3 av 5 är säkra kort. '
        'Fler rätter blir säkra kort när ni har lagat dem.',
      ),
      findsOneWidget,
    );
  });
}
