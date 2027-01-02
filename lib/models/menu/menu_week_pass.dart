/// One of the two weeks a wish for two is filled in (BUT-2548), and what of
/// the wish belongs to it.
library;

import 'dart:math' as math;

import 'package:butlery/models/menu/leftover_wish.dart';
import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';

class MenuWeekPass {
  const MenuWeekPass({
    required this.isFirst,
    required this.firstWeekFrom,
    this.openInFirst = DateTime.daysPerWeek,
    this.openInSecond = DateTime.daysPerWeek,
    this.lunchesInFirst = DateTime.daysPerWeek,
    this.lunchesInSecond = DateTime.daysPerWeek,
  });

  final bool isFirst;

  /// ISO weekday the first week is counted from, whichever week this is.
  final int firstWeekFrom;

  /// How many middagar and luncher each week has room for. A week without room
  /// for a middag gets no suggestion at all, so it has none for luncher either.
  final int openInFirst;
  final int openInSecond;
  final int lunchesInFirst;
  final int lunchesInSecond;

  /// Whether guests on [weekday] come in the first week: they come once, on
  /// the nearest day of that name.
  bool takesGuestsOn(int weekday) => weekday >= firstWeekFrom;

  /// The first week's part of [total]: half, unless a week has too little
  /// room for its half. What neither has room for goes to the week filled
  /// last, whose tray is the one that stands.
  int firstShareOf(int total, {required String mealType}) {
    final (first, second) = switch (mealType) {
      'middag' => (openInFirst, openInSecond),
      'lunch' => (lunchesInFirst, lunchesInSecond),
      _ => (openInFirst == 0 ? 0 : total, openInSecond == 0 ? 0 : total),
    };
    if (total > first + second) return second == 0 ? total : first;
    return ((total + 1) ~/ 2).clamp(math.max(0, total - second), first);
  }
}

extension MenuRequestForWeek on ParsedMenuRequest {
  /// The most dishes of a meal that one week holds: a higher count is for both
  /// weeks together, a lower one for each unless [countsAreTotals].
  static const _mostInOneWeek = DateTime.daysPerWeek;

  /// This wish as one of its two weeks is to be filled. A wish for one week,
  /// and any wish without a [pass], is returned as it is.
  ParsedMenuRequest forPass(MenuWeekPass? pass) {
    if (pass == null || weeks < 2) return this;
    final shared = copyWith(
      slotRequests: [
        for (final slot in slotRequests) ?_shareOf(slot, pass),
      ],
      eaterCounts: [
        for (final count in eaterCounts)
          if (pass.takesGuestsOn(count.weekdayIndex) == pass.isFirst) count,
      ],
      // So that this week, read alone, still keeps what it has no room for.
      countsAreTotals: sharesDishes,
    );
    return countsAreTotals ? _sharingCounts(shared, pass) : shared;
  }

  /// [shared] with the counts inside the total shared out as the middagar are:
  /// "10 middagar, högst 2 nya" is two new ones in all.
  ParsedMenuRequest _sharingCounts(
    ParsedMenuRequest shared,
    MenuWeekPass pass,
  ) {
    final total = countOf('middag');
    final first = pass.firstShareOf(total, mealType: 'middag');
    int part(int count) {
      final inFirst = total == 0
          ? (count + 1) ~/ 2
          : (count * first / total).round();
      return pass.isFirst ? inFirst : count - inFirst;
    }

    int? partOf(int? count) => count == null ? null : part(count);
    return shared.copyWith(
      novelty: NoveltyWish(
        minFresh: part(novelty.minFresh),
        maxFresh: partOf(novelty.maxFresh),
        safeOnly: novelty.safeOnly,
        safeCount: partOf(novelty.safeCount),
        preferFresh: novelty.preferFresh,
        favourites: novelty.favourites,
        recentCooked: novelty.recentCooked,
      ),
      leftovers: LeftoverWish(
        off: leftovers.off,
        days: leftovers.days,
        count: partOf(leftovers.count),
        cookTimes: partOf(leftovers.cookTimes),
      ),
    );
  }

  SlotRequest? _shareOf(SlotRequest slot, MenuWeekPass pass) {
    final total = slot.totalCount;
    if (total == 0) return slot;
    if (!countsAreTotals && total <= _mostInOneWeek) return slot;
    final first = _shares([
      for (final sub in slot.subRequests) sub.count,
    ], pass.firstShareOf(total, mealType: slot.mealType));
    final subs = [
      for (final (i, sub) in slot.subRequests.indexed)
        if (pass.isFirst ? first[i] : sub.count - first[i] case final count
            when count > 0)
          sub.withCount(count),
    ];
    return subs.isEmpty
        ? null
        : SlotRequest(mealType: slot.mealType, subRequests: subs);
  }

  /// [share] dishes taken from [counts] in proportion, so "10 middagar varav 4
  /// vegetariska" is two vegetarian ones in each week.
  static List<int> _shares(List<int> counts, int share) {
    final total = counts.fold(0, (a, b) => a + b);
    final taken = [for (final count in counts) count * share ~/ total];
    final byRest = [for (var i = 0; i < counts.length; i++) i]
      ..sort((a, b) {
        final rest = (counts[b] * share % total) - (counts[a] * share % total);
        return rest != 0 ? rest : a - b;
      });
    final missing = share - taken.fold<int>(0, (a, b) => a + b);
    for (final i in byRest.take(missing)) {
      taken[i]++;
    }
    return taken;
  }
}
