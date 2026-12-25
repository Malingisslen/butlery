/// V-131: an allergy word the reader does not know, with nothing to suggest,
/// stops and says so. It never guesses an allergen and never writes.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/week_edit_viewmodel.dart';
import 'package:butlery/models/tagging/tri_state.dart';

import '../../../test_support/base_unit_test.dart';
import '../household_week_harness.dart';
import 'week_edit_harness.dart';

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    weRegisterFallbacks();
  });

  setUp(weSetUpVoice);
  tearDown(weTearDownVoice);

  final nutty = weRecipe('Lasagne', allergens: {'nötter': TriState.contains});
  final week = hhWeek([
    weDish(DayOfWeek.tue, 'Lasagne'),
    weDish(DayOfWeek.wed, 'Tacos'),
  ], household: null);

  testWidgets('"utan räkfritt" names the word it does not know, offers no '
      'Ja or Nej and writes nothing; Okej closes it', (tester) async {
    await withClock(Clock.fixed(hhNow), () async {
      final rig = await pumpWeekEdit(tester, week, library: [nutty]);

      await weSend(tester, 'utan räkfritt');

      // Premise: the reader asked rather than read it as a plain swap.
      expect(rig.field.preview, isA<QuestionPreview>());
      expect(find.text('Jag förstod inte.'), findsOneWidget);
      expect(
        find.text(
          'Jag känner inte igen ”utan räkfritt” och gissar inte på allergier.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Menade du'), findsNothing);
      expect(find.text('Ja'), findsNothing);
      expect(find.text('Nej'), findsNothing);
      expect(find.text('Okej'), findsOneWidget);
      expect(find.textContaining('Byter'), findsNothing);
      expect(find.textContaining('Innehåller'), findsNothing);
      verifyNever(
        () => rig.service.saveRevision(any(), previous: any(named: 'previous')),
      );
      verifyNever(
        () => rig.service.replaceEntryRecipe(
          plan: any(named: 'plan'),
          entryId: any(named: 'entryId'),
          recipeId: any(named: 'recipeId'),
          recipeTitle: any(named: 'recipeTitle'),
          recipeImageUrl: any(named: 'recipeImageUrl'),
        ),
      );
      verifyNever(
        () => rig.service.removeEntry(
          plan: any(named: 'plan'),
          entryId: any(named: 'entryId'),
        ),
      );

      await tester.tap(find.text('Okej'));
      await tester.pumpAndSettle();
      expect(find.text('Jag förstod inte.'), findsNothing);
      verifyNever(
        () => rig.service.saveRevision(any(), previous: any(named: 'previous')),
      );
    });
  });

  testWidgets('a misspelled diet is asked about, and Ja reads the change '
      'again with the diet', (tester) async {
    await withClock(Clock.fixed(hhNow), () async {
      final rig = await pumpWeekEdit(tester, week, library: [nutty]);

      await weSend(tester, 'byt tisdag till vegna');

      expect(find.text('Menade du veganskt?'), findsOneWidget);
      expect(
        find.text('Jag känner inte igen ”vegna” och gissar inte på kost.'),
        findsOneWidget,
      );
      expect(find.text('Nej'), findsOneWidget);

      await tester.tap(find.text('Ja'));
      await tester.pumpAndSettle();

      expect(find.text('Menade du veganskt?'), findsNothing);
      expect(rig.field.preview, isNot(isA<QuestionPreview>()));
      expect(rig.field.preview, isNot(isA<NotUnderstoodPreview>()));
      verifyNever(
        () => rig.service.saveRevision(any(), previous: any(named: 'previous')),
      );
    });
  });
}
