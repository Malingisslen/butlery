/// BUT-2546: food in a box on a party's day is asked about like that day's
/// dishes, as it was cooked, and a dish this phone cannot read by its name.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/widgets/menu/calendar/box_actions.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';
import 'package:butlery/widgets/menu/calendar/lunchbox_flow.dart';
import 'package:butlery/widgets/menu/calendar/move_with_undo.dart';
import 'package:butlery/widgets/menu/party/party_week_actions.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_list.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/party_week_harness.dart';

const _mon = DayOfWeek.mon;
const _thu = DayOfWeek.thu;
const _fri = DayOfWeek.fri;
const _sat = DayOfWeek.sat;
const _middag = MealSlot.middag;
const _lunch = MealSlot.lunch;
const BoxSlot _satLunch = (day: _sat, slot: _lunch);
const _question = 'Lägg till ändå?';

/// What was put in instead of the paprika holds nuts.
class _NutsForPaprika implements SwapReader {
  @override
  Future<void> ready(Recipe recipe, Map<int, String> swaps) async {}

  @override
  SwapReading readingFor(Recipe recipe, Map<int, String> swaps) => SwapReading(
    rows: swaps.values.toList(),
    result: nutDish.core.tagResult!,
    settled: true,
  );
}

final _nutsForPaprika = EntryVariant(
  kind: EntryVariantKind.swap,
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf('1 paprika'),
  chosen: '1 dl jordnötter',
);

const _fromFriday = Lunchbox(source: LunchboxSource.leftovers, fromDay: _fri);

/// The nut-free party on Saturday, with [boxes] and what else is planned.
WeeklyMenuPlan _party({
  Map<BoxSlot, Lunchbox> boxes = const {},
  List<WeeklyMenuPlanEntry> more = const [],
}) {
  final full = saturdayParty(needs: nutFree);
  return full.copyWith(
    entries: [...full.entries, ...more],
    lunchboxes: boxes,
  );
}

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() => SwappedDish.readAs(_NutsForPaprika()));
  tearDown(() => SwappedDish.readAs(null));

  late BuildContext context;

  Future<PartyWeek> pump(
    WidgetTester tester,
    WeeklyMenuPlan plan, {
    Widget Function(PartyWeek week)? child,
  }) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final week = PartyWeek(plan);
    addTearDown(week.dispose);
    await week.load();
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScrollView: true,
        child: ListenableBuilder(
          listenable: week.vm,
          builder: (_, _) => Builder(
            builder: (c) {
              context = c;
              return child?.call(week) ?? const SizedBox(height: 100);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return week;
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> moveBoxToSaturday(WidgetTester tester, PartyWeek week) async {
    unawaited(
      showBoxActions(
        context,
        vm: week.vm,
        day: _mon,
        slot: _lunch,
        openEditor: () async {},
      ),
    );
    await tester.pumpAndSettle();
    await tapText(tester, AppLocalizationsSv().boxActionsMove);
    await tapText(tester, _sat.displayLabel);
    await tapText(tester, AppLocalizationsSv().weeklyMealMoveConfirm);
  }

  testWidgets('a box whose swap has nuts is asked about before it goes to the '
      'party\'s lunch', (tester) async {
    final week = await pump(
      tester,
      _party(
        boxes: {
          BoxSlots.lunch(_mon): Lunchbox(
            source: LunchboxSource.prepDay,
            recipeId: 'safe',
            recipeTitle: 'safe',
            swaps: [_nutsForPaprika],
          ),
        },
      ),
    );

    await moveBoxToSaturday(tester, week);
    expect(find.text(_question), findsOneWidget);
    await tapText(tester, 'Avbryt');
    expect(week.vm.plan!.lunchboxes.keys, [BoxSlots.lunch(_mon)]);
    expect(week.saves, 0);

    await moveBoxToSaturday(tester, week);
    await tapText(tester, 'Lägg till ändå');
    expect(week.vm.plan!.lunchboxes.keys, [_satLunch]);
  });

  testWidgets('the same box without the swap is moved unasked', (tester) async {
    final week = await pump(
      tester,
      _party(
        boxes: {
          BoxSlots.lunch(_mon): const Lunchbox(
            source: LunchboxSource.prepDay,
            recipeId: 'safe',
            recipeTitle: 'safe',
          ),
        },
      ),
    );

    await moveBoxToSaturday(tester, week);

    expect(find.text(_question), findsNothing);
    expect(week.vm.plan!.lunchboxes.keys, [_satLunch]);
  });

  for (final (what, variants, asked) in [
    ('as written', const <EntryVariant>[], false),
    ('cooked with nuts', [_nutsForPaprika], true),
  ]) {
    testWidgets('leftovers of Friday\'s dinner $what, chosen for the party\'s '
        'lunch, ${asked ? 'are' : 'are not'} asked about', (tester) async {
      final week = await pump(
        tester,
        _party(
          more: [
            partyDish(
              'e-fri',
              _fri,
              recipeId: 'safe',
            ).copyWith(variants: variants),
          ],
        ),
      );
      unawaited(
        openLunchboxFlow(
          context,
          vm: week.vm,
          day: _sat,
          slot: _lunch,
          roster: const [],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lunchbox-source-leftovers')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lunchbox-save')));
      await tester.pumpAndSettle();

      expect(find.text(_question), asked ? findsOneWidget : findsNothing);
      if (asked) await tapText(tester, 'Avbryt');
      expect(
        week.vm.plan!.lunchboxes.containsKey(_satLunch),
        !asked,
      );
    });
  }

  testWidgets('a dish and a box whose recipes this phone does not have are '
      'asked about by the name the week keeps', (tester) async {
    final week = await pump(
      tester,
      _party(
        boxes: {
          BoxSlots.lunch(_mon): const Lunchbox(
            source: LunchboxSource.prepDay,
            recipeId: 'gone-box',
            recipeTitle: 'Morfars gryta',
          ),
        },
        more: [partyDish('Okänd soppa', _thu)],
      ),
    );

    await moveBoxToSaturday(tester, week);
    expect(find.text(_question), findsOneWidget);
    expect(find.textContaining('Morfars gryta'), findsOneWidget);
    await tapText(tester, 'Avbryt');

    unawaited(
      moveDishWithUndo(
        context,
        week.vm,
        entry: week.vm.plan!.entries.firstWhere((e) => e.day == _thu),
        title: 'Okänd soppa',
        toDay: _sat,
        toSlot: _lunch,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(_question), findsOneWidget);
    expect(find.textContaining('Okänd soppa'), findsOneWidget);
    await tapText(tester, 'Avbryt');
    expect(week.saves, 0);
  });

  group('Saturday\'s box is Friday\'s dinner', () {
    WeeklyMenuPlan plan({List<WeeklyMenuPlanEntry> more = const []}) => _party(
      boxes: const {_satLunch: _fromFriday},
      more: [
        partyDish('e-fri', _fri, recipeId: 'safe'),
        ...more,
      ],
    );

    testWidgets('Friday\'s middag replaced, Saturday\'s box follows: a nut '
        'dish is asked about for Saturday\'s guests', (tester) async {
      final week = await pump(tester, plan());

      final answer = confirmForGuests(
        context,
        week.vm,
        day: _fri,
        slot: _middag,
        recipe: nutDish,
      );
      await tester.pumpAndSettle();
      expect(find.text(_question), findsOneWidget);
      await tapText(tester, 'Avbryt');
      expect(await answer, isFalse);

      expect(
        await confirmForGuests(
          context,
          week.vm,
          day: _fri,
          slot: _middag,
          recipe: safeDish,
        ),
        isTrue,
      );
    });

    testWidgets('a nut dish that trades places with Friday\'s dinner is not '
        'asked about: the box goes with its own dish', (tester) async {
      final week = await pump(tester, plan(more: [partyDish('nut', _thu)]));

      unawaited(
        moveDishWithUndo(
          context,
          week.vm,
          entry: week.vm.plan!.entryAt(_thu, _middag)!,
          title: 'nut',
          toDay: _fri,
          toSlot: _middag,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_question), findsNothing);
      final after = week.vm.plan!;
      expect(after.entryAt(_fri, _middag)?.recipeId, 'nut');
      expect(after.lunchboxes[_satLunch]!.recipeIdIn(after), 'safe');
    });
  });

  group('a screen reader hears of the box', () {
    WeeklyMenuPlan withBox(String recipeId) => _party(
      boxes: {
        _satLunch: Lunchbox(
          source: LunchboxSource.prepDay,
          recipeId: recipeId,
          recipeTitle: recipeId,
        ),
      },
    );

    Widget table(PartyWeek week) => CalendarWeekTable(
      vm: week.vm,
      plan: week.vm.plan!,
      todayIndex: -1,
      roster: const [],
      partyEnabled: () => true,
      onTapEmptySlot: (_, _) {},
      onTapRecipe: (_, {presentServings}) {},
      onTapOvrigt: (_) {},
      onTapPresence: (_, _) {},
      onTapMeal: (_, _) {},
      onTapLunchbox: (_, _) {},
    );

    Widget lunches(PartyWeek week) => WeekMealList(
      vm: week.vm,
      plan: week.vm.plan!,
      partyEnabled: () => true,
      onTapEmptySlot: (_, _) {},
      onTapMeal: (_, _) {},
      onTapOvrigt: (_) {},
    );

    testWidgets('in the calendar, as a dish that does not suit all', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, withBox('nut'), child: table);

      expect(
        find.bySemanticsLabel(RegExp('En rätt passar inte alla')),
        findsOneWidget,
      );
      // The guests avoid it, and nobody at home does.
      expect(find.bySemanticsLabel(RegExp('någon hemma')), findsNothing);
      handle.dispose();
    });

    for (final (id, said) in [
      ('nut', 'Innehåller nötter'),
      ('unknown', 'Ej kontrollerat'),
      ('not-in-the-library', 'Ej kontrollerat'),
      ('safe', null),
    ]) {
      testWidgets('in the list of lunches, $id', (tester) async {
        final handle = tester.ensureSemantics();
        await pump(tester, withBox(id), child: lunches);
        await tester.tap(find.textContaining(RegExp('^Lunch')));
        await tester.pumpAndSettle();

        for (final line in ['Innehåller nötter', 'Ej kontrollerat']) {
          expect(
            find.bySemanticsLabel(RegExp(line)),
            line == said ? findsOneWidget : findsNothing,
            reason: line,
          );
        }
        handle.dispose();
      });
    }
  });
}
