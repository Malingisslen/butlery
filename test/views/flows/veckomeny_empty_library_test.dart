import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/widgets/menu/calendar_weekly_menu_widget.dart';

import 'veckomeny_flow_harness.dart';

void main() {
  testWidgets('suggesting from the calendar explains an empty recipe library', (
    tester,
  ) async {
    final h = VeckomenyFlowHarness();
    await h.setUp(library: const []);
    addTearDown(h.tearDown);
    final sv = AppLocalizationsSv();
    await withClock(Clock.fixed(flowMonday), () async {
      await h.pump(tester);
      await tester.pumpAndSettle();
      expect(find.byType(CalendarWeeklyMenuWidget), findsOneWidget);
      expect(find.text(sv.errorNoRecipesAvailable), findsNothing);
      await tester.tap(h.generateButton);
      await tester.pumpAndSettle();
      expect(find.text(sv.errorNoRecipesAvailable), findsOneWidget);
      await tester.tap(find.text(sv.commonDismiss));
      await tester.pumpAndSettle();
      expect(find.byType(CalendarWeeklyMenuWidget), findsOneWidget);
      expect(h.repository.plans, isEmpty);
    });
  });
}
