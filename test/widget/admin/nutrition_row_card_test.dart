import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/tagging/nutrition_review.dart';
import 'package:butlery/views/admin/nutrition_row_card.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';

NutritionReviewRow _row(NutritionRowVerdict verdict, {int uses = 0}) =>
    NutritionReviewRow(
      id: 'linser',
      sig: 'sig',
      name: 'linser',
      kind: 'food',
      foodId: '1',
      food: 'Mat',
      state: '-',
      gPerDl: '80',
      units: 'burk:240',
      check: 'agent',
      verdict: verdict,
      uncompared: false,
      uses: uses,
      comparisons: const [
        NutritionComparison(
          source: 'mvt',
          unit: 'dl',
          ours: '80',
          theirs: '100.0',
          foodName: 'a',
          deviation: -20,
          flagged: true,
          approx: false,
        ),
        NutritionComparison(
          source: 'usda',
          unit: 'dl',
          ours: '80',
          theirs: '70.0',
          foodName: 'b',
          deviation: 14,
          flagged: false,
          approx: false,
        ),
      ],
    );

const _lv = NutritionLvRef(
  name: 'Linser, gröna',
  unit: 'dl',
  grams: 95,
  approx: false,
);

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  Future<List<String>> pump(
    WidgetTester tester, {
    required NutritionRowVerdict verdict,
    required bool queued,
    NutritionLvRef? lv = _lv,
    int uses = 0,
  }) async {
    final taps = <String>[];
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: true,
        child: NutritionRowCard(
          row: _row(verdict, uses: uses),
          lv: lv,
          queued: queued,
          onApprove: () => taps.add('approve'),
          onWrong: () => taps.add('wrong'),
          onEdit: () => taps.add('edit'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return taps;
  }

  AppLocalizations l10n(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(NutritionRowCard)));

  ButleryTextButton button(WidgetTester tester, String name) =>
      tester.widget<ButleryTextButton>(
        find.byKey(ValueKey('nutrition-$name-linser')),
      );

  testWidgets('shows each source on its own line with a signed deviation', (
    tester,
  ) async {
    await pump(tester, verdict: NutritionRowVerdict.ok, queued: false);
    final l = l10n(tester);
    expect(
      find.text(l.adminNutritionCompareMvt('100.0', '80', '-20')),
      findsOne,
    );
    expect(
      find.text(l.adminNutritionCompareUsda('70.0', '80', '+14')),
      findsOne,
    );
    expect(
      find.text(l.adminNutritionCompareLv('95', 'dl', 'Linser, gröna')),
      findsOne,
    );
  });

  testWidgets('omits the weight-check line without a reference', (
    tester,
  ) async {
    await pump(
      tester,
      verdict: NutritionRowVerdict.ok,
      queued: false,
      lv: null,
    );
    final l = l10n(tester);
    expect(
      find.text(l.adminNutritionCompareLv('95', 'dl', 'Linser, gröna')),
      findsNothing,
    );
  });

  testWidgets('pills follow the verdict and uses shows only above zero', (
    tester,
  ) async {
    await pump(
      tester,
      verdict: NutritionRowVerdict.mixed,
      queued: false,
      uses: 3,
    );
    final l = l10n(tester);
    expect(find.text(l.adminNutritionVerdictDisagree), findsOneWidget);
    expect(find.text(l.adminNutritionRowUses(3)), findsOneWidget);

    await pump(tester, verdict: NutritionRowVerdict.ok, queued: false);
    expect(find.text(l.adminNutritionVerdictDisagree), findsNothing);
    expect(find.text(l.adminNutritionRowUses(0)), findsNothing);
  });

  testWidgets('a queued row disables all three actions', (tester) async {
    final taps = await pump(
      tester,
      verdict: NutritionRowVerdict.ok,
      queued: true,
    );
    for (final name in ['approve', 'wrong', 'edit']) {
      expect(button(tester, name).onPressed, isNull, reason: name);
    }
    expect(taps, isEmpty);
  });

  testWidgets('an unqueued row sends each action once', (tester) async {
    final taps = await pump(
      tester,
      verdict: NutritionRowVerdict.ok,
      queued: false,
    );
    for (final name in ['approve', 'wrong', 'edit']) {
      await tester.tap(find.byKey(ValueKey('nutrition-$name-linser')));
      await tester.pump();
    }
    expect(taps, ['approve', 'wrong', 'edit']);
  });
}
