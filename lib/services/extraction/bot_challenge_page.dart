/// Whether [html] is a site's robot check ("Just a moment…") and not the
/// page that was asked for. A check page carries no recipe, so reading it as
/// one turns the blog text around it into steps and ingredients.
bool isBotChallengePage(String html) {
  if (!_marker.hasMatch(html)) return false;
  // A real recipe page can embed the check script as well; its structured
  // recipe is what tells the two apart.
  if (_recipeJsonLd.hasMatch(html)) return false;
  return _visibleLength(html) < _maxVisibleChars;
}

const int _maxVisibleChars = 600;

final RegExp _marker = RegExp(
  r'_cf_chl_opt|<title>\s*(?:just a moment|checking your browser|attention required)|'
  r'enable javascript and cookies to continue|cf-browser-verification',
  caseSensitive: false,
);

final RegExp _recipeJsonLd = RegExp(
  r'''"@type"\s*:\s*(?:\[[^\]]*)?"Recipe"''',
  caseSensitive: false,
);

int _visibleLength(String html) {
  final withoutBlocks = html.replaceAll(
    RegExp(
      r'<(script|style|noscript)\b[^>]*>.*?</\1>',
      caseSensitive: false,
      dotAll: true,
    ),
    ' ',
  );
  final text = withoutBlocks
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return text.length;
}
