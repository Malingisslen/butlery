import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/import/import_original_panel.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Future<void> pump(WidgetTester tester, String? text, List<String> lines) =>
      tester.pumpWidget(
        createLocalizedTestApp(
          child: SingleChildScrollView(
            child: ImportOriginalPanel(sourceText: text, uncertainLines: lines),
          ),
        ),
      );

  testWidgets('shows the source text, the caption and marks unsure lines', (
    tester,
  ) async {
    await pump(tester, '2 dl mjöl\nnågot oläsligt\nBlanda', ['något oläsligt']);

    expect(
      find.text('Det som är markerat är det vi är osäkra på.'),
      findsOneWidget,
    );
    final rich = tester.widget<SelectableText>(find.byType(SelectableText));
    final spans = [
      for (final span in rich.textSpan!.children!.cast<TextSpan>())
        if (span.text != '\n') span,
    ];
    expect(spans.map((s) => s.text), ['2 dl mjöl', 'något oläsligt', 'Blanda']);
    expect(spans[0].style?.backgroundColor, isNull);
    expect(spans[1].style?.backgroundColor, isNotNull);
    expect(spans[2].style?.backgroundColor, isNull);
  });

  testWidgets('shows an empty state when no text was kept', (tester) async {
    await pump(tester, null, const []);

    expect(find.byKey(const ValueKey('importOriginalEmpty')), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
  });
}
