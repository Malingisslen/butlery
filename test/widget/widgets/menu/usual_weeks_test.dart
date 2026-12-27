// BUT-2539: the usual weeks in "Fasta dagar", their sheets and the row in an
// empty week.

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/usual_weeks_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_week_row.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_week_text.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_weeks_section.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';
import 'usual_weeks_harness.dart';

final _sv = AppLocalizationsSv();

const _more = ValueKey('usual-weeks-more');
const _swap = ValueKey('usual-week-swap');

Finder _week(String id) => find.byKey(ValueKey('usual-week-$id'));

class _LeftoversOn extends Fake implements FeatureFlagService {
  @override
  bool isEnabled(String flag) => flag == FeatureFlags.enableLeftoverDinners;
}

void main() {
  setUp(BaseUnitTest.setupUnitWithProductionLocator);

  void usualTest(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        tester.view.physicalSize = const Size(400, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await withClock(Clock.fixed(usualNow), () => body(tester));
      });

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      createLocalizedTestApp(child: child, wrapInScrollView: true),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpSection(WidgetTester tester, UsualHarness h) => pump(
    tester,
    UsualWeeksSection(viewModel: h.viewModel(), mealBoxesOn: () => false),
  );

  Future<void> pumpRow(WidgetTester tester, UsualHarness h) => pump(
    tester,
    UsualWeekRow(
      viewModel: h.viewModel(),
      weekStart: DateTime(2026, 3, 9),
    ),
  );

  Future<void> press(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  usualTest('with the flag off no usual week shows anywhere', (tester) async {
    final h = await UsualHarness.start(tester, shared: usualPair());

    await pump(
      tester,
      Column(
        children: [
          UsualWeeksSection(
            viewModel: h.viewModel(enabled: false),
            mealBoxesOn: () => false,
          ),
          UsualWeekRow(
            viewModel: h.viewModel(enabled: false),
            weekStart: DateTime(2026, 3, 9),
          ),
        ],
      ),
    );

    expect(find.text('Barnvecka'), findsNothing);
    expect(find.byKey(_more), findsNothing);
    expect(find.text(_sv.recurringRulesTitle), findsOneWidget);
    expect(find.byKey(const ValueKey('dinner-day-mon')), findsOneWidget);
  });

  usualTest('one week keeps the days and offers a second', (tester) async {
    final h = await UsualHarness.start(tester);

    await pumpSection(tester, h);

    expect(find.byKey(const ValueKey('dinner-day-mon')), findsOneWidget);
    expect(find.byKey(_more), findsOneWidget);
  });

  usualTest('no week is named while unread or unreadable, and opening "Fasta '
      'dagar" reads again', (tester) async {
    final h = await UsualHarness.start(
      tester,
      // The account's own weeks are in memory and must not stand in.
      own: usualPair(),
      answer: false,
    );
    await pumpRow(tester, h);
    expect(find.text('Barnvecka'), findsNothing);
    expect(find.text(_sv.recurringRulesTitle), findsOneWidget);

    h.fail();
    await tester.pumpAndSettle();
    expect(find.text('Barnvecka'), findsNothing);

    // "Fasta dagar" opens on top of the week menu, which stays mounted.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          body: SingleChildScrollView(
            child: UsualWeeksSection(
              viewModel: h.viewModel(),
              mealBoxesOn: () => false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(h.follows, 2);

    h.emit(usualPair());
    await tester.pumpAndSettle();
    expect(_week('a'), findsOneWidget);
  });

  usualTest('the leftovers switch stays away while its flag is off', (
    tester,
  ) async {
    final h = await UsualHarness.start(tester, shared: usualPair());

    await pumpSection(tester, h);

    expect(_week('a'), findsOneWidget);
    expect(find.text(_sv.leftoverDinnersSwitch), findsNothing);
  });

  group('the empty week', () {
    usualTest('names the week and the one that takes over on Friday', (
      tester,
    ) async {
      final h = await UsualHarness.start(tester, shared: usualPair());

      await pumpRow(tester, h);

      expect(find.text('Barnvecka'), findsOneWidget);
      expect(find.text('Egen vecka från fredag'), findsOneWidget);
    });

    usualTest('Byt turns a patterned week around and back', (tester) async {
      final h = await UsualHarness.start(tester, shared: usualPair());
      await pumpRow(tester, h);

      await press(tester, find.byKey(_swap));
      expect(h.shared!.picks, {'2026-W11': UsualWeeks.flip});
      expect(find.text('Barnvecka från fredag'), findsOneWidget);

      await press(tester, find.byKey(_swap));
      expect(h.shared!.picks, isEmpty);
      expect(find.text('Egen vecka från fredag'), findsOneWidget);
    });

    usualTest('Byt picks the other week when nothing takes turns', (
      tester,
    ) async {
      final h = await UsualHarness.start(
        tester,
        shared: usualPair(withPattern: false),
      );
      await pumpRow(tester, h);

      await press(tester, find.byKey(_swap));

      expect(h.shared!.picks, {'2026-W11': 'b'});
      expect(find.text('Egen vecka'), findsOneWidget);
      expect(find.text('Anna och Erik äter'), findsOneWidget);
    });
  });

  usualTest('a teen sees the weeks and can change none', (tester) async {
    final h = await UsualHarness.start(
      tester,
      shared: usualPair(),
      adult: false,
    );
    await pump(
      tester,
      Column(
        children: [
          UsualWeekRow(
            viewModel: h.viewModel(),
            weekStart: DateTime(2026, 3, 9),
          ),
          UsualWeeksSection(
            viewModel: h.viewModel(),
            mealBoxesOn: () => false,
          ),
        ],
      ),
    );

    expect(find.text('Egen vecka'), findsOneWidget);
    expect(find.byKey(_swap), findsNothing);
    expect(_week('a'), findsNothing);
    expect(find.byKey(const ValueKey('usual-weeks-switching')), findsNothing);
    expect(find.byKey(const ValueKey('usual-weeks-new')), findsNothing);
    expect(h.writes, isEmpty);
  });

  usualTest('a second week is three sheets and one save', (tester) async {
    // A single week saved earlier, with other days than the phone shows now.
    final h = await UsualHarness.start(
      tester,
      own: UsualWeeks(
        weeks: [
          usualWeek('old', 'Gammal', dinner: {DayOfWeek.mon}),
        ],
      ),
    );
    await pumpSection(tester, h);

    await press(tester, find.byKey(_more));
    expect(find.text(_sv.usualWeeksSharedNotice), findsOneWidget);
    await press(tester, find.text(_sv.usualWeeksNext));
    await press(tester, find.text('Elsa'));
    await press(tester, find.text('Olle'));
    await press(tester, find.text(_sv.usualWeeksNext));
    expect(h.writes, isEmpty);
    await press(tester, find.text(_sv.usualWeeksDone));

    expect(h.writes, hasLength(1));
    final saved = h.writes.single.$2!;
    expect([for (final w in saved.weeks) w.name], ['Barnvecka', 'Egen vecka']);
    expect(saved.weeks.first.dinnerDays, DayOfWeek.values.toSet());
    expect(saved.weeks.first.away, isEmpty);
    expect(saved.weeks.last.away, {'elsa', 'olle'});
    expect(saved.pattern!.start, DateTime.utc(2026, 3, 13));
    // The week that is running lasts until Friday, so the other one begins then.
    expect(saved.pattern!.first, saved.weeks.last.id);
    expect(
      saved.weekAt(DateTime(2026, 3, 10), MealSlot.middag).id,
      saved.weeks.first.id,
    );
    expect(_week(saved.weeks.last.id), findsOneWidget);
  });

  usualTest('a household that saved meanwhile keeps the sheet open', (
    tester,
  ) async {
    final h = await UsualHarness.start(tester);
    await pumpSection(tester, h);
    await press(tester, find.byKey(_more));
    await press(tester, find.text(_sv.usualWeeksNext));
    await press(tester, find.text(_sv.usualWeeksNext));

    h.emit(usualPair());
    await tester.pumpAndSettle();
    await press(tester, find.text(_sv.usualWeeksDone));

    expect(find.text(_sv.usualWeeksChangedMeanwhile), findsOneWidget);
    expect(find.text(_sv.usualWeeksWhenTitle), findsOneWidget);
    expect(h.writes, isEmpty);
  });

  usualTest('the last one eating cannot be unticked', (tester) async {
    final h = await UsualHarness.start(tester, shared: usualPair());
    await pumpSection(tester, h);
    await press(tester, _week('b'));

    await press(tester, find.text('Anna').last);
    await press(tester, find.text('Erik').last);
    await press(tester, find.text(_sv.usualWeeksDone));

    expect(h.shared!.byId('b')!.away, {'anna', 'elsa', 'olle'});
  });

  usualTest('removing down to one week clears who was away, and Ångra brings '
      'both back', (tester) async {
    final pair = UsualWeeks(
      weeks: [
        usualWeek(
          'a',
          'Barnvecka',
          dinner: {DayOfWeek.tue},
          away: {'olle'},
        ),
        usualWeek('b', 'Egen vecka', away: {'elsa', 'olle'}),
      ],
      pattern: usualPattern(),
    );
    final h = await UsualHarness.start(tester, shared: pair);
    await pumpSection(tester, h);
    await press(tester, _week('b'));

    await press(tester, find.text(_sv.usualWeeksRemove));

    final left = h.writes.single.$2!.weeks.single;
    expect(left.id, 'a');
    expect(left.away, isEmpty);
    expect(left.count, isNull);
    expect(h.days.dinnerDays, {DayOfWeek.tue});
    expect(find.byKey(_more), findsOneWidget);

    await press(tester, find.text(_sv.commonUndo));

    expect(h.shared, pair);
    expect(_week('b'), findsOneWidget);
  });

  usualTest("the leftovers switch asks before it shares a person's own weeks", (
    tester,
  ) async {
    TestServiceLocator.registerMock<FeatureFlagService>(_LeftoversOn());
    final h = await UsualHarness.start(tester, own: usualPair());
    await pumpSection(tester, h);

    await press(tester, find.text(_sv.leftoverDinnersSwitch));
    expect(find.text(_sv.usualWeeksSharedNotice), findsOneWidget);
    expect(h.writes, isEmpty);

    await press(tester, find.text(_sv.commonContinue));
    expect(h.writes.single.$1, 'household');
  });

  for (final running in ['a', 'b', 'c']) {
    usualTest('taking turns leaves the running week $running in place', (
      tester,
    ) async {
      final h = await UsualHarness.start(
        tester,
        shared: UsualWeeks(
          weeks: [...usualPair().weeks, usualWeek('c', 'Lov')],
          current: running,
        ),
      );
      await pumpSection(tester, h);
      await press(tester, find.byKey(const ValueKey('usual-weeks-switching')));

      await press(tester, find.text(_sv.usualWeeksEveryOther));
      await press(tester, find.text(_sv.usualWeeksDone));

      expect(h.shared!.weekAt(usualNow, MealSlot.middag).id, running);
      expect(h.shared!.pattern!.second, running);
      expect(h.shared!.pattern!.first, isNot(running));
    });
  }

  usualTest("the week sheet's actions lead with glyphs and no chevron", (
    tester,
  ) async {
    final h = await UsualHarness.start(tester, shared: usualPair());
    await pumpSection(tester, h);
    await press(tester, _week('b'));

    final card = find.ancestor(
      of: find.text(_sv.usualWeeksRemove),
      matching: find.byType(ButlerySheetCard),
    );
    expect(
      find.descendant(of: card, matching: find.byIcon(ButleryIcons.trash2)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.byType(ButleryChevron)),
      findsNothing,
    );
  });

  test('three who eat read with "och" before the last', () {
    final roster = UsualRosters().roster!;

    expect(
      usualWeekEaters(_sv, usualWeek('a', 'A', away: {'olle'}), roster),
      'Anna, Erik och Elsa äter',
    );
  });

  usualTest('"Ny vecka" lines up with the list card', (tester) async {
    final h = await UsualHarness.start(tester, shared: usualPair());
    await pumpSection(tester, h);

    final card = find.ancestor(
      of: _week('a'),
      matching: find.byType(ButleryCardSurface),
    );
    final icon = find.descendant(
      of: find.byKey(const ValueKey('usual-weeks-new')),
      matching: find.byIcon(ButleryIcons.plus),
    );
    expect(
      tester.getTopLeft(icon).dx - tester.getTopLeft(card).dx,
      inInclusiveRange(0, 6),
    );
  });

  usualTest('an Ångra that cannot be saved says so', (tester) async {
    final h = await UsualHarness.start(tester, shared: usualPair());
    await pumpSection(tester, h);
    await press(tester, _week('b'));
    await press(tester, find.text(_sv.usualWeeksRemove));

    h.failure = UsualWeeksFailure.unknown;
    await press(tester, find.text(_sv.commonUndo));

    expect(find.text(_sv.usualWeeksSaveFailed), findsOneWidget);
  });
}
