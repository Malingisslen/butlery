/// The week menu's cart: a week with dishes runs the list flow, an empty week
/// only opens the Inköp tab, and the label and mark follow the week's list.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/keyboard/app_actions.dart'
    show mainTabSwitchRequest;
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_cart.dart';
import 'package:butlery/widgets/common/buttons/butlery_cart_fab.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

class _FakePlanVm extends Mock
    with ChangeNotifier
    implements WeeklyMenuPlanViewModel {}

final _cart = find.byKey(const ValueKey('veckomeny-cart'));

class _Opened {
  int count = 0;
}

Future<_Opened> _pump(
  WidgetTester tester, {
  required bool hasEntries,
  bool onList = false,
  bool running = false,
  bool isLiveMenu = false,
}) async {
  final vm = _FakePlanVm();
  when(() => vm.hasEntries).thenReturn(hasEntries);
  when(() => vm.weekIsOnShoppingList).thenReturn(onList);
  when(() => vm.isShoppingFlowRunning).thenReturn(running);
  final opened = _Opened();
  await tester.pumpWidget(
    createLocalizedTestApp(
      child: Center(
        child: VeckomenyCart(
          planVm: vm,
          isLiveMenu: isLiveMenu,
          onOpenList: () => opened.count++,
        ),
      ),
    ),
  );
  return opened;
}

CartMark _mark(WidgetTester tester) =>
    tester.widget<ButleryCartFab>(_cart).mark;

void main() {
  setUp(() => mainTabSwitchRequest.value = -1);

  testWidgets('an empty week switches to the Inköp tab and opens no list', (
    tester,
  ) async {
    final opened = await _pump(tester, hasEntries: false);
    expect(_mark(tester), CartMark.none);

    await tester.tap(_cart);
    await tester.pump();

    expect(mainTabSwitchRequest.value, LayoutScaffolds.shoppingTab);
    expect(opened.count, 0);
  });

  testWidgets('a week with dishes opens the list flow and stays on Meny', (
    tester,
  ) async {
    final opened = await _pump(tester, hasEntries: true);

    await tester.tap(_cart);
    await tester.pump();

    expect(opened.count, 1);
    expect(mainTabSwitchRequest.value, -1);
  });

  testWidgets('marks plus before the week is on a list, check once it is, '
      'and labels it so', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, hasEntries: true);
    expect(_mark(tester), CartMark.plus);
    expect(find.bySemanticsLabel('Till inköpslista'), findsOneWidget);

    await _pump(tester, hasEntries: true, onList: true);
    expect(_mark(tester), CartMark.check);
    expect(
      find.bySemanticsLabel('Till inköpslista, veckan finns redan på listan'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a live menu carries no mark and still opens the list flow', (
    tester,
  ) async {
    final opened = await _pump(
      tester,
      hasEntries: false,
      onList: true,
      isLiveMenu: true,
    );
    expect(_mark(tester), CartMark.none);

    await tester.tap(_cart);
    expect(opened.count, 1);
    expect(mainTabSwitchRequest.value, -1);
  });

  testWidgets('is inert while the shopping flow runs', (tester) async {
    final handle = tester.ensureSemantics();
    final opened = await _pump(tester, hasEntries: true, running: true);

    await tester.tap(_cart, warnIfMissed: false);
    await tester.pump();

    expect(
      tester
          .getSemantics(_cart)
          .getSemanticsData()
          .hasAction(
            SemanticsAction.tap,
          ),
      isFalse,
      reason: 'a screen reader is not offered a tap while the flow runs',
    );
    expect(opened.count, 0);
    expect(mainTabSwitchRequest.value, -1);
    handle.dispose();
  });

  testWidgets('an empty week is inert too while the flow runs', (tester) async {
    await _pump(tester, hasEntries: false, running: true);

    await tester.tap(_cart, warnIfMissed: false);
    await tester.pump();

    expect(mainTabSwitchRequest.value, -1);
  });
}
