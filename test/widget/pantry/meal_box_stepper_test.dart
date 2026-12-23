import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/pantry/meal_boxes/meal_box_stepper.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  testWidgets('counts inside one tinted box with 48 dp buttons', (
    tester,
  ) async {
    final counts = <int>[];
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Center(
          child: MealBoxStepper(
            value: 2,
            fewerLabel: 'Färre',
            moreLabel: 'Fler',
            onChanged: counts.add,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('meal-box-minus')));
    await tester.tap(find.byKey(const ValueKey('meal-box-plus')));

    expect(counts, [1, 3]);
    expect(
      tester.getSize(find.byKey(const ValueKey('meal-box-plus'))),
      const Size(48, 48),
    );

    final context = tester.element(find.byType(MealBoxStepper));
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(MealBoxStepper),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(
      (box.decoration as BoxDecoration).color,
      Theme.of(context).colorScheme.surfaceContainerHighest,
    );
    for (final key in ['meal-box-minus', 'meal-box-plus']) {
      final fill = tester.widget<Ink>(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(Ink),
        ),
      );
      expect(
        (fill.decoration! as BoxDecoration).color,
        context.modeColors.surfaceCard,
      );
    }
  });

  testWidgets('dark buttons stand out from their box', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Theme(
          data: AppTheme.darkTheme,
          child: Center(
            child: MealBoxStepper(
              value: 2,
              fewerLabel: 'Färre',
              moreLabel: 'Fler',
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );

    final box = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(MealBoxStepper),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    for (final key in ['meal-box-minus', 'meal-box-plus']) {
      final fill = tester.widget<Ink>(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(Ink),
        ),
      );
      expect(
        (fill.decoration! as BoxDecoration).color,
        isNot((box.decoration as BoxDecoration).color),
      );
    }
  });
}
