/// BUT-928: the OCR confidence badge survives the photo→import-box handoff.
///
/// Shown when the route delivers an `ocrConfidence`, absent for plain text
/// entry, and gone once the photo's text is cleared away.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/views/smart_import_view.dart';
import 'package:butlery/widgets/import/confidence_indicator.dart';

import '../../test_support/base_unit_test.dart';
import 'import_box_support.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await setUpImportBox();
  });

  tearDown(tearDownImportBox);

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  testWidgets('shows the OCR confidence badge when handed off from photo OCR, '
      'and drops it when the text is cleared', (tester) async {
    await pumpImportBox(
      tester,
      SmartImportView.fromRouteArguments(
        const SmartImportRouteArgs(
          '2 dl mjölk\n1 msk smör',
          autoStart: false,
          ocrConfidence: 0.85,
        ),
      ),
    );

    expect(find.byType(ConfidenceIndicator), findsOneWidget);
    expect(
      find.text('85%'),
      findsOneWidget,
      reason: 'Same overall confidence value as the preview step.',
    );

    await tester.tap(find.byTooltip('Rensa'));
    await tester.pumpAndSettle();

    expect(find.byType(ConfidenceIndicator), findsNothing);
  });

  testWidgets('shows no badge for plain text entry (no OCR source)', (
    tester,
  ) async {
    await pumpImportBox(tester, const SmartImportView());

    expect(
      find.byType(ConfidenceIndicator),
      findsNothing,
      reason:
          'Confidence describes an OCR pass — pasted text has none, '
          'so showing a badge would be fabricated signal.',
    );
  });
}
