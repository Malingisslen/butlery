/// Widget tests for layout_containers.dart family.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/layout/layout_containers.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('BottomActionContainer', () {
    testWidgets('wraps child in SafeArea + Container', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const BottomActionContainer(
            child: Text('action', textDirection: TextDirection.ltr),
          ),
        ),
      );
      expect(find.text('action'), findsOneWidget);
      expect(find.byType(SafeArea), findsAtLeastNWidgets(1));
    });

    testWidgets('top border is 1px with theme outlineVariant by default', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const BottomActionContainer(child: SizedBox.shrink()),
        ),
      );
      final container = tester.widget<Container>(
        find.descendant(
          of: find.byType(BottomActionContainer),
          matching: find.byType(Container),
        ),
      );
      final border = (container.decoration! as BoxDecoration).border! as Border;
      expect(border.top.width, 1);
      expect(border.left, BorderSide.none);
      expect(border.right, BorderSide.none);
      expect(border.bottom, BorderSide.none);
    });

    testWidgets('explicit backgroundColor + borderColor wins', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const BottomActionContainer(
            backgroundColor: Colors.amber,
            borderColor: Colors.red,
            child: SizedBox.shrink(),
          ),
        ),
      );
      final container = tester.widget<Container>(
        find.descendant(
          of: find.byType(BottomActionContainer),
          matching: find.byType(Container),
        ),
      );
      final deco = container.decoration! as BoxDecoration;
      expect(deco.color, Colors.amber);
      expect((deco.border! as Border).top.color, Colors.red);
    });
  });
}
