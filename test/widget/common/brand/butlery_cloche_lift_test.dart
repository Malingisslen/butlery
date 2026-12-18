import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/widgets/common/brand/butlery_cloche.dart';
import 'package:butlery/widgets/common/brand/butlery_cloche_lift.dart';

Widget _app({required bool lifted}) => MaterialApp(
  home: Scaffold(body: ButleryClocheLift(lifted: lifted)),
);

double _lift(WidgetTester tester) =>
    tester.widget<ButleryCloche>(find.byType(ButleryCloche)).lift;

void main() {
  testWidgets(
    'the cover rises over the lift token and returns over the return token',
    (
      tester,
    ) async {
      await tester.pumpWidget(_app(lifted: false));
      await tester.pumpWidget(_app(lifted: true));
      await tester.pump();
      await tester.pump(AppMotion.clocheReturn);
      expect(
        _lift(tester),
        lessThan(1),
        reason: 'the rise is slower than the return',
      );
      await tester.pump(AppMotion.clocheLift - AppMotion.clocheReturn);
      expect(_lift(tester), 1);

      await tester.pumpWidget(_app(lifted: false));
      await tester.pump();
      await tester.pump(AppMotion.clocheReturn);
      expect(_lift(tester), 0);
    },
  );
}
