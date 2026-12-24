// R-59: "Från {site}" beside the facts.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/views/recipe_detail/recipe_detail_shared_widgets.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/recipe/recipe_source_link.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';

const _source = 'https://www.ica.se/recept/pannkakor';

void main() {
  testWidgets('shows "Från {host}" as a control that opens the comparison', (
    tester,
  ) async {
    var taps = 0;
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Center(
            child: RecipeSourceLink(sourceUrl: _source, onTap: () => taps++),
          ),
        ),
      );

      expect(find.text('Från ica.se'), findsOneWidget);
      final node = tester.getSemantics(find.byKey(RecipeSourceLink.linkKey));
      expect(node.label, contains('ica.se'));
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

      await tester.tap(find.text('Från ica.se'));
      await tester.pump();

      expect(taps, 1);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('a source that is not a URL is plain text, not tappable', (
    tester,
  ) async {
    final recipe = RecipeFactory.build(sourceUrl: 'Mormors receptbok');
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => RecipeDetailSharedWidgets.buildSourceRow(
            context,
            recipe,
            onCompare: () {},
          ),
        ),
      ),
    );

    final text = find.text('Mormors receptbok');
    expect(text, findsOneWidget);
    expect(find.byType(RecipeSourceLink), findsNothing);
    expect(
      find.ancestor(of: text, matching: find.byType(ButleryTapTarget)),
      findsNothing,
    );
    expect(
      find.ancestor(of: text, matching: find.byType(GestureDetector)),
      findsNothing,
    );
  });
}
