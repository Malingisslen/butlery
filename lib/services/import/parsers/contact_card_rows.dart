/// The address, account and web lines of a shop or a blog on a page.
abstract final class ContactCardRows {
  static bool isContactLine(String line) {
    final text = line.trim();
    return _contactLabel.hasMatch(text) ||
        _account.hasMatch(text) ||
        _webAddress.hasMatch(text) ||
        _email.hasMatch(text);
  }

  static final _contactLabel = RegExp(
    r'^(?:adress|instagram|facebook|tiktok|youtube|webb|webbplats|webbsida|'
    r'hemsida|e-?post|e-?mail|telefon)\s*:\s*\S',
    caseSensitive: false,
  );
  static final _account = RegExp(r'^@[\w.]+$');

  /// Only with a scheme or "www": a full stop with no space after it ("t.ex",
  /// "salt.peppar") has the shape of a bare domain.
  static final _webAddress = RegExp(
    r'^(?:https?://|www\.)\S+$',
    caseSensitive: false,
  );
  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[a-z]{2,}$');

  /// "Namn: …", "Typ: …" and "Plats: …" joined to a contact line by nothing
  /// but other labelled lines, and the place's name alone above them.
  static bool isInCard(
    List<String> lines,
    int i,
    Set<String> places,
  ) {
    final text = lines[i].trim();
    final isName = places.contains(text);
    if (!isName && !labelled.hasMatch(text)) return false;
    bool contact(int step) {
      for (var at = i + step; at >= 0 && at < lines.length; at += step) {
        final other = lines[at].trim();
        if (!labelled.hasMatch(other)) return false;
        if (_contactLabel.hasMatch(other)) return true;
      }
      return false;
    }

    return contact(1) || (!isName && contact(-1));
  }

  static final labelled = RegExp(
    r'^(?:adress|instagram|facebook|tiktok|youtube|webb|webbplats|webbsida|'
    r'hemsida|e-?post|e-?mail|telefon|namn|typ|plats)\s*:\s*(\S.*)$',
    caseSensitive: false,
  );
}
