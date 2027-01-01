part of 'web_scraper.dart';

extension _WebPageLoading on WebScraper {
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

    final timeoutTimer = Timer(WebScraper._extractionTimeout, () {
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
}
