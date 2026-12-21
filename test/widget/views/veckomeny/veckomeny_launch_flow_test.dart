// Opening the week menu from the planning reminder: the week asked for is
// shown after the calendar's own opening read, then the wishes sheet comes up.

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'package:butlery/models/menu/weekly_menu_launch.dart';
import 'package:butlery/services/notifications/local_notification_payload_parser.dart';
import 'package:butlery/services/notifications/reminder_schedule.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_launch_flow.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_wish_flow.dart';
import 'package:butlery/widgets/menu/veckomeny_quick_picks.dart';

class _MockPlanVm extends Mock implements WeeklyMenuPlanViewModel {}

class _Host extends StatefulWidget {
  const _Host({this.launch, required this.log});

  final WeeklyMenuLaunch? launch;
  final List<String> log;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host>
    with VeckomenyWishFlow<_Host>, VeckomenyLaunchFlow<_Host> {
  @override
  WeeklyMenuLaunch? get launch => widget.launch;

  @override
  MenuWishFill? get activeFill => null;

  @override
  final FocusNode promptFocusNode = FocusNode();

  @override
  final TextEditingController promptController = TextEditingController();

  @override
  Future<void> runWeekAction(WeekAction action, {bool? pantryFocus}) async {}

  @override
  void pickWish(MenuWishFill fill) {}

  @override
  Future<void> openWishesSheet() async => widget.log.add('wishes');

  @override
  void initState() {
    super.initState();
    startLaunch();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  final now = DateTime(2026, 12, 20, 18);
  final nextWeek = DateTime(2026, 12, 21);
  late _MockPlanVm planVm;
  late List<String> log;

  setUp(() {
    log = [];
    planVm = _MockPlanVm();
    when(() => planVm.loadWeek(any())).thenAnswer((inv) async {
      log.add('load ${(inv.positionalArguments.single as DateTime).day}');
    });
  });

  setUpAll(() {
    registerFallbackValue(DateTime(2026));
    // The mock is a Listenable; Provider would warn that it never updates.
    Provider.debugCheckInvalidValueType = null;
  });

  Future<void> pump(WidgetTester tester, WeeklyMenuLaunch? launch) => withClock(
    Clock.fixed(now),
    () => tester.pumpWidget(
      Provider<WeeklyMenuPlanViewModel>.value(
        value: planVm,
        child: _Host(launch: launch, log: log),
      ),
    ),
  );

  testWidgets('reads the opening week, then the asked-for week, then opens '
      'the wishes', (tester) async {
    await pump(tester, WeeklyMenuLaunch(weekStart: nextWeek, openWishes: true));
    await tester.pump();

    expect(log, ['load 20', 'load 21', 'wishes']);
  });

  testWidgets('the tapped planning reminder opens next week with the '
      'wishes sheet', (tester) async {
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Europe/Stockholm'));
    final payload = PlanningReminderSchedule.times(
      now: now,
      weekday: DateTime.sunday,
      hour: 20,
      minute: 0,
    ).first.payload;

    await pump(tester, LocalNotificationPayloadParser.parse(payload));
    await tester.pump();

    expect(log, ['load 20', 'load 21', 'wishes']);
  });

  testWidgets('without openWishes only the week changes', (tester) async {
    await pump(tester, WeeklyMenuLaunch(weekStart: nextWeek));
    await tester.pump();

    expect(log, ['load 20', 'load 21']);
  });

  testWidgets('a plain open does nothing extra', (tester) async {
    await pump(tester, null);
    await tester.pump();

    expect(log, isEmpty);
  });

  testWidgets('leaving before the week has loaded opens no sheet', (
    tester,
  ) async {
    final gate = Future<void>.delayed(const Duration(milliseconds: 50));
    when(() => planVm.loadWeek(any())).thenAnswer((inv) async {
      log.add('load ${(inv.positionalArguments.single as DateTime).day}');
      await gate;
    });
    await pump(tester, WeeklyMenuLaunch(weekStart: nextWeek, openWishes: true));
    await tester.pump();

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 200));

    expect(log, isNot(contains('wishes')));
  });
}
