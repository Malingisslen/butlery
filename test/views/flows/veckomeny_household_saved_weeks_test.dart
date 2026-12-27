/// BUT-2723: a household week with dishes keeps the saved-weeks row for an
/// adult, saying their own planning is still there.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

import 'veckomeny_flow_harness.dart';

final _sv = AppLocalizationsSv();

void main() {
  late VeckomenyFlowHarness h;

  setUp(() async {
    h = VeckomenyFlowHarness();
    await h.setUp();
  });

  tearDown(() => h.tearDown());

  Future<void> open(
    WidgetTester tester, {
    required bool household,
    bool adult = true,
  }) => withClock(Clock.fixed(flowMonday), () async {
    h.seedWeek(2);
    if (household) {
      final plan = h.repository.plans.values.single;
      h.repository.plans[plan.id] = WeeklyMenuPlan(
        id: plan.id,
        userId: plan.userId,
        weekStartDate: plan.weekStartDate,
        entries: plan.entries,
        createdAt: plan.createdAt,
        updatedAt: plan.updatedAt,
        householdId: 'hh1',
      );
    }
    if (!adult) {
      h.wishProfile.profile = h.wishProfile.profile.copyWith(isMinor: true);
    }
    await h.pump(tester);
    await tester.pumpAndSettle();
  });

  testWidgets('an adult with a household week that has dishes gets the row '
      'and the line', (tester) async {
    await open(tester, household: true);

    expect(find.text(_sv.menuSavedWeeksRow), findsOneWidget);
    expect(find.text(_sv.menuSavedWeeksOwnKept), findsOneWidget);
  });

  testWidgets('a teen gets neither', (tester) async {
    await open(tester, household: true, adult: false);

    expect(find.text(_sv.menuSavedWeeksRow), findsNothing);
    expect(find.text(_sv.menuSavedWeeksOwnKept), findsNothing);
  });

  testWidgets('without a household week there is neither', (tester) async {
    await open(tester, household: false);

    expect(find.text(_sv.menuSavedWeeksRow), findsNothing);
    expect(find.text(_sv.menuSavedWeeksOwnKept), findsNothing);
  });
}
