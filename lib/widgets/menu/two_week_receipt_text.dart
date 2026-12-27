import 'package:intl/intl.dart' show toBeginningOfSentenceCase;

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/wish_tally.dart';
import 'package:butlery/viewmodels/menu/leftover_outcome.dart';
import 'package:butlery/viewmodels/menu/two_week_rewind.dart';
import 'package:butlery/viewmodels/menu/two_week_run.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/week_pass.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/leftover_evening_labels.dart';
import 'package:butlery/widgets/menu/placement_receipt_text.dart';

/// The one receipt after a wish for two weeks (BUT-2548). [weeksAsked] is how
/// many the wish named; [now] decides whether the second week is "nästa".
String twoWeeksText(
  AppLocalizations l10n,
  TwoWeekOutcome outcome, {
  required DateTime now,
  int? weeksAsked,
}) {
  final placements = outcome.placements;
  final message = placements.length == 2
      ? _bothText(l10n, placements.first, placements.last)
      : _oneText(l10n, outcome, placements.single, now);
  return (weeksAsked ?? 2) > 2
      ? afterSentence(l10n.menuTwoWeeksAtMost, message)
      : message;
}

String _bothText(AppLocalizations l10n, WeekPlacement a, WeekPlacement b) {
  final (first, second) = (a.counts, b.counts);
  final dishes = first.dishes + second.dishes;
  final boxes = first.boxes + second.boxes;
  final evenings = first.leftoverEvenings + second.leftoverEvenings;
  if (dishes + boxes + evenings == 0) return l10n.menuFillRestNothing;
  final partial = _together(a, b);
  final String placed;
  if (dishes == 0) {
    placed = boxes > 0
        ? l10n.menuAutoPlacedBoxesOnlyToast(boxes)
        : l10n.menuTwoWeeksPlaced(0);
  } else {
    placed = withWhyFew(
      l10n,
      boxes > 0
          ? l10n.menuTwoWeeksPlacedWithBoxes(dishes, boxes)
          : partial != null
          ? l10n.menuTwoWeeksPartial(partial.found, partial.requested)
          : l10n.menuTwoWeeksPlaced(dishes),
      partial,
    );
  }
  return withLeftovers(
    l10n,
    withTallies(l10n, placed, (
      safe: WishTally.together(a.tallies.safe, b.tallies.safe),
      cheap: WishTally.together(a.tallies.cheap, b.tallies.cheap),
    )),
    evenings: evenings,
    outcome: LeftoverOutcome(
      missingDays: a.leftovers.missingDays.union(b.leftovers.missingDays),
      missingCount: a.leftovers.missingCount + b.leftovers.missingCount,
    ),
  );
}

/// Null when both weeks got what was asked for.
MenuPartialOutcome? _together(WeekPlacement a, WeekPlacement b) {
  if (a.partial == null && b.partial == null) return null;
  // A week that got all it asked for has no numbers of its own.
  int found(WeekPlacement p) => p.partial?.found ?? p.counts.dishes;
  int requested(WeekPlacement p) => p.partial?.requested ?? p.counts.dishes;
  return MenuPartialOutcome(
    found: found(a) + found(b),
    requested: requested(a) + requested(b),
    missing: const [],
    why: (a.partial ?? b.partial)?.why,
  );
}

String _oneText(
  AppLocalizations l10n,
  TwoWeekOutcome outcome,
  WeekPlacement placed,
  DateTime now,
) {
  final ReceiptCounts(:dishes, :boxes, :leftoverEvenings) = placed.counts;
  final plain =
      dishes > 0 &&
      boxes == 0 &&
      leftoverEvenings == 0 &&
      placed.partial == null &&
      !placed.leftovers.missesSome;
  final tallies = (
    safe: WishTally.together(placed.tallies.safe, null),
    cheap: WishTally.together(placed.tallies.cheap, null),
  );
  final String own;
  if (dishes + boxes + leftoverEvenings == 0) {
    own = l10n.menuFillRestNothing;
  } else {
    own = autoPlacedText(
      l10n,
      placed: dishes,
      boxes: boxes,
      partial: placed.partial,
      tallies: tallies,
      leftoverEvenings: leftoverEvenings,
      leftovers: placed.leftovers,
    );
  }
  final pair = outcome.pair;
  if (outcome.secondFailed && pair != null) {
    return afterSentence(
      plain
          ? withTallies(l10n, l10n.menuTwoWeeksPlacedOne(dishes), tallies)
          : own,
      weekNotFilledText(l10n, pair, now),
    );
  }
  if (plain &&
      pair != null &&
      (outcome.firstWasFull || outcome.secondWasFull)) {
    int number(DateTime week) => IsoWeekUtils.isoWeekNumber(week);
    final (full, week) = outcome.firstWasFull
        ? (pair.first, pair.second)
        : (pair.second, pair.first);
    return withTallies(
      l10n,
      l10n.menuTwoWeeksOneWasFull(number(full), dishes, number(week)),
      tallies,
    );
  }
  return own;
}

/// The second week of [pair] was not filled.
String weekNotFilledText(
  AppLocalizations l10n,
  TwoWeekPair pair,
  DateTime now,
) => pair.first == IsoWeekUtils.weekStartOf(now)
    ? l10n.menuTwoWeeksNotFilled
    : l10n.menuTwoWeeksNotFilledWeek(IsoWeekUtils.isoWeekNumber(pair.second));

/// What to say when a run placed nothing; null when the pass has said it.
String? nothingPlacedText(
  AppLocalizations l10n,
  TwoWeekOutcome outcome,
  DateTime now,
) => switch (outcome.pair) {
  _ when outcome.end == TwoWeekEnd.bothFull => l10n.menuTwoWeeksBothFull,
  final pair? => weekNotFilledText(l10n, pair, now),
  null => null,
};

String notFilledAfterAllText(
  AppLocalizations l10n,
  TwoWeekOutcome outcome,
  TwoWeekPair pair,
  DateTime now,
) => outcome.second == null
    ? l10n.menuTwoWeeksNotFilledWeek(IsoWeekUtils.isoWeekNumber(pair.first))
    : weekNotFilledText(l10n, pair, now);

/// "Lördag är redan planerad, …", for a day the wish named guests on.
String guestsKeptText(AppLocalizations l10n, DayOfWeek day) =>
    l10n.menuTwoWeeksGuestsKept(
      toBeginningOfSentenceCase(leftoverDayName(l10n, day)),
    );

/// What Ångra could not do, from [ends] for each of [weeks]; null when every
/// week is as it was.
String? undoneText(
  AppLocalizations l10n,
  List<DateTime> weeks,
  List<WeekRewindEnd> ends,
) {
  final kept = [
    for (final (i, end) in ends.indexed)
      if (end != WeekRewindEnd.restored) i,
  ];
  if (kept.isEmpty) return null;
  final anyFailed = ends.contains(WeekRewindEnd.failed);
  if (kept.length == ends.length) {
    return anyFailed ? l10n.weeklyMenuSaveFailed : l10n.menuUndoWeekChanged;
  }
  final undone = IsoWeekUtils.isoWeekNumber(
    weeks[ends.indexOf(WeekRewindEnd.restored)],
  );
  final stays = IsoWeekUtils.isoWeekNumber(weeks[kept.single]);
  return anyFailed
      ? l10n.menuTwoWeeksUndoneOneFailed(undone, stays)
      : l10n.menuTwoWeeksUndoneOneChanged(undone, stays);
}
