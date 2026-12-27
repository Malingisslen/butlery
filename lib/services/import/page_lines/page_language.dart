import 'package:html/dom.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';

/// Whether a page is in one of the languages the page-line question is asked
/// about (BUT-2609). A page in any other language is read as before.
abstract final class PageLanguage {
  static final _word = RegExp(r'\p{L}+', unicode: true);

  /// Small words that every text in Swedish or English is full of and that the
  /// neighbouring languages spell in another way.
  static const _small = {
    'och', 'att', 'är', 'från', 'till', 'inte', 'också', 'några', 'när', //
    'the', 'and', 'with', 'this', 'you', 'your', 'that', 'until', 'from',
  };

  /// With fewer words the text says nothing for certain.
  static const _enoughWords = 80;

  static bool isSwedishOrEnglish(Document page, List<String> lines) {
    final words = [
      for (final line in lines)
        for (final m in _word.allMatches(line.toLowerCase())) m.group(0)!,
    ];
    final small = words.where(_small.contains).length;
    final share = words.isEmpty ? 0.0 : small / words.length;
    if (words.length >= _enoughWords) {
      if (share >= _certainly) return true;
      if (share < _hardly) return false;
    }
    // What the page says of itself is often the theme's own language, so it
    // only settles what the words leave open.
    final said = (page.documentElement?.attributes['lang'])
        .orEmpty()
        .toLowerCase();
    return said.isEmpty || said.startsWith('sv') || said.startsWith('en');
  }

  static const _certainly = 0.03;
  static const _hardly = 0.01;
}
