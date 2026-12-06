/// BUT-2535: "Från veckomenyn" on an empty shopping list asks the week menu
/// to run its own "Till inköpslistan" flow. A week with dishes starts it; an
/// empty or unread week leaves the user on Meny with nothing started.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/keyboard/app_actions.dart'
    show weekShoppingRequest;
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_shopping_flow.dart';

class _FakePlanVm extends Mock
    with ChangeNotifier
    implements WeeklyMenuPlanViewModel {}

class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> with VeckomenyShoppingFlow<_Host> {
  @override
  bool get isLiveMenu => false;

  @override
  void initState() {
    super.initState();
    initShoppingRequest();
  }

  @override
  void dispose() {
    disposeShoppingRequest();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

Future<_FakePlanVm> _pump(WidgetTester tester, {required int? dishes}) async {
  final vm = _FakePlanVm();
  when(() => vm.plannedDishCount).thenReturn(dishes);
  when(() => vm.runShoppingFlow(any())).thenAnswer((_) async {});
  await tester.pumpWidget(
    ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(
      value: vm,
      child: const MaterialApp(home: _Host()),
    ),
  );
  return vm;
}

void main() {
  setUpAll(() => registerFallbackValue(() async {}));

  testWidgets('a week with dishes starts the shopping flow', (tester) async {
    final vm = await _pump(tester, dishes: 3);
    weekShoppingRequest.value++;
    verify(() => vm.runShoppingFlow(any())).called(1);
  });

  testWidgets('an empty week starts nothing', (tester) async {
    final vm = await _pump(tester, dishes: 0);
    weekShoppingRequest.value++;
    verifyNever(() => vm.runShoppingFlow(any()));
  });

  testWidgets('a week not read yet starts nothing', (tester) async {
    final vm = await _pump(tester, dishes: null);
    weekShoppingRequest.value++;
    verifyNever(() => vm.runShoppingFlow(any()));
  });
}
