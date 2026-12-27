// A radio row draws a long word smaller instead of breaking it, also inside a
// dialog on a wide screen, where the dialog measures its body's height.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

void main() {
  const word = 'Veckohandlingslistan';

  Widget rows() => RadioGroup<int>(
    groupValue: 1,
    onChanged: (_) {},
    child: const ButleryRadioRow<int>(value: 1, title: word),
  );

  int lines(WidgetTester tester) {
    final paragraph = tester.renderObject<RenderParagraph>(find.text(word));
    return paragraph
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: word.length),
        )
        .map((box) => box.top)
        .toSet()
        .length;
  }

  for (final width in [320.0, 800.0]) {
    testWidgets('in a dialog $width wide at 200 % the word stays whole', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = width < 400 ? 2 : 4;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showButleryDialog<void>(
                context: context,
                builder: (_) => ButleryDialog(
                  title: 'T',
                  actions: const [],
                  content: rows(),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(lines(tester), 1);
      final dialog = tester.getRect(find.byType(RadioListTile<int>));
      expect(tester.getRect(find.text(word)).right, lessThan(dialog.right));
    });
  }
}
