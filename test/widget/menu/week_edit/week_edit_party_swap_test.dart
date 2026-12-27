/// BUT-2546: the swap preview for a party dinner says when the named dish
/// breaks a guest's diet, and when nobody has checked its diet or allergens.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';

import '../../../test_support/base_unit_test.dart';
import '../../../test_support/party_fixtures.dart';
import '../household_week_harness.dart';
import 'week_edit_harness.dart';

const _household = UserAllergenPreferences(
  trackedAllergens: {},
  trackedDietary: {},
);

Recipe _dish(String id, TriState vegetarian) {
  final base = weRecipe(id);
  return base.copyWith(
    tagResult: base.tagResult!.copyWith(
      dietaryStatus: {'vegetarisk': vegetarian},
    ),
  );
}

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    weRegisterFallbacks();
  });

  setUp(weSetUpVoice);
  tearDown(weTearDownVoice);

  Future<void> preview(
    WidgetTester tester,
    Recipe named, {
    Set<String> needs = const {'vegetarisk'},
  }) async {
    await pumpWeekEdit(
      tester,
      hhWeek(
        [weDish(DayOfWeek.sat, 'Ost')],
        household: null,
      ).copyWith(parties: {DayOfWeek.sat: needs}),
      library: [named],
      scope: MealAllergenScope(household: _household),
    );
    await weSend(tester, 'byt lördag till ${named.title}');
  }

  testWidgets('a dish with meat is named as such and needs "Byt ändå"', (
    tester,
  ) async {
    await withClock(Clock.fixed(hhNow), () async {
      await preview(tester, _dish('Korvgryta', TriState.contains));

      expect(find.text('Innehåller kött eller fisk'), findsOneWidget);
      expect(find.text('Byt ändå'), findsOneWidget);
    });
  });

  testWidgets('a dish nobody checked for the diet is not offered as fine', (
    tester,
  ) async {
    await withClock(Clock.fixed(hhNow), () async {
      await preview(tester, _dish('Rotgryta', TriState.unknown));

      expect(
        find.text('Kosten är inte kontrollerad för Rotgryta.'),
        findsOneWidget,
      );
      expect(find.textContaining('Innehåller'), findsNothing);
    });
  });

  const notRead = 'Allergenerna är inte kontrollerade för Bönwok.';

  for (final nuts in [TriState.unknown, TriState.free]) {
    testWidgets('a dish with ${nuts.name} nuts at a nut-free party says it is '
        'not checked only when nobody has read them', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        await preview(
          tester,
          weRecipe('Bönwok', allergens: {'nötter': nuts, 'trädnötter': nuts}),
          needs: nutFree,
        );

        expect(find.textContaining('Bönwok'), findsWidgets);
        expect(find.text('Byt'), findsOneWidget);
        expect(
          find.text(notRead),
          nuts == TriState.unknown ? findsOneWidget : findsNothing,
        );
      });
    });
  }
}
