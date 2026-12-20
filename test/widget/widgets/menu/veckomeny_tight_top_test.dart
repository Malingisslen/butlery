/// The week menu's top is spaced by what is drawn (Malin 2026-12-20): the
/// Lista/Kalender tabs and the example chips keep their drawn height, answer
/// touches in the room the page leaves around them, and report 48 dp to a
/// screen reader. The shared tabs and chips stay as they were unless a caller
/// opts in with `tight`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/butlery_expanded_hit_area.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/navigation/underline_tabs.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';
import 'package:butlery/widgets/menu/week_edit/week_edit_preview_card.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

// The page around the tabs as VeckomenyBody builds it: a 4 dp padding above
// and below, and a row above that takes touches in its own box only.
Widget _page(Widget tabs) => createLocalizedTestApp(
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(key: Key('above'), height: 60),
      Padding(
        padding: const EdgeInsets.symmetric(
          vertical: VeckomenyViewModeToggle.tabReach,
        ),
        child: ButleryExpandedHitArea(
          reach: const EdgeInsets.symmetric(
            vertical: VeckomenyViewModeToggle.tabReach,
          ),
          child: Column(children: [tabs]),
        ),
      ),
    ],
  ),
);

Rect _tabRect(WidgetTester tester, String label) => tester.getRect(
  find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first,
);

void main() {
  group('Meny tabs', () {
    testWidgets('are 42 dp tall, the shared UnderlineTabs stay 48 dp', (
      tester,
    ) async {
      await tester.pumpWidget(
        _page(
          VeckomenyViewModeToggle(
            mode: VeckomenyViewMode.lista,
            onSelect: (_) {},
          ),
        ),
      );
      expect(
        _tabRect(tester, 'Lista').height,
        AppDimensions.underlineTabHeight,
      );

      await tester.pumpWidget(
        _page(
          UnderlineTabs<int>(
            values: const [0, 1],
            labelOf: (v) => 'Flik $v',
            selected: 0,
            onChanged: (_) {},
          ),
        ),
      );
      expect(
        _tabRect(tester, 'Flik 0').height,
        AppDimensions.minTouchTarget,
      );
    });

    testWidgets('answer touches 4 dp above and below, not 6', (tester) async {
      VeckomenyViewMode? picked;
      await tester.pumpWidget(
        _page(
          VeckomenyViewModeToggle(
            mode: VeckomenyViewMode.lista,
            onSelect: (m) => picked = m,
          ),
        ),
      );
      final rect = _tabRect(tester, 'Kalender');
      await tester.tapAt(rect.topCenter - const Offset(0, 3));
      expect(picked, VeckomenyViewMode.kalender);
      picked = null;
      await tester.tapAt(rect.bottomCenter + const Offset(0, 3));
      expect(picked, VeckomenyViewMode.kalender);
      picked = null;
      await tester.tapAt(rect.topCenter - const Offset(0, 6));
      expect(picked, isNull);
    });

    testWidgets('report a 48 dp tab to a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _page(
          VeckomenyViewModeToggle(
            mode: VeckomenyViewMode.lista,
            onSelect: (_) {},
          ),
        ),
      );
      final size = tester
          .getSemantics(find.bySemanticsLabel('Kalender'))
          .rect
          .size;
      expect(size.height, greaterThanOrEqualTo(AppDimensions.minTouchTarget));
      expect(size.width, greaterThanOrEqualTo(AppDimensions.minTouchTarget));
      handle.dispose();
    });
  });

  group('Meny example chips', () {
    Future<List<String>> pump(WidgetTester tester) async {
      final picked = <String>[];
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Padding(
            padding: const EdgeInsets.all(AppDimensions.space16),
            // Narrow enough to wrap the three chips onto more than one row.
            child: SizedBox(
              width: 200,
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  WeekEditExampleChips(onPick: picked.add),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      );
      return picked;
    }

    testWidgets('keep their drawn height and 12 dp between rows', (
      tester,
    ) async {
      await pump(tester);
      final chips = find.byType(ActionChip);
      final rows = <double>{
        for (var i = 0; i < 3; i++) tester.getRect(chips.at(i)).top,
      }.toList()..sort();
      expect(rows.length, greaterThan(1));
      final first = tester.getRect(chips.at(0));
      expect(first.height, lessThan(AppDimensions.minTouchTarget));
      expect(rows[1] - rows[0] - first.height, AppDimensions.space12);
    });

    testWidgets('a touch in the gap between two rows reaches the chip nearer', (
      tester,
    ) async {
      final picked = await pump(tester);
      final chips = find.byType(ActionChip);
      final upper = tester.getRect(chips.at(0));
      await tester.tapAt(upper.bottomCenter + const Offset(0, 4));
      expect(picked, hasLength(1));
      // 6 dp is the chip's whole reach; the gap's midpoint belongs to the
      // lower chip.
      final lower = tester.getRect(chips.at(2));
      await tester.tapAt(lower.topCenter - const Offset(0, 4));
      expect(picked, hasLength(2));
    });

    testWidgets('the first row answers 6 dp above, the last 6 dp below', (
      tester,
    ) async {
      final picked = await pump(tester);
      final chips = find.byType(ActionChip);
      await tester.tapAt(
        tester.getRect(chips.at(0)).topCenter - const Offset(0, 5),
      );
      expect(picked, hasLength(1));
      await tester.tapAt(
        tester.getRect(chips.at(2)).bottomCenter + const Offset(0, 5),
      );
      expect(picked, hasLength(2));
      await tester.tapAt(
        tester.getRect(chips.at(0)).topCenter - const Offset(0, 8),
      );
      expect(picked, hasLength(2));
    });

    testWidgets('each chip reports at least 48 dp to a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester);
      final labels = tester
          .widgetList<ButleryActionChip>(find.byType(ButleryActionChip))
          .map((c) => c.label);
      for (final label in labels) {
        final node = tester.getSemantics(find.bySemanticsLabel(label));
        expect(node.rect.height, greaterThanOrEqualTo(48), reason: label);
        expect(node.rect.width, greaterThanOrEqualTo(48), reason: label);
      }
      handle.dispose();
    });

    testWidgets('a chip that is not tight stays in its 48 dp box', (
      tester,
    ) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Center(
            child: ButleryActionChip(label: 'Vanlig', onPressed: () {}),
          ),
        ),
      );
      // Material pads the tap area of a default chip to 48 dp.
      expect(
        tester.getSize(find.byType(ActionChip)).height,
        AppDimensions.minTouchTarget,
      );
    });
  });
}
