/// BUT-2518/2519: a recipe sub-heading names a group of rows, and under a
/// baked-in part says which recipe it came from, opening the original only
/// when that original is among the loaded recipes.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/recipe/recipe_section_heading.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/semantics_announcement.dart';

void main() {
  Widget host({
    String? sourceTitle,
    VoidCallback? onOpenSource,
  }) => createLocalizedTestApp(
    child: RecipeSectionHeading(
      label: 'Pot au feu',
      sourceTitle: sourceTitle,
      onOpenSource: onOpenSource,
    ),
  );

  testWidgets('the heading is a semantics header', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(host());

      final node = tester.getSemantics(find.text('POT AU FEU'));
      expect(node.getSemanticsData().flagsCollection.isHeader, isTrue);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('a source title shows as "från X"', (tester) async {
    await tester.pumpWidget(host(sourceTitle: 'Pot au feu (original)'));

    expect(find.text('från Pot au feu (original)'), findsOneWidget);
  });

  testWidgets('no source title shows no "från" line', (tester) async {
    await tester.pumpWidget(host());

    expect(find.textContaining('från'), findsNothing);
    expect(find.text('POT AU FEU'), findsOneWidget);
  });

  testWidgets('with onOpenSource the line is a labelled button that calls '
      'back', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      var opened = 0;
      await tester.pumpWidget(
        host(sourceTitle: 'Dillsås', onOpenSource: () => opened++),
      );

      expect(
        announcedLines(tester, find.text('från Dillsås')),
        contains('Öppna originalreceptet'),
      );
      await tester.tap(find.text('från Dillsås'));
      expect(opened, 1);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('the tappable source is drawn in the text colour, so it is seen '
      'on dark', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Theme(
          data: AppTheme.darkTheme,
          child: RecipeSectionHeading(
            label: 'Pot au feu',
            sourceTitle: 'Dillsås',
            onOpenSource: () {},
          ),
        ),
      ),
    );

    final line = tester.widget<Text>(find.text('från Dillsås'));
    expect(line.style?.color, AppTheme.darkTheme.colorScheme.onSurface);
  });

  testWidgets('without onOpenSource there is no button', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(host(sourceTitle: 'Dillsås'));

      expect(find.text('från Dillsås'), findsOneWidget); // positive anchor
      expect(
        find.bySemanticsLabel(RegExp('Öppna originalreceptet')),
        findsNothing,
      );
    } finally {
      handle.dispose();
    }
  });
}
