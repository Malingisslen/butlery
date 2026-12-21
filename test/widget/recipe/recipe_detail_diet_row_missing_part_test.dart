// BUT-2519: the detail's diet row must not call a dish with a missing
// baked-in part vegetarian.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/widgets/tagging/dietary_status_badge.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../views/design_states/hosts/recipe_hosts.dart'
    show recipeDetailHostFor;
import '../../views/design_states/state_harness.dart';
import '../../views/design_states/state_hosts.dart' show registerHostFallbacks;
import '../../views/design_states/state_runner.dart';

final _row = StateRow(
  view: 'receptdetalj',
  state: 'DEFAULT',
  drawing: '-',
  evidence: '-',
  host: '-',
  hostFile: '-',
  hostNote: null,
  block288Category: '-',
  ownerNow: null,
);

Recipe _vegetarian({required EmbeddedPartStatus partStatus}) {
  final recipe = RecipeFactory.build(id: 'r-vanilj', title: 'Vaniljpaj');
  recipe.core.tagResult = TagResult(
    tags: const {},
    allergenStatus: const {},
    dietaryStatus: const {'vegetarian': TriState.free},
    coverage: 1,
    generatedAt: DateTime(2026, 12, 1),
    generatorVersion: kTagGeneratorVersion,
  );
  recipe.core.embeddedParts = [
    EmbeddedPart(
      heading: 'Vaniljkräm',
      sourceTitle: 'Vaniljkräm',
      status: partStatus,
    ),
  ];
  return recipe;
}

Future<TriState> _shownVegetarian(
  WidgetTester tester,
  EmbeddedPartStatus partStatus,
) async {
  final run = await atFixedClock(
    tester,
    () => pumpState(
      tester,
      _row,
      Brightness.light,
      size: const Size(400, 3000),
      host: recipeDetailHostFor(
        _vegetarian(partStatus: partStatus),
        prefs: const UserAllergenPreferences(
          trackedAllergens: {},
          trackedDietary: {'vegetarian'},
        ),
      ),
    ),
  );
  // Spår B 3c: the diet badges sit in the sheet the Om receptet row opens.
  final about = find.text(AppLocalizationsSv().recipeAboutTitle);
  await Scrollable.ensureVisible(tester.element(about), alignment: 0.3);
  await tester.pump();
  await tester.tap(about);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  final badge = tester.widget<DietaryStatusBadge>(
    find.byWidgetPredicate(
      (w) => w is DietaryStatusBadge && w.diet == 'vegetarian',
    ),
  );
  await finishState(tester, run);
  return badge.status;
}

void main() {
  setUpAll(registerHostFallbacks);

  testWidgets('a dish whose parts are all in shows vegetarian as free', (
    tester,
  ) async {
    expect(
      await _shownVegetarian(tester, EmbeddedPartStatus.ready),
      TriState.free,
    );
  });

  testWidgets('a dish with a missing part shows vegetarian as unchecked', (
    tester,
  ) async {
    expect(
      await _shownVegetarian(tester, EmbeddedPartStatus.missing),
      TriState.unknown,
    );
  });
}
