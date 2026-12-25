/// What a menu wish says about cheap dishes ("Storsparvecka", "2 billiga").
/// Always a wish, never a demand: when the cheap dishes run out the week is
/// filled with others (Malin 2026-12-05).
class ThriftWish {
  const ThriftWish({this.wholeWeek = false, this.dishes = 0});

  static const none = ThriftWish();

  final bool wholeWeek;

  /// How many dishes were to be cheap when the wish says so of some only.
  final int dishes;

  bool get isNone => !wholeWeek && dishes == 0;

  /// Whether a dish joining a week with [cheapAlready] cheap dishes should be
  /// cheap too.
  bool wantsAnother(int cheapAlready) => wholeWeek || cheapAlready < dishes;
}
