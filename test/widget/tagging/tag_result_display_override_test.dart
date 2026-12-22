// A manual allergen correction is never invisible: the detail view says who
// changed what and offers the way back, or, for someone else's "free from",
// the yes it waits for (BUT-2607).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_correction.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/widgets/tagging/allergen_correction_line.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';

final _tagResult = TagResult(
  tags: const {},
  allergenStatus: const {'gluten': TriState.contains},
  dietaryStatus: const {},
  coverage: 1.0,
  generatedAt: DateTime(2026),
  generatorVersion: kTagGeneratorVersion,
);

AllergenCorrection _correction({
  TriState status = TriState.free,
  bool foundByApp = true,
  CorrectionSender sender = CorrectionSender.viewer,
  String? ownerName,
  bool confirmed = false,
  bool canConfirm = false,
  bool canReset = false,
}) => AllergenCorrection(
  allergenKey: 'gluten',
  status: status,
  foundByApp: foundByApp,
  sender: sender,
  ownerName: ownerName,
  confirmed: confirmed,
  canConfirm: canConfirm,
  canReset: canReset,
);

Future<void> _pump(
  WidgetTester tester,
  AllergenCorrection? correction, {
  ValueChanged<String>? onReset,
  ConfirmAllergen? onConfirm,
}) => tester.pumpWidget(
  createLocalizedTestApp(
    child: TagResultDisplay(
      tagResult: _tagResult,
      allergenStatusOf: _tagResult.getAllergenStatus,
      dietaryStatusOf: _tagResult.getDietaryStatus,
      corrections: [?correction],
      onResetAllergenOverride: onReset,
      onConfirmAllergen: onConfirm,
      showCoverage: false,
    ),
  ),
);

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  final sentences = <String, AllergenCorrection>{
    'Du har markerat gluten som ok. Appen hittade gluten.': _correction(),
    'Du har markerat att receptet innehåller gluten.': _correction(
      status: TriState.contains,
      foundByApp: false,
    ),
    'Anna har markerat gluten som ok. Appen hittade gluten.': _correction(
      sender: CorrectionSender.owner,
      ownerName: 'Anna',
    ),
    'Receptets ägare har markerat receptet som fritt från gluten.': _correction(
      sender: CorrectionSender.owner,
      foundByApp: false,
    ),
    'Anna har markerat att receptet innehåller gluten.': _correction(
      status: TriState.contains,
      foundByApp: false,
      sender: CorrectionSender.owner,
      ownerName: 'Anna',
    ),
    'Den du fick receptet av har markerat gluten som ok. Appen hittade gluten.':
        _correction(sender: CorrectionSender.giver),
    'Anna har markerat gluten som ok. Appen hittade gluten. Du har bekräftat '
        'det.': _correction(
      sender: CorrectionSender.owner,
      ownerName: 'Anna',
      confirmed: true,
    ),
  };
  for (final MapEntry(key: text, value: correction) in sentences.entries) {
    testWidgets('says "$text"', (tester) async {
      await _pump(tester, correction);

      expect(find.text(text), findsOneWidget);
    });
  }

  testWidgets('Återställ hands the allergen back to the caller', (
    tester,
  ) async {
    String? reset;
    await _pump(
      tester,
      _correction(canReset: true),
      onReset: (key) => reset = key,
    );

    await tester.tap(find.text('Återställ'));

    expect(reset, 'gluten');
  });

  testWidgets("someone else's correction has no Återställ", (tester) async {
    await _pump(
      tester,
      _correction(
        status: TriState.contains,
        sender: CorrectionSender.owner,
      ),
      onReset: (_) {},
      onConfirm: (_, {required confirmed}) {},
    );

    expect(find.byType(AllergenCorrectionLine), findsOneWidget);
    expect(find.text('Återställ'), findsNothing);
    expect(find.text('Ja, det stämmer'), findsNothing);
  });

  testWidgets('a free from that waits is confirmed with one tap', (
    tester,
  ) async {
    final answers = <(String, bool)>[];
    await _pump(
      tester,
      _correction(sender: CorrectionSender.owner, canConfirm: true),
      onReset: (_) => fail('the correction is not the reader\'s to reset'),
      onConfirm: (key, {required confirmed}) => answers.add((key, confirmed)),
    );

    expect(find.text('Återställ'), findsNothing);
    await tester.tap(find.text('Ja, det stämmer'));

    expect(answers, [('gluten', true)]);
  });

  testWidgets('a confirmed one is taken back with Återställ', (tester) async {
    final answers = <(String, bool)>[];
    await _pump(
      tester,
      _correction(sender: CorrectionSender.owner, confirmed: true),
      onReset: (_) => fail('the correction is not the reader\'s to reset'),
      onConfirm: (key, {required confirmed}) => answers.add((key, confirmed)),
    );

    expect(find.text('Ja, det stämmer'), findsNothing);
    await tester.tap(find.text('Återställ'));

    expect(answers, [('gluten', false)]);
  });

  testWidgets('without callbacks there is nothing to press', (tester) async {
    for (final correction in [
      _correction(canReset: true),
      _correction(canConfirm: true),
      _correction(confirmed: true),
    ]) {
      await _pump(tester, correction);
      expect(find.text('Återställ'), findsNothing);
      expect(find.text('Ja, det stämmer'), findsNothing);
    }
  });

  testWidgets('a waiting line fits a narrow phone at double text size', (
    tester,
  ) async {
    // Tall, since the sheet it sits in scrolls and this frame does not.
    tester.view.physicalSize = const Size(320, 3000);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await _pump(
      tester,
      _correction(sender: CorrectionSender.giver, canConfirm: true),
      onConfirm: (_, {required confirmed}) {},
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Ja, det stämmer'), findsOneWidget);
  });

  testWidgets('no correction shows no line', (tester) async {
    await _pump(tester, null);

    expect(find.byType(AllergenCorrectionLine), findsNothing);
  });
}
