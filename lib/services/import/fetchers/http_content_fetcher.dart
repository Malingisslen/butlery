import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/constants/http_constants.dart';
import 'package:butlery/services/extraction/web_scraper.dart';
import 'package:butlery/services/extraction/platform_detector.dart' as pd;
import 'package:butlery/services/import/fetchers/html_fetch.dart';
import 'package:butlery/services/import/youtube/youtube_link.dart';
import 'package:butlery/services/security/pinned_http_client_factory.dart';

export 'package:butlery/services/import/fetchers/html_fetch.dart';

/// Handles HTTP fetching and web scraping for URL imports.
class HttpContentFetcher {
  static const _fetchTimeout = Duration(seconds: 10);
  static const _maxResponseBytes = 5 * 1024 * 1024; // 5 MB
  static const _maxRedirects = 5;
  static const _redirectStatuses = {301, 302, 303, 307, 308};
  static const _allowedSchemes = {'http', 'https'};
  static const _userAgent = HttpConstants.mobileUserAgent;

  final http.Client? _httpClient;
  final WebScraper Function()? _webScraperFactory;
  final Future<List<InternetAddress>> Function(String host) _dnsLookup;

  HttpContentFetcher({
    http.Client? httpClient,
    WebScraper Function()? webScraperFactory,
    Future<List<InternetAddress>> Function(String host)? dnsLookup,
  }) : _httpClient = httpClient,
       _webScraperFactory = webScraperFactory,
       _dnsLookup = dnsLookup ?? InternetAddress.lookup;

  /// Returns true if the host should be blocked (private/internal addresses).
  static bool isBlockedHost(String host) {
    if (host.isEmpty) return true;

    final lower = host.toLowerCase();
    if (lower == 'localhost') return true;

    final addr = InternetAddress.tryParse(host);
    if (addr == null) return false; // Non-IP hostname, allow

    if (addr.type == InternetAddressType.IPv4) {
      final bytes = addr.rawAddress;
      if (bytes[0] == 127) return true; // 127.0.0.0/8
      if (bytes[0] == 10) return true; // 10.0.0.0/8
      if (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) {
        return true; // 172.16.0.0/12
      }
      if (bytes[0] == 192 && bytes[1] == 168) return true; // 192.168.0.0/16
      if (bytes[0] == 169 && bytes[1] == 254) return true; // 169.254.0.0/16
      if (bytes[0] == 0) return true; // 0.0.0.0
      return false;
    }

    if (addr.type == InternetAddressType.IPv6) {
      final bytes = addr.rawAddress;

      // IPv4-mapped IPv6 (::ffff:x.x.x.x) — check the embedded IPv4
      if (bytes.length == 16 &&
          bytes.sublist(0, 10).every((b) => b == 0) &&
          bytes[10] == 0xFF &&
          bytes[11] == 0xFF) {
        final ipv4Str = '${bytes[12]}.${bytes[13]}.${bytes[14]}.${bytes[15]}';
        return isBlockedHost(ipv4Str);
      }

      // ::1 loopback
      if (bytes.every((b) => b == 0) ||
          (bytes.sublist(0, 15).every((b) => b == 0) && bytes[15] == 1)) {
        return true;
      }
      // fc00::/7 unique local
      if ((bytes[0] & 0xFE) == 0xFC) return true;
      // fe80::/10 link-local
      if (bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80) return true;
      return false;
    }

    return false;
  }

  /// Fetches HTML content from URL with timeout and size limit.
  ///
  /// Returns the decoded page, or the HTTP status that refused it, or neither
  /// when the request never got an answer.
  /// Throws [HttpFetchException] with a user-facing message when the
  /// response exceeds the 5 MB size limit.
  Future<HtmlFetch> fetchHtml(String url) async {
    try {
      var uri = Uri.parse(url);
      final refusal = await _refusalOf(uri);
      if (refusal != null) return refusal;

      // BUT-427: when the caller didn't inject a client, build a pinned one.
      // Pinning is per-host via CertPinConfig (no-op for hosts without pins).
      final client = _httpClient ?? PinnedHttpClientFactory.create();
      final shouldCloseClient = _httpClient == null;
      final clock = Stopwatch()..start();
      final asked = {uri.removeFragment()};

      try {
        // The client would follow a redirect without telling anyone where it
        // leads, past the address check and the certificate pins, so each hop
        // is followed here and put through the same check as the first.
        var streamedResponse = await _send(client, uri, _fetchTimeout);
        for (var hop = 0; _isRedirect(streamedResponse); hop++) {
          unawaited(streamedResponse.stream.listen(null).cancel());
          final next = _resolved(uri, streamedResponse.headers['location']!);
          if (hop == _maxRedirects || next == null) {
            AppLogger.warning('HttpContentFetcher: Redirect not followed');
            return const HtmlFetch.refused();
          }
          uri = next;
          final refusal = await _refusalOf(uri);
          if (refusal != null) {
            // Also when the name could not be looked up: the headless browser
            // would follow the first address to a host nobody has checked.
            return refusal.refused
                ? refusal
                : const HtmlFetch.refused(lostConnection: true);
          }
          // Every address in a loop has been checked. The site wants
          // something only a browser has, a cookie for instance.
          if (!asked.add(uri.removeFragment())) {
            return const HtmlFetch.unreached();
          }
          streamedResponse = await _send(
            client,
            uri,
            _fetchTimeout - clock.elapsed,
          );
        }

        if (streamedResponse.statusCode != 200) {
          return HtmlFetch.status(streamedResponse.statusCode);
        }

        // Check Content-Length header first for early rejection
        final contentLength = streamedResponse.contentLength;
        if (contentLength != null && contentLength > _maxResponseBytes) {
          throw HttpFetchException(
            'Sidan är för stor att importera '
            '(${(contentLength / 1024 / 1024).toStringAsFixed(1)} MB). '
            'Max 5 MB stöds.',
          );
        }

        // Read bytes incrementally with size cap
        // The send timeout ends when the headers arrive; a server that then
        // trickles the body would hold the import forever without this one.
        final bytes = await _readBytesWithLimit(
          streamedResponse.stream,
        ).timeout(_fetchTimeout);

        // Detect charset and decode
        final charset = _detectCharset(
          streamedResponse.headers['content-type'],
          bytes,
        );
        return HtmlFetch.ok(_decodeBytes(bytes, charset));
      } finally {
        if (shouldCloseClient) {
          client.close();
        }
      }
    } on HttpFetchException {
      rethrow;
    } catch (e) {
      AppLogger.warning(
        'HttpContentFetcher: Failed to fetch HTML (${_causeOf(e)})',
      );
      return const HtmlFetch.unreached(lostConnection: true);
    }
  }

  static bool _isRedirect(http.StreamedResponse response) =>
      _redirectStatuses.contains(response.statusCode) &&
      response.headers['location'].orEmptyTrimmed().isNotEmpty;

  static Uri? _resolved(Uri from, String location) {
    try {
      return from.resolve(location.trim());
    } on FormatException {
      return null;
    }
  }

  Future<http.StreamedResponse> _send(
    http.Client client,
    Uri uri,
    Duration timeout,
  ) {
    final request = http.Request('GET', uri)..followRedirects = false;
    request.headers.addAll({
      'User-Agent': _userAgent,
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      'Accept-Language': HttpConstants.acceptLanguage,
      'Upgrade-Insecure-Requests': '1',
      'Sec-Fetch-Dest': 'document',
      'Sec-Fetch-Mode': 'navigate',
      'Sec-Fetch-Site': 'none',
      'Sec-Fetch-User': '?1',
    });
    return client.send(request).timeout(timeout);
  }

  /// Why [uri] may not be requested, or null when it may: only http(s), only
  /// a public host that also resolves to public addresses, and never YouTube,
  /// whose terms forbid reading its pages.
  Future<HtmlFetch?> _refusalOf(Uri uri) async {
    if (!_allowedSchemes.contains(uri.scheme.toLowerCase())) {
      AppLogger.warning(
        'HttpContentFetcher: Blocked non-HTTP scheme: ${uri.scheme}',
      );
      return const HtmlFetch.refused();
    }

    if (isBlockedHost(uri.host)) {
      AppLogger.warning(
        'HttpContentFetcher: Blocked request to a private/internal host',
      );
      return const HtmlFetch.refused();
    }

    if (YouTubeLink.isYouTube('$uri')) {
      return const HtmlFetch.refused(leadsToYouTube: true);
    }

    // DNS rebinding protection: resolve hostname and check resolved IPs
    try {
      final addresses = await _dnsLookup(uri.host);
      for (final addr in addresses) {
        if (isBlockedHost(addr.address)) {
          AppLogger.warning(
            'HttpContentFetcher: DNS resolved to a private/internal IP',
          );
          return const HtmlFetch.refused();
        }
      }
    } catch (e) {
      // DNS resolution failure — block the request (fail-closed)
      AppLogger.warning(
        'HttpContentFetcher: DNS resolution failed (${_causeOf(e)})',
      );
      return const HtmlFetch.unreached(lostConnection: true);
    }
    return null;
  }

  /// What went wrong, for the log. The error's own text can quote the
  /// address, which says what the user reads.
  static String _causeOf(Object error) => switch (error) {
    SocketException(osError: final os?) =>
      'SocketException, OS error ${os.errorCode}',
    _ => '${error.runtimeType}',
  };

  /// Whether the headless browser may be sent to [url]. It is not asked again
  /// about where the page itself leads from there.
  Future<bool> _mayBrowse(String url) async {
    final uri = Uri.tryParse(url);
    return uri != null && await _refusalOf(uri) == null;
  }

  /// Whether the device reaches the internet at all: one name lookup of a
  /// well-known host, asked only after a fetch has already failed.
  Future<bool> hasNetwork() async {
    try {
      final found = await _dnsLookup(
        'one.one.one.one',
      ).timeout(const Duration(seconds: 3));
      return found.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// The page body on a 200, null on anything else. Callers that need to
  /// know WHY a page could not be read use [fetchHtml].
  Future<String?> fetchHtmlWithTimeout(String url) async =>
      (await fetchHtml(url)).html;

  /// Reads bytes from a stream, aborting if the total exceeds [_maxResponseBytes].
  Future<Uint8List> _readBytesWithLimit(http.ByteStream stream) async {
    final builder = BytesBuilder(copy: false);
    var totalBytes = 0;

    await for (final chunk in stream) {
      totalBytes += chunk.length;
      if (totalBytes > _maxResponseBytes) {
        throw const HttpFetchException(
          'Sidan är för stor att importera (>5 MB). Max 5 MB stöds.',
        );
      }
      builder.add(chunk);
    }

    return builder.toBytes();
  }

  /// Detects the character encoding from HTTP Content-Type header and HTML meta tags.
  ///
  /// Priority: Content-Type header charset → HTML <meta charset> → UTF-8 default.
  String _detectCharset(String? contentType, Uint8List bytes) {
    // 1. Check Content-Type header
    if (contentType != null) {
      final headerCharset = _parseCharsetFromContentType(contentType);
      if (headerCharset != null) {
        return _normalizeCharset(headerCharset);
      }
    }

    // 2. Scan first 1024 bytes for <meta charset="..."> or <meta http-equiv="Content-Type"...>
    final head = utf8.decode(
      bytes.sublist(0, bytes.length < 1024 ? bytes.length : 1024),
      allowMalformed: true,
    );

    // <meta charset="utf-8">
    final metaCharset = RegExp(
      r'<meta[^>]+charset=["\s]?([^"\s;>]+)',
      caseSensitive: false,
    ).firstMatch(head);
    if (metaCharset != null) {
      return _normalizeCharset(metaCharset.group(1)!);
    }

    // <meta http-equiv="Content-Type" content="text/html; charset=...">
    final httpEquiv = RegExp(
      r'<meta[^>]+http-equiv=["\s]?Content-Type["\s]?[^>]+charset=([^"\s;>]+)',
      caseSensitive: false,
    ).firstMatch(head);
    if (httpEquiv != null) {
      return _normalizeCharset(httpEquiv.group(1)!);
    }

    return 'utf-8';
  }

  /// Extracts charset value from a Content-Type header string.
  String? _parseCharsetFromContentType(String contentType) {
    final match = RegExp(
      r'charset=([^\s;]+)',
      caseSensitive: false,
    ).firstMatch(contentType);
    return match?.group(1);
  }

  /// Normalizes common charset aliases.
  String _normalizeCharset(String charset) {
    final lower = charset.toLowerCase().replaceAll(
      RegExp(
        r'[\s"'
        ']',
      ),
      '',
    );
    switch (lower) {
      case 'utf8':
      case 'utf-8':
        return 'utf-8';
      case 'iso-8859-1':
      case 'iso88591':
      case 'latin1':
      case 'latin-1':
        return 'latin-1';
      case 'windows-1252':
      case 'cp1252':
        return 'windows-1252';
      default:
        return lower;
    }
  }

  /// Decodes bytes using the detected charset, with UTF-8 → Latin-1 fallback.
  String _decodeBytes(Uint8List bytes, String charset) {
    switch (charset) {
      case 'latin-1':
      case 'windows-1252':
      case 'iso-8859-1':
        return latin1.decode(bytes);
      case 'utf-8':
      default:
        try {
          return utf8.decode(bytes);
        } on FormatException {
          AppLogger.info(
            'HttpContentFetcher: UTF-8 decode failed, falling back to Latin-1',
          );
          return latin1.decode(bytes);
        }
    }
  }

  /// Fetches raw HTML via headless browser (for sites that block simple HTTP).
  Future<String?> tryWebScraperHtml(String url) async {
    try {
      final detector = pd.PlatformDetector();
      final platform = detector.detectPlatform(url);
      final webUrl = detector.convertToWebUrl(url);
      if (!await _mayBrowse(webUrl)) return null;

      final webScraper = _webScraperFactory?.call() ?? WebScraper();

      try {
        final html = await webScraper.fetchRawHtml(webUrl, platform);
        if (html != null && html.length > 100) {
          return html;
        }
        return null;
      } finally {
        webScraper.dispose();
      }
    } catch (e) {
      AppLogger.warning(
        'HttpContentFetcher: WebScraper HTML fetch failed (${_causeOf(e)})',
      );
      return null;
    }
  }

  /// Attempts extraction using WebScraper for platform-specific handling.
  Future<String?> tryWebScraper(String url) async {
    try {
      final detector = pd.PlatformDetector();
      final platform = detector.detectPlatform(url);
      final webUrl = detector.convertToWebUrl(url);
      if (!await _mayBrowse(webUrl)) return null;

      final webScraper = _webScraperFactory?.call() ?? WebScraper();

      try {
        final extractionResult = await webScraper.performExtraction(
          webUrl,
          platform,
        );

        if (extractionResult.success &&
            extractionResult.extractedText != null) {
          return extractionResult.extractedText;
        }

        return null;
      } finally {
        webScraper.dispose();
      }
    } catch (e) {
      AppLogger.warning(
        'HttpContentFetcher: WebScraper failed (${_causeOf(e)})',
      );
      return null;
    }
  }
}
