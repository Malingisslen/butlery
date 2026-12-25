// N-60 (Malin 2026-12-24): a food the app does not know at all is explained
// with "Säg vad varan är"; one it knows without figures keeps the picker.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/viewmodels/household_answers_viewmodel.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_ingredient_lists.dart';

import '../../../infrastructure/helpers/fake_household_meanings.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';

NutritionLine _missing(String name) => NutritionLine(
  name: name,
  storageKey: name,
  status: NutritionLineStatus.noMatch,
);

void main() {
  final sv = AppLocalizationsSv();
  final soy = food('sojasås', properties: {'soy'});

  Future<FakeHouseholdMeanings> pump(
    WidgetTester tester, {
    bool asks = true,
    bool adult = true,
  }) async {
    final service = FakeHouseholdMeanings(
      unknown: {'garam'},
      foods: [soy],
    );
    HouseholdAnswersViewModel? answers;
    if (asks) {
      answers = HouseholdAnswersViewModel(
        lines: const ['1 tsk garam', '2 dl teff'],
        service: service,
        search: (_) async => [soy],
        isAdult: () => adult,
      );
      addTearDown(answers.dispose);
      await answers.load();
    }
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Scaffold(
          body: ListenableBuilder(
            listenable: answers ?? ValueNotifier(0),
            builder: (_, _) => NutritionMissingList(
              lines: [_missing('garam'), _missing('teff')],
              onPick: (_) {},
              onEnterAmount: (_) {},
              answers: answers,
            ),
          ),
        ),
      ),
    );
    return service;
  }

  testWidgets('asks what an unknown food is, and stores the answer', (
    tester,
  ) async {
    final service = await pump(tester);
    expect(
      find.bySemanticsLabel(sv.a11yFoodSayWhat('garam')),
      findsOne,
    );
    expect(find.text(sv.nutritionPickFood), findsOne);

    await tester.tap(find.text(sv.foodSayWhat));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'soja');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('household-answer-sojasås')));
    await tester.pumpAndSettle();
    expect(service.writes.single.$2, 'sojasås');
    expect(find.text(sv.foodSayWhat), findsNothing);
  });

  testWidgets('keeps the picker where the answer is not asked', (tester) async {
    await pump(tester, asks: false);
    expect(find.text(sv.nutritionPickFood), findsNWidgets(2));
  });

  testWidgets('keeps the picker for a teenager', (tester) async {
    await pump(tester, adult: false);
    expect(find.text(sv.foodSayWhat), findsNothing);
    expect(find.text(sv.nutritionPickFood), findsNWidgets(2));
  });
}
