// Den smarta rutan del 1 (Malin 2026-12-04, stanna och fråga): the question
// the app asks before making a menu from a wish with an unread allergy word.
import 'dart:async';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/analytics/usage_tally_service.dart';
import 'package:butlery/widgets/menu/allergy_doubt_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';

/// Records what is counted; the count itself never finishes.
class _Tally extends Fake implements UsageTallyService {
  final counted = <AllergyQuestionAnswer>[];

  @override
  Future<void> countAllergyQuestion(AllergyQuestionAnswer answer) {
    counted.add(answer);
    return Completer<void>().future;
  }
}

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
    test('leaves what was typed and adds a line of its own', () {
      for (final wish in [
        '5 middagar, Nöttfri',
        'vi tål inte nöttfri mat, tacos på tisdag. ',
        '5 middagar\nnöttfri\n',
      ]) {
        expect(
          rewriteWishForAllergen(wish, suggested),
          '$wish\nTillägg: utan nötter',
        );
      }
    });

    test('puts the next allergen in the same line, once', () {
      const eggs = AllergyDoubt(phrase: 'ägg', suggestedAllergen: 'ägg');
      final one = rewriteWishForAllergen('5 middagar, nöttfri, ägg', suggested);
      final two = rewriteWishForAllergen(one, eggs);
      expect(two, '5 middagar, nöttfri, ägg\nTillägg: utan nötter, ägg');
      expect(rewriteWishForAllergen(two, suggested), two);
    });

    test('a diet is put right above the line', () {
      const diet = AllergyDoubt(phrase: 'vegna', suggestedDiet: 'veganskt');
      expect(
        rewriteWishForAllergen('5 vegna\nTillägg: utan ägg', diet),
        '5 veganskt\nTillägg: utan ägg',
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
      'utan nötter, vegna': 'utan nötter, vegna\nTillägg: veganskt',
      // The person said yes to the diet, so no "utan" may take it back.
      '5 middagar utan vegna': '5 middagar utan vegna\nTillägg: veganskt',
      'inte vegna': 'inte vegna\nTillägg: veganskt',
      'inte kött utan vegna': 'inte kött utan vegna\nTillägg: veganskt',
      // The word does not stand as asked about, so the line carries the yes.
      'Végna, 5 middagar': 'Végna, 5 middagar\nTillägg: veganskt',
    }.entries) {
      test('a yes makes "$wish" ask for it', () {
        expect(rewriteWishForAllergen(wish, diet), read);
      });
    }
  });

  group('the count of answers', () {
    late _Tally tally;

    setUp(() async {
      await TestServiceLocator.initialize();
      prod.ServiceLocator.initialize(DIContainer());
      tally = _Tally();
      TestServiceLocator.registerMock<UsageTallyService>(tally);
    });

    tearDown(() async {
      await TestServiceLocator.reset();
      prod.ServiceLocator.reset();
    });

    // `ask` returns the answer although the count hangs, so the menu does not
    // wait for it.
    testWidgets('a yes, a no and an edit are each counted once', (
      tester,
    ) async {
      expect(
        await ask(tester, suggested, 'Ja, utan nötter'),
        AllergyDoubtAnswer.useSuggestion,
      );
      expect(tally.counted, [AllergyQuestionAnswer.yes]);

      await ask(tester, suggested, 'Det är ingen allergi');
      await ask(tester, suggested, 'Ändra önskemålet');
      expect(tally.counted, [
        AllergyQuestionAnswer.yes,
        AllergyQuestionAnswer.no,
        AllergyQuestionAnswer.none,
      ]);
    });

    testWidgets('a dismissed question is counted as unanswered', (
      tester,
    ) async {
      AllergyDoubtAnswer? answer;
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  answer = await askAboutAllergyDoubt(context, suggested),
              child: const Text('öppna'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('öppna'));
      await tester.pumpAndSettle();
      expect(tally.counted, isEmpty);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(answer, AllergyDoubtAnswer.editWish);
      expect(tally.counted, [AllergyQuestionAnswer.none]);
    });
  });
}
