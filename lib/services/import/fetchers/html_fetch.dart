/// Exception for HTTP fetch errors with user-facing messages.
class HttpFetchException implements Exception {
  final String message;
  const HttpFetchException(this.message);

  @override
  String toString() => message;
}

/// The outcome of one page fetch: the body, or why there is none.
class HtmlFetch {
  /// The decoded page on a 200; null otherwise.
  final String? html;

  /// The HTTP status when the server answered with something other than 200.
  final int? statusCode;

  /// True when the failure could be a missing network (DNS failure, timeout,
  /// connection error).
  final bool lostConnection;

  /// True when the address, or one it redirects to, may not be requested.
  final bool refused;

  /// True when the refused address is YouTube's.
  final bool leadsToYouTube;

  const HtmlFetch.ok(String this.html)
    : statusCode = null,
      lostConnection = false,
      refused = false,
      leadsToYouTube = false;
  const HtmlFetch.status(int this.statusCode)
    : html = null,
      lostConnection = false,
      refused = false,
      leadsToYouTube = false;

  /// DNS failure, timeout, connection error or a redirect loop.
  const HtmlFetch.unreached({this.lostConnection = false})
    : html = null,
      statusCode = null,
      refused = false,
      leadsToYouTube = false;

  const HtmlFetch.refused({
    this.leadsToYouTube = false,
    this.lostConnection = false,
  }) : html = null,
       statusCode = null,
       refused = true;
}
