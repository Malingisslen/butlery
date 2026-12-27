import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';

/// The page's own words for what the AI pointed at (BUT-2609). Nothing here
/// ever returns a word the page does not have.
abstract final class PageWords {
  static final _token = RegExp(
    r'\p{L}+|\p{N}+(?:[.,/⁄]\p{N}+)*',
    unicode: true,
  );
  static final _letter = RegExp(r'\p{L}', unicode: true);

  /// How many words of the page may stand between two of a quote's: "1 dl av
  /// det kokta riset" for "1 dl ris".
  static const _maxGap = 3;

  /// The piece of [line] that says [quote], or null. The amounts have to be
  /// the same; a word may have another ending on the page.
  static String? of(String quote, String line) {
    final piece = _verbatim(quote, line) ?? _inOtherForm(quote, line);
    return piece == null
        ? null
        : piece +
              (_parenthesis
                      .matchAsPrefix(line, line.indexOf(piece) + piece.length)
                      ?.group(0))
                  .orEmpty();
  }

  /// "12,5 g jäst (1/4 paket)": what the page adds in a parenthesis is said of
  /// the food before it, and can name another ("smör (eller olja)").
  static final _parenthesis = RegExp(r'\s?\([^()]{1,60}\)');

  static String? _verbatim(String quote, String line) {
    final words = quote.trim().split(_spaces).where((w) => w.isNotEmpty);
    if (words.isEmpty) return null;
    final found = RegExp(
      words.map(RegExp.escape).join(r'\s+'),
      caseSensitive: false,
      unicode: true,
    ).allMatches(line);
    for (final m in found) {
      if (!_isCut(line, m.start, m.end)) return m.group(0);
    }
    return null;
  }

  /// Whether [start] or [end] stands inside a word or an amount of [line].
  static bool _isCut(String line, int start, int end) =>
      _cutsAmount(line, start) ||
      _insideWord.hasMatch(
            line.substring(start > 0 ? start - 1 : 0, start + 1),
          ) &&
          start > 0 ||
      end < line.length &&
          _insideWord.hasMatch(line.substring(end - 1, end + 1));

  static final _spaces = RegExp(r'\s+');
  static final _insideWord = RegExp(r'^[\p{L}\p{N}]{2}$', unicode: true);

  static String? _inOtherForm(String quote, String line) {
    final wanted = _tokensOf(quote);
    if (wanted.isEmpty) return null;
    final page = _tokensOf(line);
    String? best;
    for (var start = 0; start < page.length; start++) {
      if (!_same(wanted.first.text, page[start].text)) continue;
      var at = start;
      var found = true;
      for (final next in wanted.skip(1)) {
        final hit = [
          for (var i = at + 1; i <= at + 1 + _maxGap && i < page.length; i++)
            if (_same(next.text, page[i].text)) i,
        ].firstOrNull;
        if (hit == null) {
          found = false;
          break;
        }
        at = hit;
      }
      if (!found || _cutsAmount(line, page[start].start)) continue;
      final piece = line.substring(page[start].start, page[at].end);
      if (best == null || piece.length < best.length) best = piece;
    }
    return best;
  }

  /// [food] as [line] has it, with the amount right before it when there is
  /// one: "2 dl mjölk", or only "smör".
  static String? foodAt(String food, String line) {
    final page = _tokensOf(line);
    String? first;
    for (final (at, token) in page.indexed) {
      if (!_same(food, token.text)) continue;
      final words = _withAmount(at, page, line);
      // "Rosta jordnötterna. Ta 1 dl jordnötter": the one that is measured.
      if (!_letter.hasMatch(words[0])) return words;
      first ??= words;
    }
    return first;
  }

  static String _withAmount(
    int at,
    List<({String text, int start, int end})> page,
    String line,
  ) {
    var from = at;
    for (var i = at - 1; i >= 0 && i >= at - 1 - _maxGap; i--) {
      if (_clauseEnd.hasMatch(line.substring(page[i].end, page[i + 1].start))) {
        break;
      }
      if (!_letter.hasMatch(page[i].text)) {
        from = i;
        break;
      }
    }
    var start = page[from].start;
    // "½" and "1/2" stand as digits; "2–3 dl" keeps its first number.
    if (from > 0 &&
        !_letter.hasMatch(page[from].text) &&
        !_letter.hasMatch(page[from - 1].text) &&
        _range.hasMatch(line.substring(page[from - 1].end, start))) {
      start = page[from - 1].start;
    }
    return line.substring(start, page[at].end);
  }

  static final _clauseEnd = RegExp(r'[.;:!?()]|,\s');
  static final _range = RegExp(r'^\s*[–-]?\s*$');
  static final _numberBefore = RegExp(r'\p{N}\s*[.,/⁄–-]?\s*$', unicode: true);

  /// "5 dl mjölk" is not on a line that says "2,5 dl mjölk".
  static bool _cutsAmount(String line, int start) =>
      !_letter.hasMatch(line[start]) &&
      _numberBefore.hasMatch(line.substring(0, start));

  static bool _same(String a, String b) => _letter.hasMatch(a)
      ? ReadingCover.isSameWord(a, b)
      : a.replaceAll('⁄', '/') == b.replaceAll('⁄', '/');

  static List<({String text, int start, int end})> _tokensOf(String text) => [
    for (final m in _token.allMatches(text))
      (text: m.group(0)!, start: m.start, end: m.end),
  ];
}
