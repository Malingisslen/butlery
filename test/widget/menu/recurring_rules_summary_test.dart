// V-74: the one line on the "Fasta dagar" row.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/menu/lunchbox_days_store.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/widgets/menu/recurring_rules_entry_band.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

class _OwnProfile extends Mock implements OwnProfileReader {}

class _Profile extends Mock implements UserProfile {}

/// Holds the stored days back until [release] completes.
class _HeldStore extends LunchboxDaysStore {
  _HeldStore();

  final release = Completer<void>();

  @override
  Future<Set<DayOfWeek>> readDinnerDays(String userId) async {
    await release.future;
    return super.readDinnerDays(userId);
  }
}

void main() {
  final sv = lookupAppLocalizations(const Locale('sv'));

  RecurringDayRule rule(DayOfWeek day, String text, {bool paused = false}) =>
      RecurringDayRule(
        day: day,
        meal: MealSlot.middag,
        text: text,
        paused: paused,
      );

  test('every middag day and nothing else says only that', () {
    expect(
      usualWeekSummary(
        sv,
        dinnerDays: DayOfWeek.values.toSet(),
        lunchboxDays: const {},
        rules: const [],
      ),
      'Middag alla dagar',
    );
  });

  test('days in week order, lunchbox days, then active fixed days', () {
    expect(
      usualWeekSummary(
        sv,
        dinnerDays: {DayOfWeek.wed, DayOfWeek.mon},
        lunchboxDays: {DayOfWeek.sat, DayOfWeek.fri},
        rules: [
          rule(DayOfWeek.fri, 'Tacos'),
          rule(DayOfWeek.tue, 'Vegetariskt', paused: true),
          rule(DayOfWeek.mon, 'Fisk'),
        ],
      ),
      'Middag mån, ons · matlåda fre, lör · fisk mån · tacos fre',
    );
  });

  test('no middag day at all is said out loud', () {
    expect(
      usualWeekSummary(
        sv,
        dinnerDays: const {},
        lunchboxDays: const {},
        rules: const [],
      ),
      'Middag ingen dag',
    );
  });

  group('the row', () {
    late _HeldStore store;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await const LunchboxDaysStore().writeDinnerDays('u', {DayOfWeek.mon});
      await const LunchboxDaysStore().write('u', {DayOfWeek.fri});
    });

    // Built inside the test so the held read completes in the test's zone.
    Future<void> pump(WidgetTester tester, {required bool boxes}) {
      store = _HeldStore();
      final days = UsualWeekDays(currentUserId: () => 'u', store: store);
      addTearDown(days.dispose);
      return tester.pumpWidget(
        createLocalizedTestApp(
          child: RecurringRulesEntryBand(
            usualWeek: days,
            mealBoxesOn: () => boxes,
          ),
        ),
      );
    }

    testWidgets('says nothing until the stored days are read, then them', (
      tester,
    ) async {
      await pump(tester, boxes: true);
      await tester.pump();

      expect(find.text(sv.recurringRulesTitle), findsOneWidget);
      expect(find.textContaining('Middag'), findsNothing);

      store.release.complete();
      await tester.pumpAndSettle();

      expect(find.text('Middag mån · matlåda fre'), findsOneWidget);
    });

    testWidgets('has no lunchbox part with meal boxes switched off', (
      tester,
    ) async {
      await pump(tester, boxes: false);
      store.release.complete();
      await tester.pumpAndSettle();

      expect(find.text('Middag mån'), findsOneWidget);
    });

    testWidgets('names the person\'s own fixed days', (tester) async {
      final profile = _Profile();
      when(
        () => profile.recurringDayRules,
      ).thenReturn([rule(DayOfWeek.tue, 'Fisk')]);
      final own = _OwnProfile();
      when(() => own.currentUserProfile).thenReturn(profile);
      ServiceLocator.initialize(DIContainer());
      GetIt.instance.registerSingleton<OwnProfileReader>(own);
      addTearDown(() {
        GetIt.instance.unregister<OwnProfileReader>();
        ServiceLocator.reset();
      });

      await pump(tester, boxes: false);
      store.release.complete();
      await tester.pumpAndSettle();

      expect(find.text('Middag mån · fisk tis'), findsOneWidget);
    });
  });
}
