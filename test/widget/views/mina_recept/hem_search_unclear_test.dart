// BUT-2652: a no that Hem's search cannot read is asked about there too.
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/services/search_service.dart';
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../views/design_states/state_harness.dart';
import '../../../views/design_states/state_hosts.dart';
import '../../../views/design_states/state_runner.dart';
import '../../../views/golden_linux/golden_hosts.dart';

final _row = StateRow(
  view: 'mina_recept',
  state: 'DEFAULT',
  drawing: '-',
  evidence: '-',
  host: '-',
  hostFile: '-',
  hostNote: null,
  block288Category: '-',
  ownerNow: null,
);

void main() {
  setUpAll(registerHostFallbacks);

  testWidgets('"räkor kliar" says what it is unsure of', (tester) async {
    final start = tester.binding.clock.now();
    await withClock(
      Clock(() => goldenNow.add(tester.binding.clock.now().difference(start))),
      () async {
        final run = await pumpState(
          tester,
          _row,
          Brightness.light,
          host: minaReceptHostWith(selecting: false, grid: false),
          size: const Size(412, 1600),
        );
        final search = TestServiceLocator.get<SearchService>();
        when(() => search.searchRecipes(any(), any())).thenAnswer(
          (i) => RecipeSearchMatcher.filter(
            i.positionalArguments[0] as List<Recipe>,
            i.positionalArguments[1] as String,
          ),
        );
        await tester.enterText(find.byType(EditableText).first, 'räkor kliar');
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.textContaining('Vi är osäkra på ”kliar”'), findsOneWidget);
        await finishState(tester, run);
      },
    );
  });
}
