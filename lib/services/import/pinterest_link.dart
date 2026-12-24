import 'package:butlery/services/import/fetchers/html_fetch.dart';
import 'package:html/parser.dart' as html_parser;

/// A pin is a picture with a link to the page it was saved from; the recipe
/// is on that page.
abstract final class PinterestLink {
  static final _pinterest = RegExp(
    r'^(?:[a-z0-9-]+\.)*(?:pin\.it|pinterest\.(?:[a-z]{2,3}|co\.[a-z]{2}|com\.[a-z]{2}))$',
  );

  static bool isPinterest(String input) {
    final host = _linkOf(input)?.host.toLowerCase();
    return host != null && _pinterest.hasMatch(host);
  }

  /// The link as an address, adding the scheme a pasted link may lack.
  static String addressOf(String input) =>
      _linkOf(input)?.toString() ?? input.trim();

  /// What to import for [input]: the source page of a pin, otherwise [input]
  /// unchanged, so a pin with no source is read like any link.
  static Future<String> follow(
    String input,
    Future<HtmlFetch> Function(String url) fetch,
  ) async {
    if (!isPinterest(input)) return input;
    try {
      final page = (await fetch(addressOf(input))).html;
      return (page == null ? null : sourceIn(page)) ?? input;
    } on HttpFetchException {
      // An oversized pin page: read the link as before.
      return input;
    }
  }

  /// The page a pin's own page names as its source, or null.
  static String? sourceIn(String pageHtml) {
    for (final meta
        in html_parser.parse(pageHtml).getElementsByTagName('meta')) {
      final key = meta.attributes['property'] ?? meta.attributes['name'];
      if (key != 'og:see_also' && key != 'pinterestapp:source') continue;
      final content = meta.attributes['content'];
      if (content == null) continue;
      final uri = Uri.tryParse(content.trim());
      if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
        continue;
      }
      if (uri.host.isEmpty || isPinterest(uri.toString())) continue;
      return uri.toString();
    }
    return null;
  }

  static Uri? _linkOf(String input) {
    final text = input.trim();
    if (text.isEmpty || text.contains(RegExp(r'\s'))) return null;
    final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
    return uri == null || uri.host.isEmpty ? null : uri;
  }
}
