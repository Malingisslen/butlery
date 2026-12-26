/// What a week's wish says about evenings with leftovers (BUT-2540).
class LeftoverWish {
  const LeftoverWish({
    this.off = false,
    this.days = const {},
    this.count,
    this.cookTimes,
  });

  /// Nothing said: the app places those the recipes are enough for.
  static const none = LeftoverWish();

  /// "Inga rester", "5 olika middagar".
  final bool off;

  /// "Rester på onsdag": ISO weekdays.
  final Set<int> days;

  /// "En dag med rester", "dubbel sats": how many evenings.
  final int? count;

  /// How many middagar to cook; the others are leftovers.
  final int? cookTimes;

  bool get isNone => !off && !asksForSome;

  bool get asksForSome => days.isNotEmpty || count != null || cookTimes != null;

  /// How many evenings to place in a week of [middagar], those on [days]
  /// counted; null when no number was said.
  int? evenings({required int middagar}) {
    if (cookTimes != null) {
      final left = middagar - cookTimes!;
      return left > 0 ? left : 0;
    }
    return count;
  }
}
