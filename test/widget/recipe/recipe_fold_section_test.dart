// A recipe-page section that starts folded: only its row and summary show
// until it is opened, and a second tap folds it again.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/recipe/recipe_fold_section.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Future<void> pump(WidgetTester tester, {bool open = false}) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: RecipeFoldSection(
          title: 'Lagade detta',
          summary: '2 inlägg',
          initiallyExpanded: open,
          child: const Text('innehåll'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('starts folded: summary shows, content is not built', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Lagade detta'), findsOneWidget);
    expect(find.text('2 inlägg'), findsOneWidget);
    expect(find.text('innehåll'), findsNothing);
  });

  testWidgets('a tap opens it and a second tap folds it', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Lagade detta'));
    await tester.pumpAndSettle();
    expect(find.text('innehåll'), findsOneWidget);
    await tester.tap(find.text('Lagade detta'));
    await tester.pumpAndSettle();
    expect(find.text('innehåll'), findsNothing);
  });

  testWidgets('initiallyExpanded shows the content at once', (tester) async {
    await pump(tester, open: true);
    expect(find.text('innehåll'), findsOneWidget);
  });

  testWidgets('rowPadding insets the row but not the opened content', (
    tester,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: const RecipeFoldSection(
          title: 'Lagade detta',
          initiallyExpanded: true,
          rowPadding: EdgeInsets.symmetric(horizontal: 16),
          child: Text('innehåll'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final title = tester.getTopLeft(find.text('Lagade detta')).dx;
    final content = tester.getTopLeft(find.text('innehåll')).dx;
    expect(title - content, 16);
  });
}
