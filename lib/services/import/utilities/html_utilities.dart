import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

/// Utility functions for processing HTML content during recipe import.
class HtmlUtilities {
  HtmlUtilities._();

  /// Extracts page title from HTML using og:title, <title>, or <h1>.
  static String? extractTitleFromHtml(String html) {
    final ogTitleMatch = RegExp(
      r'<meta[^>]+property="og:title"[^>]+content="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(html);
    if (ogTitleMatch != null) {
      return cleanTitle(ogTitleMatch.group(1)!);
    }

    final ogTitleMatchSingle = RegExp(
      "<meta[^>]+property='og:title'[^>]+content='([^']+)'",
      caseSensitive: false,
    ).firstMatch(html);
    if (ogTitleMatchSingle != null) {
      return cleanTitle(ogTitleMatchSingle.group(1)!);
    }

    final titleMatch = RegExp(
      r'<title[^>]*>([^<]+)</title>',
      caseSensitive: false,
    ).firstMatch(html);
    if (titleMatch != null) {
      return cleanTitle(titleMatch.group(1)!);
    }

    final h1Match = RegExp(
      r'<h1[^>]*>([^<]+)</h1>',
      caseSensitive: false,
    ).firstMatch(html);
    if (h1Match != null) {
      return cleanTitle(h1Match.group(1)!);
    }

    return null;
  }

  /// The page's og:image as an absolute https URL, or null. Relative paths
  /// resolve against [pageUrl]; plain http is refused because the image is
  /// shown under the page's name as a borrowed photo.
  static String? extractOgImage(String html, String pageUrl) {
    final attr = RegExp(
      '([a-zA-Z:_-]+)\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')',
    );
    final base = Uri.tryParse(pageUrl);
    if (base == null) return null;
    for (final tag in RegExp(
      r'<meta\b[^>]*>',
      caseSensitive: false,
    ).allMatches(html)) {
      final attrs = <String, String>{
        for (final m in attr.allMatches(tag.group(0)!))
          m.group(1)!.toLowerCase(): (m.group(2) ?? m.group(3)).orEmpty(),
      };
      final key = (attrs['property'] ?? attrs['name'])?.toLowerCase();
      if (key != 'og:image' && key != 'og:image:secure_url') continue;
      final raw = attrs['content']
          ?.replaceAll(RegExp('&(?:amp|#0*38);'), '&')
          .trim();
      if (raw == null || raw.isEmpty) continue;
      final parsed = Uri.tryParse(raw);
      if (parsed == null) continue;
      final resolved = base.resolveUri(parsed);
      if (resolved.scheme == 'https' && resolved.host.isNotEmpty) {
        return resolved.toString();
      }
    }
    return null;
  }

  /// The photo a page without recipe data shows for its recipe: the one it
  /// names itself, else the first photo in the post.
  static String? extractPageImage(String html, String pageUrl) {
    final named = extractOgImage(html, pageUrl);
    if (named != null) return named;
    final base = Uri.tryParse(pageUrl);
    if (base == null) return null;
    final document = html_parser.parse(html);
    final post =
        document.querySelector(_postText) ??
        document.querySelector('article, main, [role="main"]');
    for (final image in [...?post?.querySelectorAll('img')]) {
      final source = _photoAddress(image);
      final parsed = source == null ? null : Uri.tryParse(source);
      if (parsed == null) continue;
      final resolved = base.resolveUri(parsed);
      if (resolved.scheme == 'https' && resolved.host.isNotEmpty) {
        return resolved.toString();
      }
    }
    return null;
  }

  static const _postText =
      '.post-body, .entry-content, .post-content, .article-body, '
      '.articlebody, .post-entry, [itemprop="articleBody"]';

  static final _notAPhoto = RegExp(
    r'\.(?:svg|gif)(?:\s|$)|logo|icon|avatar|emoji|gravatar|pixel|smil',
    caseSensitive: false,
  );

  /// Where the photo itself is, or null for a logo, a button or a counter.
  static String? _photoAddress(Element image) {
    final attributes = image.attributes;
    // A photo loaded late has a stand-in in `src`.
    final source =
        (attributes['data-src'] ??
                attributes['data-lazy-src'] ??
                attributes['src'])
            .orEmpty()
            .trim();
    if (source.isEmpty || source.startsWith('data:')) return null;
    // Not the host: "foodblogofsara.se" is no logo.
    final path = (Uri.tryParse(source)?.path).orEmpty();
    if (_notAPhoto.hasMatch('$path ${image.className}')) return null;
    for (final side in ['width', 'height']) {
      final pixels = int.tryParse(attributes[side].orEmpty());
      if (pixels != null && pixels < 150) return null;
    }
    return source;
  }

  /// Cleans title by removing site name suffixes and normalizing whitespace.
  static String cleanTitle(String title) {
    return title
        .replaceAll(RegExp(r'\s*[-|]\s*.*$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
