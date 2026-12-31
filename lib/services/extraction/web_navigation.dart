part of 'web_scraper.dart';

/// Whether the import may stand at [url], as `HttpContentFetcher` judges
/// each address: a public host, and never YouTube, whose terms forbid
/// reading its pages.
Future<bool> _mayVisit(Uri url, PublicHosts hosts) async =>
    !YouTubeLink.isYouTube('$url') && await hosts.allows(url);

/// Whether the page may take the step it asks for. An app link is stopped
/// because it would end the load.
Future<NavigationActionPolicy> _judge(
  NavigationAction action,
  PublicHosts hosts,
) async {
  final url = action.request.url;
  // An error here would be read as a yes by the browser.
  try {
    if (url == null || !url.hasScheme || WebScraper.isAppLink(url)) {
      return NavigationActionPolicy.CANCEL;
    }
    final isPage = const {'http', 'https'}.contains(url.scheme);
    final allowed =
        !isPage ||
        (action.isForMainFrame
            ? await _mayVisit(url, hosts)
            : !PublicHosts.isBlocked(url.host));
    if (allowed) return NavigationActionPolicy.ALLOW;
  } catch (e) {
    AppLogger.debug('WebScraper: step not judged: ${e.runtimeType}');
  }
  return NavigationActionPolicy.CANCEL;
}

/// The markup and where it stands, null when there is none or the address
/// is not one the import may read.
Future<({Uri address, String html})?> _readMarkup(
  InAppWebViewController controller,
  PublicHosts hosts,
) async {
  final page = await PageMarkup.read(controller);
  final address = page == null ? null : Uri.tryParse(page.address);
  if (page == null || address == null) return null;
  if (!await _mayVisit(address, hosts)) return null;
  return (address: address, html: page.html);
}

/// The markup as it stands once the text has been read, so that both show the
/// same page: one that builds itself may have been half built at [first].
/// [first] is kept when the browser now shows another site or a robot check.
Future<String> _laterMarkup(
  InAppWebViewController controller,
  PublicHosts hosts,
  ({Uri address, String html}) first,
) async {
  try {
    final later = await _readMarkup(controller, hosts);
    return later != null &&
            _sameSite(later.address, first.address) &&
            !isBotChallengePage(later.html)
        ? later.html
        : first.html;
  } catch (_) {
    return first.html;
  }
}

bool _sameSite(Uri a, Uri b) =>
    a.scheme == b.scheme && a.host == b.host && a.port == b.port;
