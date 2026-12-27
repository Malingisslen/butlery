/// BUT-2670: an action on the week menu stays on the week on screen. The
/// calendar leaves the tree while a suggestion is generated and when the view
/// switches, and coming back must not move the screen to this week.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/weekly_menu_launch.dart';
import 'package:butlery/views/veckomeny_view.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_body.dart';

import 'veckomeny_flow_harness.dart';

final _sv = AppLocalizationsSv();

void main() {
  late VeckomenyFlowHarness h;

  setUp(() async {
    h = VeckomenyFlowHarness();
    await h.setUp();
    h.menu.next = {
      'Middag': [flowDinner(1), flowDinner(2), flowDinner(3)],
    };
  });

  tearDown(() => h.tearDown());

  final thisWeek = IsoWeekUtils.weekStartOf(flowMonday);
  final nextWeek = thisWeek.add(const Duration(days: 7));

  String weekId(DateTime start) => IsoWeekUtils.weekIdFor(flowUserId, start);

  WeeklyMenuPlanViewModel planVm(WidgetTester tester) =>
      Provider.of<WeeklyMenuPlanViewModel>(
        tester.element(find.byType(VeckomenyBody)),
        listen: false,
      );

  testWidgetsOnMonday('a suggestion for an empty next week lands there and '
      'leaves this week alone', (tester) async {
    h.seedWeek(3);
    await h.pump(tester);
    await tester.pumpAndSettle();
    final before = h.repository.plans[weekId(thisWeek)]!;

    unawaited(planVm(tester).nextWeek());
    await tester.pumpAndSettle();

    // Held, so the spinner is on screen and the calendar is out of the tree.
    final gate = h.menu.hold = Completer<void>();
    await tester.tap(h.generateButton);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();

    expect(planVm(tester).currentWeekStart, nextWeek);
    expect(h.repository.saves.map((p) => p.weekStartDate).toSet(), {nextWeek});
    expect(
      h.repository.plans[weekId(nextWeek)]!.entries.map((e) => e.recipeId),
      unorderedEquals(['dinner-1', 'dinner-2', 'dinner-3']),
    );
    expect(h.repository.plans[weekId(thisWeek)], same(before));
  });

  testWidgetsOnMonday('switching to Lista and back keeps the week on screen', (
    tester,
  ) async {
    await h.pump(tester);
    await tester.pumpAndSettle();
    unawaited(planVm(tester).nextWeek());
    await tester.pumpAndSettle();
    // With a suggestion on screen the two tabs draw different widgets, so the
    // calendar is mounted anew on the way back.
    await tester.tap(h.generateButton);
    await tester.pumpAndSettle();
    final reads = h.repository.fetches;

    for (final label in [
      _sv.weeklyMenuToggleList,
      _sv.weeklyMenuToggleCalendar,
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    expect(planVm(tester).currentWeekStart, nextWeek);
    expect(h.repository.fetches, reads);
  });

  testWidgetsOnMonday('opening on next week, as the planning reminder does, '
      'stays there once the calendar has mounted', (tester) async {
    await h.pump(
      tester,
      home: VeckomenyView(launch: WeeklyMenuLaunch(weekStart: nextWeek)),
    );
    await tester.pumpAndSettle();

    expect(planVm(tester).currentWeekStart, nextWeek);
  });

  // A screen that asks for this week by the clock moves the user off the week
  // they are on.
  test('only the listed places load this week by the clock', () {
    const allowed = {
      // "Gå till den här veckan".
      'lib/widgets/menu/calendar_weekly_menu_widget.dart': 1,
      // The group week's own screen, on opening it.
      'lib/views/group_weekly_menu_view.dart': 1,
      // Tonight's party from Hem, on a week of its own.
      'lib/views/hem/hem_party_opener.dart': 1,
    };
    final call = RegExp(
      r'loadWeek\(\s*(clock\.now\(\)|DateTime\.now\(\)|now)\s*\)',
    );
    final found = <String, int>{
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          if (call.allMatches(file.readAsStringSync()).length case final n
              when n > 0)
            file.path.replaceAll(r'\', '/'): n,
    };
    expect(found, allowed);
  });
}
