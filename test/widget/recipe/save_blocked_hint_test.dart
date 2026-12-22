/// Megagenomgång A23: an unfinished recipe says why after a tap on Spara.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/viewmodels/recipe_form/recipe_save_blocker.dart';
import 'package:butlery/widgets/recipe/recipe_form/save_blocked_hint.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  testWidgets('each missing piece has its own sentence', (tester) async {
    final expected = {
      RecipeSaveBlocker.title: 'Skriv en titel för att kunna spara.',
      RecipeSaveBlocker.titleTooShort: 'Titeln är för kort',
      RecipeSaveBlocker.titleTooLong: 'Titeln är för lång',
      RecipeSaveBlocker.titleNotAllowed: 'Titeln har ett ord som inte tillåts',
      RecipeSaveBlocker.descriptionTooLong: 'Beskrivningen är för lång',
      RecipeSaveBlocker.descriptionNotAllowed:
          'Beskrivningen har ett ord som inte tillåts',
      RecipeSaveBlocker.ingredients:
          'Lägg till minst en ingrediens för att kunna spara.',
      RecipeSaveBlocker.instructions:
          'Lägg till minst ett steg för att kunna spara.',
      const RecipeSaveBlocker.ingredientTooLong(2): 'Ingrediens 3 är för lång',
      const RecipeSaveBlocker.ingredientNotAllowed(0):
          'Ingrediens 1 har ett ord som inte tillåts',
      const RecipeSaveBlocker.stepTooLong(4): 'Steg 5 är för långt',
      const RecipeSaveBlocker.stepNotAllowed(1):
          'Steg 2 har ett ord som inte tillåts',
      RecipeSaveBlocker.internal:
          'Formuläret kunde inte kontrolleras. Stäng och öppna receptet igen.',
    };
    for (final entry in expected.entries) {
      await tester.pumpWidget(
        createLocalizedTestApp(child: SaveBlockedHint(blockers: [entry.key])),
      );

      expect(find.text(entry.value), findsOneWidget, reason: '${entry.key}');
    }
  });

  testWidgets('every empty part is named, of the refused rows the first', (
    tester,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: const SaveBlockedHint(
          blockers: [
            RecipeSaveBlocker.title,
            RecipeSaveBlocker.ingredientTooLong(3),
            RecipeSaveBlocker.stepNotAllowed(0),
          ],
        ),
      ),
    );

    expect(find.text('Skriv en titel för att kunna spara.'), findsOneWidget);
    expect(find.text('Ingrediens 4 är för lång'), findsOneWidget);
    expect(find.textContaining('Steg 1'), findsNothing);
  });
}
