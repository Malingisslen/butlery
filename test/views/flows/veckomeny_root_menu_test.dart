/// V-135: Meny has one ⋮, and it holds both the saved week's actions and the
/// suggestion's discard, under names that tell them apart.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_body.dart';
import 'package:butlery/widgets/menu/calendar/calendar_header.dart';

import 'veckomeny_flow_harness.dart';

void main() {
  late VeckomenyFlowHarness h;

  setUp(() async {
    h = VeckomenyFlowHarness();
    await h.setUp();
  });

  tearDown(() => h.tearDown());

  Future<void> openMenu(WidgetTester tester) async {
    await h.pump(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();
  }

  testWidgets('a week with dishes offers Välj flera, Kopiera och Rensa veckan '
      'in the one ⋮, and the week row has no menu of its own', (tester) async {
    h.seedWeek(2);
    await withClock(Clock.fixed(flowMonday), () => openMenu(tester));

    expect(find.text('Välj flera att flytta'), findsOneWidget);
    expect(find.text('Kopiera denna vecka → nästa vecka'), findsOneWidget);
    expect(find.text('Rensa veckan'), findsOneWidget);
    expect(find.text('Förkasta förslaget'), findsNothing);
    expect(find.byType(WeekNavHeader), findsOneWidget);
    expect(find.byTooltip('Fler åtgärder'), findsOneWidget);
  });

  testWidgets('Välj flera starts selection', (tester) async {
    h.seedWeek(2);
    await withClock(Clock.fixed(flowMonday), () => openMenu(tester));
    await tester.tap(find.text('Välj flera att flytta'));
    await tester.pumpAndSettle();

    final vm = Provider.of<WeeklyMenuPlanViewModel>(
      tester.element(find.byType(VeckomenyBody)),
      listen: false,
    );
    expect(vm.selectionMode, isTrue);
  });

  testWidgets('Rensa veckan empties the saved week', (tester) async {
    h.seedWeek(2);
    await withClock(Clock.fixed(flowMonday), () => openMenu(tester));
    await tester.tap(find.text('Rensa veckan'));
    await tester.pumpAndSettle();

    expect(find.text('Veckan rensad'), findsOneWidget);
    final vm = Provider.of<WeeklyMenuPlanViewModel>(
      tester.element(find.byType(VeckomenyBody)),
      listen: false,
    );
    expect(vm.hasEntries, isFalse);
  });

  testWidgets('Kopiera denna vecka copies it to the next', (tester) async {
    h.seedWeek(2);
    await withClock(Clock.fixed(flowMonday), () => openMenu(tester));
    await tester.tap(find.text('Kopiera denna vecka → nästa vecka'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fortsätt'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('an empty week offers none of the week actions', (tester) async {
    h.seedWeek(0);
    await withClock(Clock.fixed(flowMonday), () => openMenu(tester));

    expect(find.text('Välj flera att flytta'), findsNothing);
    expect(find.text('Rensa veckan'), findsNothing);
  });
}
