/// The one receipt after a wish for two weeks (BUT-2548), and what Ångra
/// answers. Weeks 53 and 1.
library;

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/menu_week_pass.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/wish_tally.dart';
import 'package:butlery/viewmodels/menu/leftover_outcome.dart';
import 'package:butlery/viewmodels/menu/two_week_rewind.dart';
import 'package:butlery/viewmodels/menu/two_week_run.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/week_pass.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/menu/two_week_receipt_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

final _l10n = AppLocalizationsSv();
final _now = DateTime(2026, 12, 30, 12);
final _first = DateTime(2026, 12, 28);

const _pass = MenuWeekPass(isFirst: true, firstWeekFrom: 1);
final _pair = TwoWeekPair(
  text: 'två veckor',
  first: _first,
  passes: (first: _pass, second: _pass),
);

WeekPlacement _placed(
  int dishes, {
  int boxes = 0,
  MenuPartialOutcome? partial,
  WishTallies tallies = (safe: null, cheap: null),
}) {
  final base = WeeklyMenuPlan.empty(userId: 'u', date: _first);
  return WeekPlacement(
    action: WeekAction.suggest,
    base: base,
    published: base.copyWith(
      entries: [
        for (var i = 0; i < dishes; i++)
          WeeklyMenuPlanEntry(
            id: 'e$i',
            day: DayOfWeek.values[i],
            slot: MealSlot.middag,
            recipeId: 'r$i',
            recipeTitle: 'r$i',
          ),
      ],
      lunchboxes: {
        for (var i = 0; i < boxes; i++)
          BoxSlots.lunch(DayOfWeek.values[i]): const Lunchbox(
            source: LunchboxSource.leftovers,
            recipeId: 'box',
          ),
      },
    ),
    leftovers: LeftoverOutcome.none,
    partial: partial,
    tallies: tallies,
  );
}

MenuPartialOutcome _found(int found, int requested) =>
    MenuPartialOutcome(found: found, requested: requested, missing: const []);

String _text(
  WeekPlacement? first,
  WeekPlacement? second, {
  bool firstWasFull = false,
  bool secondWasFull = false,
  bool cancelled = false,
  int? weeksAsked,
  DateTime? now,
}) => twoWeeksText(
  _l10n,
  TwoWeekOutcome(
    TwoWeekEnd.placed,
    pair: _pair,
    first: first,
    second: second,
    firstWasFull: firstWasFull,
    secondWasFull: secondWasFull,
    cancelled: cancelled,
  ),
  now: now ?? _now,
  weeksAsked: weeksAsked,
);

void main() {
  setUpAll(() => initializeDateFormatting('sv'));

  test('both weeks are told of together', () {
    expect(
      _text(_placed(5), _placed(7)),
      '12 rätter på två veckor placerade i kalendern.',
    );
    expect(
      _text(_placed(5, boxes: 1), _placed(7, boxes: 1)),
      '12 rätter och 2 matlådor på två veckor placerade i kalendern.',
    );
  });

  test('more than two weeks asked for says what the app can do first', () {
    expect(
      _text(_placed(7), _placed(7), weeksAsked: 4),
      'Jag kan fylla två veckor åt gången. '
      '14 rätter på två veckor placerade i kalendern.',
    );
  });

  test('too few dishes counts both weeks, also the one that got all', () {
    expect(
      _text(_placed(7), _placed(3, partial: _found(3, 7))),
      'Hittade 10 av 14 middagar på två veckor. '
      'Det som hittades är inlagt i kalendern.',
    );
  });

  test('what the wish asked of the dishes is counted over both weeks', () {
    final met = _text(
      _placed(7, tallies: (safe: null, cheap: const WishTally(met: 3, of: 3))),
      _placed(7, tallies: (safe: null, cheap: const WishTally(met: 1, of: 3))),
    );
    final short = _text(
      _placed(7, tallies: (safe: null, cheap: const WishTally(met: 4, of: 6))),
      _placed(7),
    );
    expect(met, short, reason: 'four of six, whichever week held them');
    expect(met, contains('4 av 6'));
  });

  test('a second week that failed is told of, by number later on', () {
    expect(
      _text(_placed(7), null),
      '7 rätter placerade. Nästa vecka gick inte att fylla.',
    );
    expect(
      _text(_placed(1), null, now: DateTime(2026, 12, 21)),
      '1 rätt placerad. Vecka 1 gick inte att fylla.',
    );
  });

  test('a full week is named beside the filled one', () {
    expect(
      _text(null, _placed(7), firstWasFull: true),
      'Vecka 53 var redan fylld. 7 rätter placerade i vecka 1.',
    );
    expect(
      _text(_placed(1), null, secondWasFull: true),
      'Vecka 1 var redan fylld. 1 rätt placerad i vecka 53.',
    );
  });

  test('stopped by the user it is an ordinary receipt', () {
    expect(
      _text(_placed(7), null, cancelled: true),
      '7 recept placerade i kalendern',
    );
  });

  test('guests on a planned day', () {
    expect(
      guestsKeptText(_l10n, DayOfWeek.sat),
      'Lördag är redan planerad, så antalet ändrades inte där.',
    );
  });

  group('Ångra', () {
    final weeks = [_first, TwoWeekPair.weekAfter(_first)];
    String? told(WeekRewindEnd a, WeekRewindEnd b) =>
        undoneText(_l10n, weeks, [a, b]);
    const restored = WeekRewindEnd.restored;
    const changed = WeekRewindEnd.changed;
    const failed = WeekRewindEnd.failed;

    test('says nothing when both are as they were', () {
      expect(told(restored, restored), isNull);
    });

    test('names the week that stays, and why', () {
      expect(
        told(restored, changed),
        'Vecka 53 är som förut. Vecka 1 har ändrats sedan dess och ligger '
        'kvar.',
      );
      expect(
        told(failed, restored),
        'Vecka 1 är som förut. Vecka 53 kunde inte sparas och ligger kvar.',
      );
    });

    test('says it of the week when none came back', () {
      expect(told(changed, changed), _l10n.menuUndoWeekChanged);
      expect(told(changed, failed), _l10n.weeklyMenuSaveFailed);
    });
  });
}
