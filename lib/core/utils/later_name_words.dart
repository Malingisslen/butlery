/// Finds a person by a word of their name after the first ("sven" for "Anna
/// Svensson", "maria sv" for "Anna Maria Svensson").
///
/// Firestore can search the start of a string but not the start of a word
/// inside it, so the profile stores the beginnings of its later words. The
/// first word is left out because the search on the start of the whole name
/// already finds it, and the two searches then do not read the same profiles.
abstract final class LaterNameWords {
  /// The app asks for at least two characters before it searches.
  static const int minLength = 2;
  static const int maxLength = 20;
  static const int maxWords = 5;

  static final RegExp _wordCharacter = RegExp(
    r'[\p{L}\p{N}\p{M}]',
    unicode: true,
  );

  /// The beginnings of [displayName]'s later words, each running on into the
  /// words after it.
  static List<String> prefixes(String displayName) {
    final name = displayName.toLowerCase().runes.toList();
    final found = <String>{};
    for (final start in _laterWordStarts(name).take(maxWords)) {
      for (
        var length = minLength;
        length <= maxLength && start + length <= name.length;
        length++
      ) {
        final prefix = String.fromCharCodes(name, start, start + length);
        // A query is trimmed, so it never ends in a space.
        if (prefix.trimRight().length == prefix.length) found.add(prefix);
      }
    }
    return found.toList();
  }

  /// The stored prefix that [normalizedQuery] (trimmed, lower case) asks for,
  /// or null when it is too short to have one. [matches] checks the rest of a
  /// query longer than [maxLength].
  static String? searchPrefix(String normalizedQuery) {
    final query = normalizedQuery.runes;
    if (query.length < minLength) return null;
    return String.fromCharCodes(query.take(maxLength)).trimRight();
  }

  /// Whether a later word of [displayName] starts with [normalizedQuery].
  static bool matches(String displayName, String normalizedQuery) {
    final name = displayName.toLowerCase().runes.toList();
    return _laterWordStarts(name).any(
      (start) => String.fromCharCodes(name, start).startsWith(normalizedQuery),
    );
  }

  static Iterable<int> _laterWordStarts(List<int> name) sync* {
    for (var i = 1; i < name.length; i++) {
      if (_isWordCharacter(name[i]) && !_isWordCharacter(name[i - 1])) yield i;
    }
  }

  static bool _isWordCharacter(int rune) =>
      _wordCharacter.hasMatch(String.fromCharCode(rune));
}
