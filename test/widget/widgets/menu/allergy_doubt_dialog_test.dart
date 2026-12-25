// Den smarta rutan del 1 (Malin 2026-12-04, stanna och fråga): the question
// the app asks before making a menu from a wish with an unread allergy word.
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/widgets/menu/allergy_doubt_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Future<AllergyDoubtAnswer?> ask(
    WidgetTester tester,
    AllergyDoubt doubt,
    String tap,
  ) async {
    AllergyDoubtAnswer? answer;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                answer = await askAboutAllergyDoubt(context, doubt),
            child: const Text('öppna'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('öppna'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tap));
    await tester.pumpAndSettle();
    return answer;
  }

  const suggested = AllergyDoubt(
    phrase: 'nöttfri',
    suggestedAllergen: 'nötter',
  );
  const unknown = AllergyDoubt(phrase: 'räkfritt');

  testWidgets('a suggestion asks "Menade du utan nötter?"', (tester) async {
    expect(
      await ask(tester, suggested, 'Ja, utan nötter'),
      AllergyDoubtAnswer.useSuggestion,
    );
  });

  testWidgets('the title of a suggestion names the allergen', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(child: const AllergyDoubtDialog(doubt: suggested)),
    );
    expect(find.text('Menade du utan nötter?'), findsOneWidget);
  });

  testWidgets('without a suggestion it names the word and offers no guess', (
    tester,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(child: const AllergyDoubtDialog(doubt: unknown)),
    );
    expect(find.textContaining('räkfritt'), findsWidgets);
    expect(find.textContaining('Ja, utan'), findsNothing);
  });

  testWidgets('"Ändra önskemålet" makes no menu', (tester) async {
    expect(
      await ask(tester, unknown, 'Ändra önskemålet'),
      AllergyDoubtAnswer.editWish,
    );
  });

  testWidgets('"Det är ingen allergi" goes on without the word', (
    tester,
  ) async {
    expect(
      await ask(tester, unknown, 'Det är ingen allergi'),
      AllergyDoubtAnswer.notAnAllergy,
    );
  });

  testWidgets('dismissing the question counts as changing the wish', (
    tester,
  ) async {
    AllergyDoubtAnswer? answer;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                answer = await askAboutAllergyDoubt(context, unknown),
            child: const Text('öppna'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('öppna'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(answer, AllergyDoubtAnswer.editWish);
  });

  group('rewriteWishForAllergen', () {
    test('puts "utan nötter" where the phrase stood', () {
      expect(
        rewriteWishForAllergen('5 middagar, Nöttfri', suggested),
        '5 middagar, utan nötter',
      );
    });

    test('takes the no before the phrase with it', () {
      const doubt = AllergyDoubt(phrase: 'mjökl', suggestedAllergen: 'mjölk');
      for (final (wish, meant) in const [
        ('5 middagar utan mjökl', '5 middagar utan mjölk'),
        ('5 middagar, inga mjökl', '5 middagar, utan mjölk'),
        ('vi tål inte mjökl', 'vi tål utan mjölk'),
        ('5 middagar unga mjökl', '5 middagar utan mjölk'),
        ('5 middagar tan mjökl', '5 middagar utan mjölk'),
      ]) {
        expect(rewriteWishForAllergen(wish, doubt), meant);
      }
    });

    test('appends it when the phrase is not found as written', () {
      expect(
        rewriteWishForAllergen('5 middagar', suggested),
        '5 middagar, utan nötter',
      );
    });

    test('leaves a wish without a suggestion alone', () {
      expect(rewriteWishForAllergen('räkfritt', unknown), 'räkfritt');
    });
  });

  group('a diet', () {
    const diet = AllergyDoubt(phrase: 'vegna', suggestedDiet: 'veganskt');

    testWidgets('is asked about by name', (tester) async {
      await tester.pumpWidget(
        createLocalizedTestApp(child: const AllergyDoubtDialog(doubt: diet)),
      );
      expect(find.text('Menade du veganskt?'), findsOneWidget);
      expect(
        find.text(
          '”vegna” kan gälla kost, så ingen meny skapas förrän du har svarat.',
        ),
        findsOneWidget,
      );
      expect(find.text('Ändra önskemålet'), findsOneWidget);
    });

    testWidgets('a yes takes the diet', (tester) async {
      expect(
        await ask(tester, diet, 'Ja, veganskt'),
        AllergyDoubtAnswer.useSuggestion,
      );
    });

    testWidgets('a no skips the word', (tester) async {
      expect(
        await ask(tester, diet, 'Nej, hoppa över ordet'),
        AllergyDoubtAnswer.notAnAllergy,
      );
    });

    for (final MapEntry(key: wish, value: read) in {
      'Vegna, 5 middagar': 'Veganskt, 5 middagar',
      'utan nötter, vegna': 'utan nötter, veganskt',
      // The person said yes to the diet, so no "utan" may take it back.
      '5 middagar utan vegna': '5 middagar, veganskt',
      '5 middagar, inte vegna': '5 middagar, veganskt',
      'inte vegna': 'veganskt',
      'inte kött utan vegna': 'inte kött, veganskt',
    }.entries) {
      test('a yes makes "$wish" ask for it', () {
        expect(rewriteWishForAllergen(wish, diet), read);
      });
    }
  });
}
