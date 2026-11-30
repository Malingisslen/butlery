// meny-inkop 3d: the usual week in "Fasta dagar" shares one choice with the
// start screen, and shows the lunchbox row only with lunchboxes switched on.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/lunchbox_days_store.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/widgets/common/chips/butlery_filter_chip.dart';
import 'package:butlery/widgets/menu/usual_week_section.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

final _sv = AppLocalizationsSv();

void main() {
  late UsualWeekDays days;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    days = UsualWeekDays(currentUserId: () => 'u');
  });

  tearDown(() => days.dispose());

  Future<void> pump(WidgetTester tester, {required bool boxes}) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: SingleChildScrollView(
          child: UsualWeekSection(usualWeek: days, mealBoxesOn: () => boxes),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool selected(WidgetTester tester, String key) =>
      tester.widget<ButleryFilterChip>(find.byKey(ValueKey(key))).selected;

  testWidgets('shows the saved choice, not every day first', (tester) async {
    await const LunchboxDaysStore().writeDinnerDays('u', {DayOfWeek.mon});
    await const LunchboxDaysStore().write('u', {DayOfWeek.thu});

    await pump(tester, boxes: true);

    expect(selected(tester, 'dinner-day-mon'), isTrue);
    expect(selected(tester, 'dinner-day-tue'), isFalse);
    expect(selected(tester, 'lunchbox-day-thu'), isTrue);
    expect(find.text(_sv.usualWeekLunchboxHint), findsOneWidget);
  });

  testWidgets('a tap on a lunchbox day reaches the shared choice', (
    tester,
  ) async {
    await pump(tester, boxes: true);

    await tester.tap(find.byKey(const ValueKey('lunchbox-day-wed')));
    await tester.pumpAndSettle();

    expect(days.lunchboxDays, {DayOfWeek.wed});
    expect(selected(tester, 'lunchbox-day-wed'), isTrue);
  });

  testWidgets('a change made elsewhere shows here at once', (tester) async {
    await pump(tester, boxes: true);

    days.toggleDinnerDay(DayOfWeek.sun);
    await tester.pump();

    expect(selected(tester, 'dinner-day-sun'), isFalse);
  });

  testWidgets('with lunchboxes switched off only the middag row is there', (
    tester,
  ) async {
    await pump(tester, boxes: false);

    expect(find.byKey(const ValueKey('dinner-day-mon')), findsOneWidget);
    expect(find.byKey(const ValueKey('lunchbox-day-mon')), findsNothing);
  });
}
