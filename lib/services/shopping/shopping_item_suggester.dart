/// Which items "Lägg till vara" offers while the name is typed: what the
/// pantry already holds first, then the ingredient registry. No AI and no
/// network: the lists are read once when the sheet opens.
class ShoppingItemSuggester {
  const ShoppingItemSuggester({
    this.pantryNames = const [],
    this.registryNames = const [],
  });

  static const empty = ShoppingItemSuggester();

  final List<String> pantryNames;
  final Iterable<String> registryNames;

  /// Names that start with [typed], or have a word that does, never [typed]
  /// itself. A prefix match ranks above a word match within each source.
  List<String> suggest(String typed, {int limit = 5}) {
    final query = typed.trim().toLowerCase();
    if (query.length < 2) return const [];
    final seen = <String>{query};
    final result = <String>[];
    for (final source in [pantryNames, registryNames]) {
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
        if (seen.add(lower)) result.add(_capitalised(lower));
      }
    }
    return result;
  }

  static String _capitalised(String name) =>
      name[0].toUpperCase() + name.substring(1);
}
