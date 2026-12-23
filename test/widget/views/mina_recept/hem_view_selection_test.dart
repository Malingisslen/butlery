// HM-32: while several recipes are being chosen, Hem keeps its search field
// and chips, shows "Klar", and system back leaves the selection, not the app.

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/views/mina_recept/selection_box.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/search_filter/quick_filter_chips.dart';

import '../../../views/design_states/state_harness.dart';
import '../../../views/design_states/state_hosts.dart';
import '../../../views/design_states/state_host.dart';
import '../../../views/design_states/state_runner.dart';
import '../../../views/golden_linux/golden_hosts.dart';

final _row = StateRow(
  view: 'mina_recept',
  state: 'DEFAULT',
  drawing: '-',
  evidence: '-',
  host: '-',
  hostFile: '-',
  hostNote: null,
  block288Category: '-',
  ownerNow: null,
);

void main() {
  setUpAll(registerHostFallbacks);

  Future<void> onHem(
    WidgetTester tester,
    StateHost host,
    Future<void> Function() body, {
    Size size = stateSurface,
  }) async {
    final start = tester.binding.clock.now();
    await withClock(
      Clock(() => goldenNow.add(tester.binding.clock.now().difference(start))),
      () async {
        final run = await pumpState(
          tester,
          _row,
          Brightness.light,
          host: host,
          size: size,
        );
        await body();
        await finishState(tester, run);
      },
    );
  }

  testWidgets('choosing recipes keeps the search field and the chips, and '
      '"Klar" leaves the selection', (tester) async {
    // Tall enough that the recipe heading under the chips is built.
    await onHem(tester, minaReceptSelectingHost, () async {
      expect(find.byType(MinaReceptSelectionBox), findsOneWidget);
      expect(find.byType(ButlerySearchBox), findsOneWidget);
      expect(find.byType(QuickFilterChips), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Klar'));
      await tester.pumpAndSettle();

      expect(find.byType(MinaReceptSelectionBox), findsNothing);
      expect(find.widgetWithText(TextButton, 'Klar'), findsNothing);
    }, size: const Size(412, 1600));
  });

  testWidgets('"Klar" stays reachable when the recipes are scrolled', (
    tester,
  ) async {
    final host = minaReceptHostWith(selecting: true, grid: false);
    await onHem(tester, host, () async {
      final klar = find.widgetWithText(TextButton, 'Klar');
      final chips = find.byType(QuickFilterChips).hitTestable();
      // Premise: the chips stand right above the heading and are on screen.
      expect(chips, findsOneWidget);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
      await tester.pumpAndSettle();

      // The chips are gone, so the heading's own place has scrolled past.
      expect(chips, findsNothing);
      expect(klar.hitTestable(), findsOneWidget);
      // Pinned below the search box, not carried up to the top with the list.
      expect(
        tester.getTopLeft(klar).dy,
        greaterThan(
          tester.getBottomLeft(find.byType(ButlerySearchBox)).dy +
              AppDimensions.space8,
        ),
      );
    }, size: const Size(412, 780));
  });

  testWidgets('system back leaves the selection and stays on Hem', (
    tester,
  ) async {
    await onHem(tester, minaReceptSelectingHost, () async {
      expect(find.byType(MinaReceptSelectionBox), findsOneWidget);

      final handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(handled, isTrue);
      expect(find.byType(MinaReceptSelectionBox), findsNothing);
      expect(find.byType(ButlerySearchBox), findsOneWidget);
    });
  });

  testWidgets('the toggle beside the search field switches grid and list', (
    tester,
  ) async {
    await onHem(tester, minaReceptHost, () async {
      final toList = find.bySemanticsLabel(RegExp(r'^Listvy'));
      expect(toList, findsOneWidget);
      expect(
        tester.getCenter(toList).dx,
        greaterThan(tester.getTopRight(find.byType(ButlerySearchBox)).dx),
      );

      await tester.tap(toList);
      await tester.pumpAndSettle();

      expect(toList, findsNothing);
    });
  });
}
