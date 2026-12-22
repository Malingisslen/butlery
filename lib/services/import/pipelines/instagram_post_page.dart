import 'package:html/parser.dart' as html_parser;

import 'package:butlery/core/extensions/default_value_extensions.dart';

/// Reads a post's text out of its public Instagram page, and says which links
/// lead to such a page.
///
/// The text the page shows is cut after its first line. The whole of it is in
/// the page's description tag, inside Instagram's own words:
/// `12 likes, 3 comments - name December 20, 2026: "the text". `
abstract final class InstagramPostPage {
  static final _link = RegExp(
    r'(?:https?://)?(?:[a-z0-9-]{1,63}\.)*(?:instagram\.com|instagr\.am)/[^\s<>"]+',
    caseSensitive: false,
  );

  static const _hosts = {
    'instagram.com',
    'www.instagram.com',
    'm.instagram.com',
    'instagr.am',
    'www.instagr.am',
  };

  /// A post, reel or IGTV video, on its own or under an account's name. What
  /// stands under `share` is a code of its own, not the post's.
  static final _post = RegExp(
    r'^/(?:([A-Za-z0-9_.]+)/)?(p|reels?|tv)/([A-Za-z0-9_-]+)',
  );

  static final _insideAddress = RegExp(r'[\w./@=&%?#-]');

  /// The address of the post [input] links to, or null when it links to none.
  /// Without the query, which says who shared the link.
  static Uri? addressOf(String input) {
    for (final match in _link.allMatches(input)) {
      final raw = match.group(0)!;
      // "notinstagram.com" and "a.example/?u=instagram.com/p/x" are not
      // Instagram's.
      if (match.start > 0 && _insideAddress.hasMatch(input[match.start - 1])) {
        continue;
      }
      final uri = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
      if (uri == null || !_hosts.contains(uri.host.toLowerCase())) continue;
      final post = _post.firstMatch(uri.path);
      if (post == null) continue;
      final kind = post.group(2) == 'reels' ? 'reel' : post.group(2)!;
      final share = post.group(1) == 'share' ? '/share' : '';
      return Uri(
        scheme: 'https',
        host: 'www.instagram.com',
        path: '$share/$kind/${post.group(3)}/',
      );
    }
    return null;
  }

  // Quoted values can hold ">", so the tag's end is looked for outside them.
  static final _meta = RegExp(
    '<meta\\b(?:[^>"\']|"[^"]*"|\'[^\']*\')*>',
    caseSensitive: false,
  );

  /// Whether [html] has come far enough to hold a post's description.
  static bool isLoaded(String html) =>
      _property(html, 'og:description') != null;

  /// The text of the post [html] shows, or null when the page holds none: the
  /// post has no text, is private or removed, or the page asks for a login.
  ///
  /// A description whose closing quote is missing has been cut, and a cut
  /// text would give a recipe without its last ingredients.
  static String? captionOf(String html) {
    final description = _property(html, 'og:description');
    if (description == null) return null;
    final caption = _quoted.firstMatch(description)?.group(1)?.trim();
    return caption == null || caption.isEmpty ? null : caption;
  }

  /// From the first quote, which Instagram's own words end with, to the last.
  static final _quoted = RegExp(
    r'^[^"“”]*:\s*["“](.*)["”]\.?\s*$',
    dotAll: true,
  );

  /// The post's address as the page [html] itself gives it.
  static Uri? ownAddressOf(String html) =>
      addressOf(_property(html, 'og:url').orEmpty());

  static String? _property(String html, String name) {
    for (final tag in _meta.allMatches(html)) {
      final text = tag.group(0)!;
      if (!text.contains(name)) continue;
      final attributes = html_parser
          .parse(text)
          .querySelector('meta')
          ?.attributes;
      if (attributes?['property'] == name) return attributes?['content'];
    }
    return null;
  }
}
