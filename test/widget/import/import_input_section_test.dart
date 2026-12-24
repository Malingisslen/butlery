// The import field's clear button: shown only while there is text and the box
// is idle, and one tap asks the view to clear (the view's reset is pinned in
// import_draft_persistence_test.dart).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/views/smart_import/import_widgets.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  late TextEditingController controller;
  late FocusNode focusNode;
  late int cleared;

  setUp(() {
    controller = TextEditingController();
    focusNode = FocusNode();
    cleared = 0;
  });

  tearDown(() {
    controller.dispose();
    focusNode.dispose();
  });

  Future<void> pump(WidgetTester tester, {bool enabled = true}) =>
      tester.pumpWidget(
        createLocalizedTestApp(
          // The view rebuilds the section as the text changes; the listenable
          // stands in for that.
          child: ListenableBuilder(
            listenable: controller,
            builder: (_, _) => ImportInputSection(
              controller: controller,
              focusNode: focusNode,
              enabled: enabled,
              onChanged: (_) {},
              onClear: () => cleared++,
            ),
          ),
        ),
      );

  testWidgets('no clear button while the field is empty', (tester) async {
    await pump(tester);

    expect(find.byTooltip('Rensa'), findsNothing);
  });

  testWidgets('a field with text offers clear, and a tap asks for it', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'https://ica.se/recept/1');
    await tester.pump();

    await tester.tap(find.byTooltip('Rensa'));

    expect(cleared, 1);
  });

  testWidgets('no clear button while an import runs', (tester) async {
    controller.text = 'https://ica.se/recept/1';
    await pump(tester, enabled: false);

    expect(find.byTooltip('Rensa'), findsNothing);
  });
}
