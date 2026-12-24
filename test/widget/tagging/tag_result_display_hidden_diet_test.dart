// BUT-2576: the recipe's diet row never shows a diet hidden from users, with
// or without the user's tracked diets, even when the tagger says FREE.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';
import 'package:butlery/widgets/tagging/tag_result_display/status_rows.dart';

import '../../infrastructure/helpers/tagging_test_helper.dart';
import '../../infrastructure/helpers/widget_test_app.dart';

final _result = TaggingTestHelper.createTagResult(
  dietaryStatus: const {
    'aip-vänlig': TriState.free,
    'vegansk': TriState.free,
  },
);

Future<void> _pump(WidgetTester tester, {Set<String>? tracked}) async {
  await tester.pumpWidget(
    createLocalizedTestApp(
      wrapInScrollView: true,
      child: TagResultDisplay(
        tagResult: _result,
        allergenStatusOf: _result.getAllergenStatus,
        dietaryStatusOf: _result.getDietaryStatus,
        userDietaryPrefs: tracked,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<String> _shownDiets(WidgetTester tester) => [
  for (final row in tester.widgetList<StatusRow>(find.byType(StatusRow)))
    if (row.kind == ChoiceKeyKind.diet) row.keyName!,
];

void main() {
  testWidgets('no tracked diets: the FREE list leaves AIP out', (
    tester,
  ) async {
    await _pump(tester);
    expect(_shownDiets(tester), ['vegansk']);
  });

  testWidgets('AIP tracked beside vegansk: only vegansk is drawn', (
    tester,
  ) async {
    await _pump(tester, tracked: const {'aip-vänlig', 'vegansk'});
    expect(_shownDiets(tester), ['vegansk']);
  });

  testWidgets('AIP the only tracked diet: falls back to the FREE list', (
    tester,
  ) async {
    await _pump(tester, tracked: const {'aip-vänlig'});
    expect(_shownDiets(tester), ['vegansk']);
  });
}
