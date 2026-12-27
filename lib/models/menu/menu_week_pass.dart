/// One of the two weeks a wish for two is filled in (BUT-2548), and what of
/// the wish belongs to it.
library;

import 'dart:math' as math;

import 'package:butlery/models/menu/parsed_menu_request.dart';

class MenuWeekPass {
  const MenuWeekPass({
    required this.isFirst,
    required this.firstWeekFrom,
    this.openInFirst = DateTime.daysPerWeek,
    this.openInSecond = DateTime.daysPerWeek,
  });

  final bool isFirst;

  /// ISO weekday the first week is counted from, whichever week this is.
  final int firstWeekFrom;

  /// How many middagar each week has room for.
  final int openInFirst;
  final int openInSecond;

  /// Whether guests on [weekday] come in the first week: they come once, on
  /// the nearest day of that name.
  bool takesGuestsOn(int weekday) => weekday >= firstWeekFrom;

  /// The first week's part of [total]: half, unless a week has too little
  /// room for its half. A wish for more than both hold fills both.
  int firstShareOf(int total, {required bool isDinner}) {
    final half = (total + 1) ~/ 2;
    if (!isDinner) return half;
    if (total > openInFirst + openInSecond) {
      return half.clamp(openInFirst, total - openInSecond);
    }
    return half.clamp(math.max(0, total - openInSecond), openInFirst);
  }
}

extension MenuRequestForWeek on ParsedMenuRequest {
  /// The most dishes of a meal that one week holds: a higher count is for both
  /// weeks together, a lower one for each.
  static const _mostInOneWeek = DateTime.daysPerWeek;

  /// This wish as one of its two weeks is to be filled. A wish for one week,
  /// and any wish without a [pass], is returned as it is.
  ParsedMenuRequest forPass(MenuWeekPass? pass) {
    if (pass == null || weeks < 2) return this;
    return copyWith(
      slotRequests: [
        for (final slot in slotRequests) ?_shareOf(slot, pass),
      ],
      eaterCounts: [
        for (final count in eaterCounts)
          if (pass.takesGuestsOn(count.weekdayIndex) == pass.isFirst) count,
      ],
    );
  }

  static SlotRequest? _shareOf(SlotRequest slot, MenuWeekPass pass) {
    final total = slot.totalCount;
    if (total <= _mostInOneWeek) return slot;
    final first = _shares([
      for (final sub in slot.subRequests) sub.count,
    ], pass.firstShareOf(total, isDinner: slot.mealType == 'middag'));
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
