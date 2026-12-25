import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/menu/menu_pick_reasons.dart';
import 'package:butlery/services/menu/shared_fresh_foods.dart';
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
      _wrap(const MenuWishTallyNote(safeCards: WishTally(met: 3, of: 5))),
    );
    expect(
      find.text(
        '3 av 5 är säkra kort. '
        'Fler rätter blir säkra kort när ni har lagat dem.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('cheap is said first, then the food shared with another dish', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const MenuWhyToggle(
          reasons: [MenuPickReason.cheap, MenuPickReason.safeCard],
          sharedFood: SharedFood(food: 'spenat', dishTitle: 'Linssoppa'),
        ),
      ),
    );
    await tester.tap(find.text('Varför?'));
    await tester.pump();
    expect(
      [
        for (final chip in tester.widgetList<Chip>(find.byType(Chip)))
          (chip.label as Text).data,
      ],
      ['Billig', 'Delar spenat med Linssoppa', 'Säkert kort'],
    );
  });

  testWidgets('a shared food is a reason of its own in an ordinary week', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const MenuWhyToggle(
          reasons: [],
          sharedFood: SharedFood(food: 'spenat', dishTitle: 'Linssoppa'),
        ),
      ),
    );
    await tester.tap(find.text('Varför?'));
    await tester.pump();
    expect(find.text('Delar spenat med Linssoppa'), findsOneWidget);
    expect(find.textContaining('Inget särskilt skäl'), findsNothing);
  });

  testWidgets('a long dish name wraps whole at twice the text size on a '
      'narrow phone', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const dish = 'Krämig kycklinggryta med soltorkade tomater och spenat';
    await tester.pumpWidget(
      _wrap(
        const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          // What the thumbnail and the swap button leave of the row.
          child: SingleChildScrollView(
            child: SizedBox(
              width: 200,
              child: MenuWhyToggle(
                reasons: [MenuPickReason.cheap],
                sharedFood: SharedFood(food: 'grädde', dishTitle: dish),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Varför?'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final text = tester.renderObject<RenderParagraph>(
      find.text('Delar grädde med $dish'),
    );
    expect(text.didExceedMaxLines, isFalse);
    expect(text.size.width, lessThanOrEqualTo(200));
  });

  testWidgets('safe cards and cheap dishes fall short in one box', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const MenuWishTallyNote(
          safeCards: WishTally(met: 3, of: 5),
          cheap: WishTally(met: 1, of: 5),
        ),
      ),
    );
    expect(
      find.text(
        '3 av 5 är säkra kort. '
        'Fler rätter blir säkra kort när ni har lagat dem.\n'
        '1 av 5 rätter är billig.',
      ),
      findsOneWidget,
    );
  });

  for (final (tally, said) in const [
    (WishTally(met: 0, of: 5), '0 av 5 rätter är billiga.'),
    (WishTally(met: 1, of: 5), '1 av 5 rätter är billig.'),
    (WishTally(met: 3, of: 5), '3 av 5 rätter är billiga.'),
    (WishTally(met: 0, of: 1), 'Rätten är inte billig.'),
  ]) {
    testWidgets('says "$said"', (tester) async {
      await tester.pumpWidget(_wrap(MenuWishTallyNote(cheap: tally)));
      expect(find.text(said), findsOneWidget);
    });
  }
}
