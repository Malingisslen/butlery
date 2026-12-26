/// Headless web scraping service for extracting recipe content from social media and cooking websites.
/// Provides platform-specific extraction strategies (Instagram, Facebook, TikTok, recipe sites) using
/// headless browser technology with timeout management and proper resource cleanup.

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show VoidCallback, visibleForTesting;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'dart:async';
import 'dart:io' show InternetAddress;
import 'package:butlery/core/constants/http_constants.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/extraction/bot_challenge_page.dart';
import 'package:butlery/services/extraction/page_markup.dart';
import 'package:butlery/services/extraction/platform_detector.dart' as pd;
import 'package:butlery/services/extraction/web_page_data.dart';
import 'package:butlery/services/import/import_cancel.dart';
import 'package:butlery/services/import/youtube/youtube_link.dart';
import 'package:butlery/services/security/public_hosts.dart';
import 'package:butlery/services/social_media_extractor.dart';

// Extractor imports
import 'package:butlery/services/extraction/extractors/instagram_content_extractor.dart';
import 'package:butlery/services/extraction/extractors/recipe_site_content_extractor.dart';
import 'package:butlery/services/extraction/extractors/social_platform_content_extractor.dart';

/// A wait, not motion (produktbeslut R8-9 = A).
const Duration _instagramSettleWait = Duration(milliseconds: 350);

/// A wait, not motion (produktbeslut R8-9 = A).
const Duration _pageSettleWait = Duration(milliseconds: 200);

/// One loaded page: its HTML and the text a reader would see, null when none
/// could be taken.
typedef WebPage = ({String html, String? text});

/// Headless web scraper with platform-specific content extraction.
class WebScraper {
  HeadlessInAppWebView? _headlessWebView;
  bool _isDisposed = false;

  /// Ends the hold that keeps the app from emptying the browser's store while
  /// this page is being read.
  VoidCallback? _releaseWebData;
  Completer<void>? _pendingCleanup;

  static const Duration _extractionTimeout = Duration(seconds: 15);

  // Platform-specific extractors
  late final InstagramContentExtractor _instagramExtractor;
  late final RecipeSiteContentExtractor _recipeSiteExtractor;
  late final SocialPlatformContentExtractor _socialPlatformExtractor;

  final Future<List<InternetAddress>> Function(String host)? _dnsLookup;

  WebScraper({
    @visibleForTesting
    Future<List<InternetAddress>> Function(String host)? dnsLookup,
  }) : _dnsLookup = dnsLookup {
    _initializeExtractors();
  }

  void _initializeExtractors() {
    _instagramExtractor = InstagramContentExtractor(
      isDisposed: () => _isDisposed,
    );

    _recipeSiteExtractor = RecipeSiteContentExtractor(
      isDisposed: () => _isDisposed,
      selectors: _platformSelectors[pd.SourcePlatform.recipesite] ?? [],
    );

    _socialPlatformExtractor = SocialPlatformContentExtractor(
      isDisposed: () => _isDisposed,
      platformSelectors: _platformSelectors,
    );
  }

  /// Extracts recipe content from URL using headless browser with platform-specific strategies.
  /// Handles browser initialization, timeout management (15s), platform parsing, and resource cleanup.
  Future<ExtractionResult> performExtraction(
    String url,
    pd.SourcePlatform platform,
  ) async {
    // Wait for any pending cleanup from a previous extraction to complete
    // before resetting state — prevents race where _safeCleanup sets
    // _isDisposed=true after we already reset it to false.
    if (_pendingCleanup != null && !_pendingCleanup!.isCompleted) {
      await _pendingCleanup!.future;
    }

    _isDisposed = false;
    if (_headlessWebView != null) {
      try {
        _headlessWebView?.dispose();
      } catch (e) {
        AppLogger.debug('WebView dispose: $e');
      }
      _headlessWebView = null;
    }
    _releaseWebData?.call();
    _releaseWebData = WebPageData.hold();

    final hosts = PublicHosts(dnsLookup: _dnsLookup);
    final address = Uri.tryParse(url);
    if (address == null || !await _mayVisit(address, hosts)) {
      _releaseWebData?.call();
      return ExtractionResult(
        success: false,
        error: 'The address may not be loaded',
        metadata: const {'reason': 'network'},
      );
    }
    final completer = Completer<ExtractionResult>();
    bool hasExtracted = false;
    bool sawBotChallenge = false;

    // Set timeout
    late final Timer timeoutTimer;
    timeoutTimer = Timer(_extractionTimeout, () {
      if (!completer.isCompleted && !_isDisposed) {
        completer.complete(
          ExtractionResult(
            success: false,
            error: sawBotChallenge
                ? 'The site answered with a robot check'
                : 'Timeout: Could not load page within ${_extractionTimeout.inSeconds} seconds',
            metadata: {'reason': sawBotChallenge ? 'bot_challenge' : 'network'},
          ),
        );
        Future.delayed(const Duration(milliseconds: 500), () {
          _safeCleanup();
        });
      }
    });

    try {
      // Create headless WebView
      _headlessWebView = HeadlessInAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(url)),
        initialSettings: InAppWebViewSettings(
          userAgent: _getUserAgent(platform),
          javaScriptEnabled: true,
          useShouldOverrideUrlLoading: true,
          domStorageEnabled: true,
          databaseEnabled: false,
          clearCache: true,
        ),
        onProgressChanged: (controller, progress) {
          if (_isDisposed || completer.isCompleted) return;

          if (progress == 100 && !hasExtracted && !completer.isCompleted) {
            hasExtracted = true;

            final delay = platform == pd.SourcePlatform.instagram
                ? _instagramSettleWait
                : _pageSettleWait;

            Future.delayed(delay, () async {
              if (!completer.isCompleted &&
                  !_isDisposed &&
                  _headlessWebView != null) {
                try {
                  // A robot check settles on progress 100 too; the page the
                  // user asked for arrives on the next load.
                  final page = await _readMarkup(controller, hosts);
                  if (page != null && isBotChallengePage(page.html)) {
                    sawBotChallenge = true;
                    hasExtracted = false;
                    return;
                  }
                  final extractedText = page == null
                      ? null
                      : await _readText(controller, platform, page.address);

                  timeoutTimer.cancel();

                  if (!completer.isCompleted && !_isDisposed) {
                    if (extractedText != null && extractedText.isNotEmpty) {
                      completer.complete(
                        ExtractionResult(
                          success: true,
                          extractedText: extractedText,
                          metadata: {
                            'platform': platform.toString(),
                            'url': url,
                            'extractedAt': clock.now().toIso8601String(),
                          },
                        ),
                      );
                    } else {
                      completer.complete(
                        ExtractionResult(
                          success: false,
                          error: 'No text could be extracted from the page',
                          metadata: const {'reason': 'no_content'},
                        ),
                      );
                    }
                  }

                  await Future.delayed(const Duration(milliseconds: 1000));
                  _safeCleanup();
                } catch (e) {
                  timeoutTimer.cancel();

                  if (!completer.isCompleted) {
                    completer.complete(
                      ExtractionResult(
                        success: false,
                        error: 'Text extraction error: ${e.toString()}',
                        metadata: const {'reason': 'parse_failed'},
                      ),
                    );
                  }

                  await Future.delayed(const Duration(milliseconds: 500));
                  _safeCleanup();
                }
              }
            });
          }
        },
        shouldOverrideUrlLoading: (controller, navigationAction) async {
          final uri = navigationAction.request.url;

          if (uri != null) {
            final urlString = uri.toString();

            // Block app store links
            if (urlString.contains('apps.apple.com') ||
                urlString.contains('play.google.com')) {
              return NavigationActionPolicy.CANCEL;
            }
          }

          return _judge(navigationAction, hosts);
        },
        onLoadStop: (controller, url) async {
          if (_isDisposed) return;

          if (url != null && url.toString().startsWith('instagram://')) {
            return;
          }
        },
        onReceivedError: (controller, request, error) {
          if (_isDisposed || completer.isCompleted) return;

          timeoutTimer.cancel();

          if (!completer.isCompleted) {
            completer.complete(
              ExtractionResult(
                success: false,
                error: 'Could not load page: ${error.description}',
                metadata: const {'reason': 'network'},
              ),
            );
          }

          Future.delayed(const Duration(milliseconds: 500), () {
            _safeCleanup();
          });
        },
        onConsoleMessage: (controller, consoleMessage) {},
      );

      // Start WebView
      await _headlessWebView?.run();
    } catch (e) {
      timeoutTimer.cancel();

      if (!completer.isCompleted) {
        completer.complete(
          ExtractionResult(
            success: false,
            error: 'Technical error: ${e.toString()}',
            metadata: const {'reason': 'parse_failed'},
          ),
        );
      }

      await Future.delayed(const Duration(milliseconds: 500));
      _safeCleanup();
    }

    return completer.future;
  }

  /// Extract text based on platform using specialized extractors
  Future<String?> _extractTextForPlatform(
    InAppWebViewController controller,
    pd.SourcePlatform platform,
  ) async {
    if (_isDisposed) return null;

    switch (platform) {
      case pd.SourcePlatform.instagram:
        return _instagramExtractor.extract(controller);
      case pd.SourcePlatform.facebook:
        return _socialPlatformExtractor.extractFacebook(controller);
      case pd.SourcePlatform.tiktok:
        return _socialPlatformExtractor.extractTikTok(controller);
      case pd.SourcePlatform.recipesite:
        return _recipeSiteExtractor.extract(controller);
      default:
        return _socialPlatformExtractor.extractGeneric(controller);
    }
  }

  /// Platform-specific selectors
  static final Map<pd.SourcePlatform, List<String>> _platformSelectors = {
    pd.SourcePlatform.facebook: [
      'div[data-ad-preview="message"]',
      'div[role="article"] span[dir="auto"]',
      'div[data-testid="post_message"]',
      'meta[property="og:description"]',
    ],
    pd.SourcePlatform.tiktok: [
      'h1[data-e2e="browse-video-desc"]',
      'span[data-e2e="video-desc"]',
      'meta[property="og:description"]',
    ],
    pd.SourcePlatform.recipesite: [
      // Only page content: JSON-LD and microdata are read by the
      // extractor's own scripts before these are tried.
      '.recipe-content, .recipe-details, .recipe-instructions',
      '.recipe-ingredients, .ingredients-list',
      '.recipe-method, .method-list',
      'article.recipe, section.recipe',
      '.entry-content',

      // ICA-specific selectors
      '.recipe-description, .recipe-intro',
      '.ingredient-list li, .ingredients li',
      '.instruction-list li, .instructions li',

      // Generic content areas
      'main, article, [role="main"]',
      '.content, .main-content',
    ],
  };

  /// User agent to mimic desktop browser
  String _getUserAgent(pd.SourcePlatform platform) {
    return HttpConstants.desktopUserAgent;
  }

  /// Safe cleanup of WebView, tracked via [_pendingCleanup] so
  /// subsequent extractions can await completion before reusing.
  void _safeCleanup() {
    if (!_isDisposed) {
      _isDisposed = true;
      final cleanupCompleter = Completer<void>();
      _pendingCleanup = cleanupCompleter;

      if (_headlessWebView != null) {
        try {
          _headlessWebView?.webViewController?.stopLoading();
        } catch (e) {
          // Ignore stop loading errors
        }

        Future.delayed(const Duration(milliseconds: 500), () {
          try {
            _headlessWebView?.dispose();
            _headlessWebView = null;
          } catch (e) {
            // Ignore dispose errors
          }
          _releaseWebData?.call();
          cleanupCompleter.complete();
        });
      } else {
        _releaseWebData?.call();
        cleanupCompleter.complete();
      }
    }
  }

  /// Whether the import may stand at [url], as `HttpContentFetcher` judges
  /// each address: a public host, and never YouTube, whose terms forbid
  /// reading its pages.
  static Future<bool> _mayVisit(Uri url, PublicHosts hosts) async =>
      !YouTubeLink.isYouTube('$url') && await hosts.allows(url);

  /// Whether the page may take the step it asks for. An app link is stopped
  /// because it would end the load.
  static Future<NavigationActionPolicy> _judge(
    NavigationAction action,
    PublicHosts hosts,
  ) async {
    final url = action.request.url;
    // An error here would be read as a yes by the browser.
    try {
      if (url == null || !url.hasScheme || isAppLink(url)) {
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
  static Future<({Uri address, String html})?> _readMarkup(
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
  static Future<String> _laterMarkup(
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

  static bool _sameSite(Uri a, Uri b) =>
      a.scheme == b.scheme && a.host == b.host && a.port == b.port;

  /// The text of the page whose markup was read at [address], null when the
  /// browser has moved to another site meanwhile.
  Future<String?> _readText(
    InAppWebViewController controller,
    pd.SourcePlatform platform,
    Uri address,
  ) async {
    final text = await _extractTextForPlatform(controller, platform);
    final now = await PageMarkup.addressOf(controller);
    return now != null && _sameSite(now, address) ? text : null;
  }

  /// Fetches a page's HTML via headless browser, and reads its text from the
  /// same load.
  /// Use when simple HTTP fails (bot protection, JS-rendered pages).
  Future<WebPage?> fetchPage(String url, pd.SourcePlatform platform) async {
    String? text;
    final html = await _loadHtml(
      url,
      userAgent: _getUserAgent(platform),
      read: (controller, address) async {
        try {
          text = await _readText(controller, platform, address);
        } catch (e) {
          AppLogger.debug('WebScraper: text extraction failed: $e');
        }
      },
    );
    return html == null ? null : (html: html, text: text);
  }

  /// The page of an Instagram post, handed out once [isLoaded] says that what
  /// is wanted is there, or as it stands when the time is up.
  ///
  /// With a phone's user agent: that is the page the text was found in.
  Future<String?> fetchInstagramPage(
    String url, {
    required bool Function(String html) isLoaded,
  }) => _loadHtml(
    url,
    userAgent: HttpConstants.mobileUserAgent,
    isLoaded: isLoaded,
  );

  Future<String?> _loadHtml(
    String url, {
    required String userAgent,
    bool Function(String html)? isLoaded,
    Future<void> Function(InAppWebViewController controller, Uri address)? read,
  }) async {
    if (_isDisposed || ImportCancel.requested) return null;

    // Clean up any previous WebView
    if (_headlessWebView != null) {
      try {
        _headlessWebView?.dispose();
      } catch (e) {
        AppLogger.debug('WebView dispose: $e');
      }
      _headlessWebView = null;
    }
    _releaseWebData?.call();
    _releaseWebData = WebPageData.hold();

    final hosts = PublicHosts(dnsLookup: _dnsLookup);
    final completer = Completer<String?>();
    bool hasCompleted = false;
    bool isReading = false;
    // Handed out when the wait ends, so the caller can tell a robot check, or
    // a page without what was wanted, from a page that never loaded.
    String? latestHtml;

    final timeoutTimer = Timer(_extractionTimeout, () {
      if (!hasCompleted && !_isDisposed) {
        hasCompleted = true;
        completer.complete(latestHtml);
        Future.delayed(const Duration(milliseconds: 500), () {
          _safeCleanup();
        });
      }
    });

    // A cancelled import ends the load where it stands.
    unawaited(
      ImportCancel.current?.whenCancelled.then((_) {
        if (hasCompleted) return;
        hasCompleted = true;
        timeoutTimer.cancel();
        completer.complete(null);
        _safeCleanup();
      }),
    );

    try {
      _headlessWebView = HeadlessInAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(url)),
        initialSettings: InAppWebViewSettings(
          userAgent: userAgent,
          javaScriptEnabled: true,
          useShouldOverrideUrlLoading: true,
          domStorageEnabled: true,
          databaseEnabled: false,
          clearCache: true,
        ),
        shouldOverrideUrlLoading: (_, action) => _judge(action, hosts),
        onProgressChanged: (controller, progress) async {
          if (progress != 100 || isReading) return;
          isReading = true;
          while (!hasCompleted && !_isDisposed) {
            // Wait briefly for JS to finish rendering
            await Future<void>.delayed(const Duration(milliseconds: 500));
            if (hasCompleted || _isDisposed) return;

            ({Uri address, String html})? page;
            try {
              page = await _readMarkup(controller, hosts);
            } catch (e) {
              page = null;
            }
            final html = page?.html;
            if (hasCompleted || _isDisposed) return;
            if (html != null && isBotChallengePage(html)) {
              latestHtml = html;
              // The page itself arrives on the next load.
              isReading = false;
              return;
            }
            if (isLoaded != null && (html == null || !isLoaded(html))) {
              latestHtml = html ?? latestHtml;
              continue;
            }
            if (read != null && page != null) {
              // What the time limit hands out if reading the text hangs.
              latestHtml = html;
              await read(controller, page.address);
              if (hasCompleted || _isDisposed) return;
              latestHtml = await _laterMarkup(controller, hosts, page);
              if (hasCompleted || _isDisposed) return;
            }
            hasCompleted = true;
            timeoutTimer.cancel();
            completer.complete(
              read != null && page != null ? latestHtml : html,
            );

            await Future<void>.delayed(const Duration(milliseconds: 500));
            _safeCleanup();
          }
        },
        onReceivedError: (controller, request, error) {
          if (hasCompleted || _isDisposed) return;
          // A picture that fails does not take the page's text with it.
          if (request.isForMainFrame == false) return;
          hasCompleted = true;
          timeoutTimer.cancel();
          completer.complete(null);
          Future.delayed(const Duration(milliseconds: 500), () {
            _safeCleanup();
          });
        },
      );

      await _headlessWebView?.run();
    } catch (e) {
      timeoutTimer.cancel();
      if (!hasCompleted) {
        hasCompleted = true;
        completer.complete(null);
      }
      _safeCleanup();
    }

    return completer.future;
  }

  /// Whether [url] opens an app instead of a page.
  @visibleForTesting
  static bool isAppLink(Uri? url) =>
      url != null &&
      url.scheme.isNotEmpty &&
      !const {'http', 'https', 'about', 'data', 'blob'}.contains(url.scheme);

  /// Dispose method to clean up resources
  void dispose() {
    _safeCleanup();
  }
}
