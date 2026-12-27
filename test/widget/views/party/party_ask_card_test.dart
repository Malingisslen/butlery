/// BUT-2546 (V-247): "Blir det bjudning på lördag?" is asked when the wish
/// counted more than the household, once per day and week.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/party_ask_store.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/party/party_ask_card.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/party_fixtures.dart';

class _MockWeek extends Mock implements WeeklyMenuPlanViewModel {}

class _MockRequest extends Mock implements ParsedMenuRequest {}

const _title = 'Blir det bjudning på lördag?';

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  _MockWeek week({int count = 8, int? wished = 8}) {
    final vm = _MockWeek();
    final request = _MockRequest();
    when(() => request.eaterCounts).thenReturn([
      if (wished != null)
        EaterCountPin(weekdayIndex: 6, mealType: 'middag', count: wished),
    ]);
    when(() => vm.lastParsedRequest).thenReturn(request);
    when(() => vm.plan).thenReturn(partyWeek(counts: {DayOfWeek.sat: count}));
    when(() => vm.onTrip).thenReturn(false);
    when(() => vm.selectionMode).thenReturn(false);
    return vm;
  }

  Future<void> pump(
    WidgetTester tester,
    _MockWeek vm, {
    bool on = true,
    double textScale = 1,
    ThemeData? theme,
  }) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScrollView: true,
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(value: vm),
            ChangeNotifierProvider<HouseholdWeekViewModel?>.value(value: null),
          ],
          child: Theme(
            data: theme ?? AppTheme.lightTheme,
            child: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: PartyAskCard(
                  partyEnabled: () => on,
                  householdSize: (_) => 3,
                  userId: () => 'u',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('asks when the wish counted more than the household', (
    tester,
  ) async {
    await pump(tester, week());

    expect(find.text(_title), findsOneWidget);
    expect(find.textContaining('8 äter.'), findsOneWidget);
    expect(
      tester.widget<Text>(find.textContaining('8 äter.')).style?.fontWeight,
      AppTextStyles.captionBase.fontWeight,
    );
    expect(find.text('Ja, planera'), findsOneWidget);
  });

  testWidgets('does not ask at the household size, without a wish or with the '
      'switch off', (tester) async {
    await pump(tester, week(count: 3, wished: 3));
    expect(find.text(_title), findsNothing);
    await pump(tester, week(wished: null));
    expect(find.text(_title), findsNothing);
    await pump(tester, week(), on: false);
    expect(find.text(_title), findsNothing);
  });

  testWidgets('Nej is remembered for that day and week', (tester) async {
    await pump(tester, week());

    await tester.tap(find.text('Nej'));
    await tester.pumpAndSettle();

    expect(find.text(_title), findsNothing);
    expect(find.text('Lördag har 8 portioner'), findsOneWidget);
    await pump(tester, week());
    expect(find.text(_title), findsNothing);
    expect(
      await const PartyAskStore().read('u'),
      contains('u_2099-W02|sat|done'),
    );
  });

  testWidgets('a question not yet answered is still there without the wish', (
    tester,
  ) async {
    await pump(tester, week());
    final later = week();
    when(() => later.lastParsedRequest).thenReturn(null);

    await pump(tester, later);

    expect(find.text(_title), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('holds at 200 % text, dark $dark', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await pump(
        tester,
        week(),
        textScale: 2,
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      );

      expect(find.text(_title), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('sign-out clears every account\'s posts', () async {
    await const PartyAskStore().write('u', {'w|sat|done'});

    await PartyAskStore.clearAll();

    expect(await const PartyAskStore().read('u'), isEmpty);
  });
}
