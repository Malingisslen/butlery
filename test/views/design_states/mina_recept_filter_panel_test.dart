/// Intent: the filters open as a sheet from the bottom. On the smallest phone
/// at 200 % text the sheet stays inside the screen, scrolls its filter groups
/// and keeps "Visa N recept" reachable under them (A40 / 17-A5, Malin
/// 2026-12-20).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/views/mina_recept/filter_chip_helpers.dart';
import 'package:butlery/widgets/common/search_filter/filters_panel_widget.dart';

import '../golden_linux/golden_hosts.dart';
import 'state_harness.dart';
import 'state_hosts.dart';
import 'state_runner.dart';

const _screen = Size(360, 640);

void main() {
  setUpAll(registerHostFallbacks);

  testWidgets('with the sheet open at 360x640 and 200 % text it fits the '
      'screen and "Visa N recept" stays reachable', (tester) async {
    final run = await pumpState(
      tester,
      StateRow(
        view: 'mina_recept',
        state: 'DEFAULT',
        drawing: '-',
        evidence: '-',
        host: '-',
        hostFile: '-',
        hostNote: null,
        block288Category: '-',
        ownerNow: null,
      ),
      Brightness.light,
      size: _screen,
      textScale: 2.0,
      host: minaReceptHost,
    );

    // At 200 % text the Ikväll band makes Hem taller than the screen, so the
    // chip row starts below the fold. Scrolling Hem away leaves the library
    // header pinned at the top with the chip row right under it.
    final outer = tester
        .state<NestedScrollViewState>(find.byType(NestedScrollView))
        .outerController;
    outer.jumpTo(outer.position.maxScrollExtent);
    await tester.pump();
    await tester.tap(find.byType(MinaReceptFilterChip));
    // The sheet animates open and the host's looping animations keep
    // pumpAndSettle from returning.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 2));

    expect(
      find.byType(FiltersPanelWidget),
      findsOneWidget,
      reason: 'the sheet must be open for this measurement to mean anything',
    );
    final show = find.textContaining(RegExp(r'Visa \d+ recept'));
    expect(show, findsOneWidget);
    expect(
      tester.getRect(show).bottom,
      lessThanOrEqualTo(_screen.height),
      reason: 'the footer button stays on screen however tall the groups are',
    );
    await finishState(tester, run);
  });
}
