import 'package:butlery/services/recipe/original_page_policy.dart';

/// Where "Sök recept på nätet" goes for what the user typed.
class RecipeWebSearch {
  /// When a page is read. Recipe data is often in place long before ads let a
  /// page finish.
  static const readAfter = [
    Duration(seconds: 1),
    Duration(seconds: 3),
    Duration(seconds: 7),
  ];

  /// Longer than any recipe page; a page that never ends is not read.
  static const maxPageLength = 5000000;

  const RecipeWebSearch._();

  static const engineHost = 'duckduckgo.com';

  static final _saysRecipe = RegExp('recept|recipe', caseSensitive: false);

  /// The results for [typed], or the page itself when a web address was typed.
  /// Null when there is nothing to look for.
  static Uri? addressFor(String typed) {
    final text = typed.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty) return null;
    if (RegExp(r'^https?://\S+$', caseSensitive: false).hasMatch(text)) {
      final page = OriginalPagePolicy.pageFor(text);
      if (page != null) return page;
    }
    return Uri.https(engineHost, '/', {
      'q': _saysRecipe.hasMatch(text) ? text : '$text recept',
      'kl': 'se-sv',
      'kad': 'sv_SE',
      // Strict, since teenagers use the app too. DuckDuckGo asks apps to leave
      // its ads and its header on, so neither is switched off here.
      'kp': '1',
    });
  }

  static final _tracking = RegExp(
    r'^(utm_\w+|msclkid|gclid|gbraid|wbraid|dclid|fbclid|yclid|ttclid)=',
    caseSensitive: false,
  );

  /// [address] without what an ad adds to follow the reader, since the saved
  /// link goes with the recipe to those it is shared with.
  static String withoutTracking(String address) {
    final uri = Uri.tryParse(address);
    if (uri == null || !uri.hasQuery) return address;
    final parts = uri.query.split('&');
    final kept = parts.where((part) => !_tracking.hasMatch(part)).toList();
    if (kept.length == parts.length) return address;
    final rest = address.substring(0, address.indexOf('?'));
    final fragment = uri.hasFragment ? '#${uri.fragment}' : '';
    return kept.isEmpty ? '$rest$fragment' : '$rest?${kept.join('&')}$fragment';
  }

  static bool isEngine(String host) {
    final name = host.toLowerCase();
    return name == engineHost || name.endsWith('.$engineHost');
  }
}
