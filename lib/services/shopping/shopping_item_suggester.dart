import 'package:butlery/services/ingredients/name_slip.dart';
import 'package:clock/clock.dart';

/// Why "Lägg till vara" offers a name (V-164). A name from the ingredient
/// registry alone has no reason.
enum SuggestionReason {
  inPantry,
  boughtThisWeek,
  boughtLastWeek,
  boughtEarlier,
}

class ShoppingSuggestion {
  const ShoppingSuggestion(this.name, [this.reason]);

  final String name;
  final SuggestionReason? reason;

  @override
  bool operator ==(Object other) =>
      other is ShoppingSuggestion &&
      other.name == name &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(name, reason);

  @override
  String toString() => 'ShoppingSuggestion($name, ${reason?.name})';
}

/// Which items "Lägg till vara" offers while the name is typed: what the user
/// has at home or has bought before first, then the ingredient registry. No AI
/// and no network: the lists are read once when the sheet opens.
class ShoppingItemSuggester {
  const ShoppingItemSuggester({
    this.pantryNames = const [],
    this.boughtItems = const [],
    this.listNames = const [],
    this.registryNames = const [],
  });

  static const empty = ShoppingItemSuggester();

  final List<String> pantryNames;

  /// Ticked rows still on the user's lists, with when they were ticked.
  final List<({String name, DateTime? at})> boughtItems;

  /// Every row on the user's lists, ticked or not.
  final List<String> listNames;
  final Iterable<String> registryNames;

  /// The name meant when [typed] is a clear slip ("mjökl" is "Mjölk"), or
  /// null. A name the user already has at home or on a list is left as it is.
  String? correct(String typed) => NameSlip(
    known: registryNames,
    own: [
      ...pantryNames,
      ...listNames,
      for (final item in boughtItems) item.name,
    ],
  ).correctItem(typed);

  /// Names that start with [typed], or have a word that does, never [typed]
  /// itself. A prefix match ranks above a word match within each source.
  List<ShoppingSuggestion> suggest(String typed, {int limit = 5}) {
    final query = typed.trim().toLowerCase();
    if (query.length < 2) return const [];
    final seen = <String>{query};
    final result = <ShoppingSuggestion>[];
    final reasons = _reasons();
    for (final source in [reasons.keys, registryNames]) {
      final starts = <String>[];
      final words = <String>[];
      for (final name in source) {
        final lower = name.trim().toLowerCase();
        if (lower.isEmpty || seen.contains(lower)) continue;
        if (lower.startsWith(query)) {
          starts.add(lower);
        } else if (lower
            .split(RegExp(r'\s+'))
            .skip(1)
            .any(
              (word) => word.startsWith(query),
            )) {
          words.add(lower);
        }
      }
      starts.sort((a, b) {
        final byLength = a.length.compareTo(b.length);
        return byLength != 0 ? byLength : a.compareTo(b);
      });
      words.sort();
      for (final lower in [...starts, ...words]) {
        if (result.length >= limit) return result;
        if (seen.add(lower)) {
          result.add(ShoppingSuggestion(_capitalised(lower), reasons[lower]));
        }
      }
    }
    return result;
  }

  /// The user's own names, lowercased. "At home" wins over "bought", since it
  /// is what decides whether the item is needed; of two purchases the later.
  Map<String, SuggestionReason> _reasons() {
    final latest = <String, DateTime?>{};
    for (final item in boughtItems) {
      final lower = item.name.trim().toLowerCase();
      if (lower.isEmpty) continue;
      final at = item.at;
      final known = latest[lower];
      if (!latest.containsKey(lower) ||
          (at != null && (known == null || at.isAfter(known)))) {
        latest[lower] = at;
      }
    }
    final now = clock.now();
    // Calendar days rather than durations, so a week with a clock change
    // still starts on Monday at midnight.
    final thisWeek = DateTime(now.year, now.month, now.day - now.weekday + 1);
    final lastWeek = DateTime(
      thisWeek.year,
      thisWeek.month,
      thisWeek.day - 7,
    );
    return {
      for (final MapEntry(:key, :value) in latest.entries)
        key: value == null || value.isBefore(lastWeek)
            ? SuggestionReason.boughtEarlier
            : value.isBefore(thisWeek)
            ? SuggestionReason.boughtLastWeek
            : SuggestionReason.boughtThisWeek,
      for (final name in pantryNames)
        if (name.trim().isNotEmpty)
          name.trim().toLowerCase(): SuggestionReason.inPantry,
    };
  }

  static String _capitalised(String name) =>
      name[0].toUpperCase() + name.substring(1);
}
