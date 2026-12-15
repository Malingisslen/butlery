/// The red suggestion row under an ingredient the household cannot eat, 360 dp
/// wide, light and dark.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/widgets/recipe/ingredient_suggestion_row.dart';

import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

const _boundary = ValueKey('ingredient-suggestion-row-boundary');
const _oat = IngredientSubstitution(name: 'havregrädde', ratio: 1);

class _MockFilter extends Mock implements SubstitutionSafetyFilter {}

class _MockSuggestions extends Mock implements SubstitutionSuggestionService {}

void main() {
  refuseUpdateOffLinux();

  setUpAll(() async {
    registerFallbackValue(<IngredientSubstitution>[]);
    registerFallbackValue(<String>{});
    await loadGoldenFonts();
  });

  for (final mode in [Brightness.light, Brightness.dark]) {
    final modeName = mode == Brightness.dark ? 'dark' : 'light';
    testWidgets(
      'ingredient_suggestion_row ($modeName)',
      (tester) async {
        tester.view.physicalSize = const Size(360, 80);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final filter = _MockFilter();
        when(
          () => filter.containedKeys(
            ingredientName: any(named: 'ingredientName'),
            allergenKeys: any(named: 'allergenKeys'),
          ),
        ).thenAnswer(
          (_) async =>
              const IngredientAllergenContains({'mjölk'}, lineIdentified: true),
        );
        when(
          () => filter.safeFor(
            candidates: any(named: 'candidates'),
            allergenKeys: any(named: 'allergenKeys'),
          ),
        ).thenAnswer((_) async => const [_oat]);
        final suggestions = _MockSuggestions();
        when(() => suggestions.suggestFor(any())).thenAnswer(
          (_) async => const [_oat],
        );

        await tester.pumpWidget(
          stateApp(
            mode: mode,
            home: Builder(
              builder: (context) => Scaffold(
                backgroundColor: Theme.of(context).colorScheme.surface,
                body: Align(
                  alignment: Alignment.topLeft,
                  child: RepaintBoundary(
                    key: _boundary,
                    child: SizedBox(
                      width: 360,
                      child: IngredientSuggestionRow(
                        ingredientName: 'grädde',
                        allergenKeys: const {'mjölk'},
                        onSwap: (_) {},
                        filter: filter,
                        suggestions: suggestions,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Byt till'), findsOneWidget);

        if (linuxGoldensCompareHere) {
          await expectScreenGolden(
            'goldens/ingredient_suggestion_row_$modeName.png',
            of: find.byKey(_boundary),
          );
        }
      },
      skip: !(linuxGoldensCompareHere || goldenSmokeRun),
    );
  }
}
