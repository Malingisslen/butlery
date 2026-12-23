// R-61: the card under the title is painted only when something is in it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/recipe/recipe_head_card.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  late Color surface;

  Future<void> pump(WidgetTester tester, List<Widget> children) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) {
            surface = context.modeColors.surfaceCard;
            return Column(children: [RecipeHeadCard(children: children)]);
          },
        ),
      ),
    );
  }

  final card = find.byKey(RecipeHeadCard.cardKey);

  testWidgets('with no children it takes no room and draws nothing', (
    tester,
  ) async {
    await pump(tester, const []);

    expect(tester.getSize(card).height, 0);
    expect(card, isNot(paints..rrect()));
  });

  testWidgets('children that draw nothing leave no empty card behind', (
    tester,
  ) async {
    await pump(tester, const [SizedBox.shrink(), SizedBox.shrink()]);

    expect(tester.getSize(card).height, 0);
    expect(card, isNot(paints..rrect()));
  });

  testWidgets('a child with a height gets a card with space around it', (
    tester,
  ) async {
    await pump(tester, const [SizedBox(height: 40)]);

    expect(tester.getSize(card).height, 40 + 2 * AppDimensions.space8);
    expect(
      card,
      paints..something(
        (method, args) =>
            method == #drawRRect && (args[1] as Paint).color == surface,
      ),
    );
  });
}
