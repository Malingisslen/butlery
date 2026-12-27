/// BUT-2711: a sheet that grows while another sheet covers it must still be
/// where the screen reader is told it is once the top one closes.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

Rect _announced(WidgetTester tester, Finder finder) {
  var node = tester.getSemantics(finder);
  var rect = node.rect;
  for (; node.parent != null; node = node.parent!) {
    if (node.transform != null) {
      rect = MatrixUtils.transformRect(node.transform!, rect);
    }
  }
  return rect;
}

void main() {
  final covers = <String, void Function(BuildContext)>{
    'another sheet': (context) => showButlerySheet<void>(
      context: context,
      builder: (_) => const SizedBox(height: 120, child: Text('on top')),
    ),
    'a dialog': (context) => showDialog<void>(
      context: context,
      builder: (_) => const Dialog(child: Text('on top')),
    ),
  };

  for (final MapEntry(key: name, value: cover) in covers.entries) {
    testWidgets('a sheet that grew under $name is announced where it is '
        'painted', (tester) async {
      final handle = tester.ensureSemantics();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);
      final extra = ValueNotifier<double>(0);
      addTearDown(extra.dispose);

      late BuildContext sheet;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showButlerySheet<void>(
                  context: context,
                  builder: (context) {
                    sheet = context;
                    return ValueListenableBuilder<double>(
                      valueListenable: extra,
                      builder: (context, height, _) => Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('first row'),
                          SizedBox(height: 100 + height),
                        ],
                      ),
                    );
                  },
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      cover(sheet);
      await tester.pumpAndSettle();
      extra.value = 300;
      await tester.pumpAndSettle();
      Navigator.of(sheet).pop();
      await tester.pumpAndSettle();

      final painted = tester.getRect(find.text('first row'));
      final announced = _announced(tester, find.text('first row'));
      expect(announced.top, closeTo(painted.top, 1));
      handle.dispose();
    });
  }
}
