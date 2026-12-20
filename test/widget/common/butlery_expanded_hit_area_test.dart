import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/butlery_expanded_hit_area.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';

Widget _target(String label, VoidCallback onTap, {Key? key}) {
  return ButleryTapTarget(
    semanticLabel: label,
    onTap: onTap,
    tight: true,
    child: SizedBox(width: 100, height: 20, key: key),
  );
}

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  const reach = EdgeInsets.symmetric(vertical: 14);

  testWidgets('keeps the drawn size', (tester) async {
    await _pump(
      tester,
      ButleryExpandedHitArea(
        reach: reach,
        child: _target('open', () {}, key: const Key('box')),
      ),
    );
    expect(tester.getSize(find.byKey(const Key('box'))).height, 20);
    expect(tester.getSize(find.byType(ButleryExpandedHitArea)).height, 20);
  });

  testWidgets('a tap 10 dp outside the box hits, 30 dp outside does not', (
    tester,
  ) async {
    var taps = 0;
    await _pump(
      tester,
      ButleryExpandedHitArea(
        reach: reach,
        child: _target('open', () => taps++, key: const Key('box')),
      ),
    );
    final box = tester.getRect(find.byKey(const Key('box')));
    await tester.tapAt(box.bottomCenter + const Offset(0, 10));
    await tester.tapAt(box.topCenter - const Offset(0, 10));
    expect(taps, 2);
    await tester.tapAt(box.bottomCenter + const Offset(0, 30));
    await tester.tapAt(box.topCenter - const Offset(0, 30));
    expect(taps, 2);
  });

  testWidgets('reach stops on the side it is not given', (tester) async {
    var taps = 0;
    await _pump(
      tester,
      ButleryExpandedHitArea(
        reach: const EdgeInsets.only(bottom: 14),
        child: _target('open', () => taps++, key: const Key('box')),
      ),
    );
    final box = tester.getRect(find.byKey(const Key('box')));
    await tester.tapAt(box.topCenter - const Offset(0, 3));
    expect(taps, 0);
    await tester.tapAt(box.bottomCenter + const Offset(0, 3));
    expect(taps, 1);
  });

  testWidgets('two controls split the gap between them', (tester) async {
    var upper = 0;
    var lower = 0;
    await _pump(
      tester,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ButleryExpandedHitArea(
            reach: const EdgeInsets.only(bottom: 4),
            child: _target('a', () => upper++, key: const Key('a')),
          ),
          const SizedBox(height: 8),
          ButleryExpandedHitArea(
            reach: const EdgeInsets.only(top: 4),
            child: _target('b', () => lower++, key: const Key('b')),
          ),
        ],
      ),
    );
    final a = tester.getRect(find.byKey(const Key('a')));
    final b = tester.getRect(find.byKey(const Key('b')));
    await tester.tapAt(a.bottomCenter + const Offset(0, 2));
    await tester.tapAt(b.topCenter - const Offset(0, 2));
    expect((upper, lower), (1, 1));
    await tester.tapAt(a.bottomCenter + const Offset(0, 3));
    await tester.tapAt(a.bottomCenter + const Offset(0, 5));
    expect((upper, lower), (2, 2));
  });

  testWidgets(
    'a tight target reports a 48 x 48 semantics rect, layout intact',
    (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        ButleryExpandedHitArea(
          reach: reach,
          child: _target('open', () {}, key: const Key('box')),
        ),
      );
      final box = tester.getRect(find.byKey(const Key('box')));
      final rect = tester.getSemantics(find.bySemanticsLabel('open')).rect;
      final m = tester.getSemantics(find.bySemanticsLabel('open')).transform;
      final r = m == null ? rect : MatrixUtils.transformRect(m, rect);
      expect(r.width, 100);
      expect(r.height, 48);
      expect(r.center, box.center);
      expect(box.height, 20);
      handle.dispose();
    },
  );
}
