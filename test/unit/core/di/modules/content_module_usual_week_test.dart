/// meny-inkop 3d: the menu service the app resolves reads the usual week's
/// middag days from the one in-memory holder, so a day turned off in "Fasta
/// dagar" reaches every wish.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/services/menu_service.dart';

void main() {
  test(
    'the registered MenuService follows the registered usual week',
    () async {
      SharedPreferences.setMockInitialValues({});
      final container = GetIt.asNewInstance();
      addTearDown(container.reset);
      await ContentModule().configure(container);
      // No Firebase here: the code lexicon stands in for the Firestore overlay,
      // and signed out the usual week keeps its days in memory.
      container
        ..allowReassignment = true
        ..registerSingleton<LexiconProvider>(const CodeLexiconProvider());
      if (container.isRegistered<PermissionService>()) {
        await container.unregister<PermissionService>();
      }

      final days = container<UsualWeekDays>();
      days
        ..toggleDinnerDay(DayOfWeek.fri)
        ..toggleDinnerDay(DayOfWeek.sat)
        ..toggleDinnerDay(DayOfWeek.sun);

      // Monday 6 April 2026.
      final parsed = await withClock(
        Clock.fixed(DateTime(2026, 4, 6, 9)),
        () => container<MenuService>().parsePrompt('7 middagar'),
      );

      expect(parsed!.dinnerDays, {1, 2, 3, 4});
      final middagar = parsed.slotRequests
          .where((s) => s.mealType == 'middag')
          .fold(0, (a, s) => a + s.totalCount);
      expect(middagar, 4);
    },
  );
}
