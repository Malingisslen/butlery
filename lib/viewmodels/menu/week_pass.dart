/// One week of a suggestion, as the week menu asks for it and what came of it.
library;

import 'package:butlery/models/menu/menu_week_pass.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/wish_tally.dart';
import 'package:butlery/viewmodels/menu/leftover_outcome.dart';
import 'package:butlery/viewmodels/menu/menu_run_reads.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';

class WeekPassRequest {
  const WeekPassRequest({
    required this.action,
    required this.typed,
    this.pantryFocus = false,
    this.answeredDoubts = const {},
    this.week,
    this.pass,
    this.repeatRecipeIds = const {},
    this.quiet = false,
    this.keepsTray = false,
    this.notice,
    this.isCancelled,
    this.onPlaced,
    this.reads,
  });

  final WeekAction action;

  /// The wish field's text; empty asks for the open middagar.
  final String typed;
  final bool pantryFocus;

  /// The allergy doubts the user has answered for.
  final Set<String> answeredDoubts;

  /// Monday of the week to fill; null fills the week on screen.
  final DateTime? week;

  /// Which week of a wish for two this is, and the dishes the other one holds.
  final MenuWeekPass? pass;
  final Set<String> repeatRecipeIds;

  /// A failure says nothing and offers no retry: the caller tells of it.
  final bool quiet;

  /// Dishes without a place stay in the tray also when a week is only filled
  /// in: the wish counted them ("17 middagar").
  final bool keepsTray;

  /// Said behind the receipt, when the pass gives its own.
  final String? notice;

  final bool Function()? isCancelled;

  /// Told when the dishes are in the week. True takes over the receipt and
  /// what else follows a suggestion; false or null leaves them to the pass.
  final bool Function(WeekPlacement placement)? onPlaced;

  /// What the run this week is part of already holds.
  final MenuRunReads? reads;
}

enum WeekPassEnd {
  placed,

  /// Cancelled, nothing matched, a read or save that failed, or no connection.
  notPlaced,
}

/// What a pass put in its week, for the receipt and its Ångra.
class WeekPlacement {
  const WeekPlacement({
    required this.action,
    required this.base,
    required this.published,
    required this.leftovers,
    this.partial,
    this.tallies = (safe: null, cheap: null),
    this.boxesUnreadable = false,
    this.pantryFoundNothing = false,
    this.unmatchedNotice,
  });

  final WeekAction action;

  /// The week before.
  final WeeklyMenuPlan base;
  final WeeklyMenuPlan published;
  final LeftoverOutcome leftovers;
  final MenuPartialOutcome? partial;

  /// How far the week came toward the wish, also when it got there.
  final WishTallies tallies;
  final bool boxesUnreadable;
  final bool pantryFoundNothing;
  final String? unmatchedNotice;

  ReceiptCounts get counts => ReceiptCounts.between(base, published);

  WeekRewind get rewind =>
      WeekRewind(before: base, publishedRevId: published.revId);
}
