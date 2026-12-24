import 'dart:async';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/extraction/web_page_data.dart';
import 'package:butlery/services/recipe/original_page_policy.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/services/import/recipe_web_search.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Builds what shows a web page inside the app; tests give their own.
typedef OriginalPageBuilder =
    Widget Function(
      BuildContext context, {
      required Uri page,
      required ValueChanged<String> onHost,
      required VoidCallback onFailed,
    });

/// Takes the browser one page back, for a view that owns the back button.
class WebPageBack {
  Future<bool> Function()? _step;

  /// False when there is no earlier page.
  Future<bool> call() async => await _step?.call() ?? false;
}

/// The original's own web page, untouched, in a browser that remembers nothing.
class OriginalWebPage extends StatefulWidget {
  const OriginalWebPage({
    required this.page,
    required this.onHost,
    required this.onFailed,
    this.onPage,
    this.onRead,
    this.onRefused,
    this.back,
    this.loadingMessage,
    super.key,
  });

  /// Has passed [OriginalPagePolicy.pageFor].
  final Uri page;

  /// The host of the page now shown. There is no address bar, so the caller
  /// must let the user see it.
  final ValueChanged<String> onHost;

  /// The first page did not come: gone, refused or no network.
  final VoidCallback onFailed;

  /// Another page is on its way in.
  final ValueChanged<String>? onPage;

  /// A page's markup as it stands, asked for a few times while it loads.
  final void Function(String url, String html)? onRead;

  /// The site of a page the user went for that may not be shown here.
  final ValueChanged<String>? onRefused;

  final WebPageBack? back;

  final String? loadingMessage;

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Widget build(
    BuildContext context, {
    required Uri page,
    required ValueChanged<String> onHost,
    required VoidCallback onFailed,
  }) => OriginalWebPage(page: page, onHost: onHost, onFailed: onFailed);

  /// [textZoom] is in percent of the size the page asks for.
  static InAppWebViewSettings settings({required int textZoom}) =>
      InAppWebViewSettings(
        incognito: true,
        cacheEnabled: false,
        thirdPartyCookiesEnabled: false,
        sharedCookiesEnabled: false,
        useShouldOverrideUrlLoading: true,
        javaScriptCanOpenWindowsAutomatically: false,
        supportMultipleWindows: false,
        useOnDownloadStart: false,
        allowFileAccess: false,
        allowContentAccess: false,
        allowFileAccessFromFileURLs: false,
        allowUniversalAccessFromFileURLs: false,
        mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
        geolocationEnabled: false,
        saveFormData: false,
        safeBrowsingEnabled: true,
        isInspectable: false,
        allowsLinkPreview: false,
        // Without this Android tells every site which app the reader uses.
        requestedWithHeaderOriginAllowList: const {},
        mediaPlaybackRequiresUserGesture: true,
        allowsInlineMediaPlayback: true,
        supportZoom: true,
        ignoresViewportScaleLimits: true,
        textZoom: textZoom,
      );

  @override
  State<OriginalWebPage> createState() => _OriginalWebPageState();
}

class _OriginalWebPageState extends State<OriginalWebPage> {
  /// Answers nothing while the markup is still coming in: half a page can
  /// already look like a recipe, with ingredients missing.
  static const _readPage =
      '''
(function () {
  if (document.readyState === 'loading') return null;
  var html = document.documentElement.outerHTML;
  return html.length > ${RecipeWebSearch.maxPageLength}
    ? null
    : [location.href, html];
})()''';

  final _steps = OriginalPageSteps();

  /// What a page left when the app was closed in the middle of it goes before
  /// the next one is opened.
  late final Future<void> _emptied = WebPageData.clear();
  bool _shown = false;
  bool _failed = false;

  InAppWebViewController? _controller;
  String _pageUrl = '';
  final _reads = <Timer>[];

  @override
  void initState() {
    super.initState();
    widget.back?._step = _goBack;
  }

  Future<bool> _goBack() async {
    final controller = _controller;
    if (controller == null || !await controller.canGoBack()) return false;
    _steps.steppedBack();
    await controller.goBack();
    return true;
  }

  void _stopReading() {
    for (final read in _reads) {
      read.cancel();
    }
    _reads.clear();
  }

  /// Also for a page that changes its address without loading anew.
  void _pageIs(WebUri? url) {
    if (!mounted || url == null) return;
    final address = url.uriValue.removeFragment().toString();
    if (address == _pageUrl) return;
    _pageUrl = address;
    widget.onPage?.call(address);
    if (widget.onRead == null) return;
    _stopReading();
    for (final wait in RecipeWebSearch.readAfter) {
      _reads.add(Timer(wait, () => unawaited(_read())));
    }
  }

  Future<void> _read() async {
    final onRead = widget.onRead;
    final controller = _controller;
    final url = _pageUrl;
    if (onRead == null || controller == null || url.isEmpty) return;
    try {
      // Never `getHtml`: when a page answers it with nothing, the plugin
      // fetches the address itself, past every check on where the app may go.
      // The page says its own address, since on iPhone the browser already
      // names the next page while this one still stands.
      final answer = await controller.evaluateJavascript(source: _readPage);
      if (!mounted || _pageUrl != url) return;
      if (answer is! List || answer.length != 2) return;
      final [address, html] = answer;
      if (address is! String || html is! String || html.isEmpty) return;
      if (Uri.tryParse(address)?.removeFragment().toString() != url) return;
      onRead(url, html);
    } catch (_) {
      // Nothing was read; the next try may do better.
    }
  }

  @override
  void dispose() {
    _stopReading();
    // A new page's browser has taken over before the old one is let go.
    if (widget.back?._step == _goBack) widget.back?._step = null;
    WebPageData.clearWhenClosed();
    super.dispose();
  }

  void _markShown() {
    if (mounted && !_shown && !_failed) setState(() => _shown = true);
  }

  void _fail() {
    // A link that fails later leaves the page that is already there.
    if (!mounted || _shown || _failed) return;
    _failed = true;
    widget.onFailed();
  }

  Future<NavigationActionPolicy> _judge(
    InAppWebViewController controller,
    NavigationAction action,
  ) async {
    // An error here would be read as a yes by the browser.
    try {
      final step = _steps.judge(
        action.request.url,
        mainFrame: action.isForMainFrame,
        tappedOnIphone:
            defaultTargetPlatform == TargetPlatform.iOS &&
            action.navigationType == NavigationType.LINK_ACTIVATED,
      );
      switch (step) {
        case PageStepAllowed():
          return NavigationActionPolicy.ALLOW;
        case PageStepReplaced(:final uri):
          unawaited(
            controller
                .loadUrl(urlRequest: URLRequest(url: WebUri.uri(uri)))
                .catchError((Object _) => _fail()),
          );
        case PageStepRefused():
          if (action.isForMainFrame) {
            final url = action.request.url;
            final host = (url?.host).orEmpty();
            // A link to another app has no site to name.
            final site = const {'http', 'https'}.contains(url?.scheme);
            if (_shown && site && host.isNotEmpty) widget.onRefused?.call(host);
            _fail();
          }
      }
    } catch (_) {
      if (action.isForMainFrame) _fail();
    }
    return NavigationActionPolicy.CANCEL;
  }

  void _tellHost(WebUri? url) {
    final host = (url?.host).orEmpty();
    if (mounted && host.isNotEmpty) widget.onHost(host);
  }

  @override
  Widget build(BuildContext context) {
    final textZoom = (MediaQuery.textScalerOf(context).scale(16) / 16 * 100)
        .round();
    return FutureBuilder<void>(
      future: _emptied,
      builder: (context, emptied) => Stack(
        fit: StackFit.expand,
        children: [
          if (emptied.connectionState == ConnectionState.done)
            InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri.uri(widget.page)),
              initialSettings: OriginalWebPage.settings(textZoom: textZoom),
              shouldOverrideUrlLoading: _judge,
              onPermissionRequest: (_, request) async => PermissionResponse(
                resources: request.resources,
                action: PermissionResponseAction.DENY,
              ),
              onGeolocationPermissionsShowPrompt: (_, origin) async =>
                  GeolocationPermissionShowPromptResponse(
                    origin: origin,
                    allow: false,
                    retain: false,
                  ),
              onWebViewCreated: (controller) => _controller = controller,
              onLoadStart: (_, url) => _pageIs(url),
              onUpdateVisitedHistory: (_, url, _) => _pageIs(url),
              // Not before: a page must not stand under the name of the site
              // it is only on its way to.
              onPageCommitVisible: (_, url) {
                _tellHost(url);
                _markShown();
              },
              onLoadStop: (_, _) {
                _markShown();
                unawaited(_read());
              },
              onReceivedHttpError: (_, request, response) {
                final status = response.statusCode ?? 0;
                if (request.isForMainFrame != true) return;
                if (status == 404 || status == 410 || status >= 500) _fail();
              },
              onReceivedError: (_, request, error) {
                if (request.isForMainFrame != true) return;
                // A step the app itself stopped, or the page changed its mind.
                if (error.type == WebResourceErrorType.CANCELLED) return;
                _fail();
              },
            ),
          if (!_shown)
            ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: StateWidget.loading(
                message:
                    widget.loadingMessage ??
                    context.l10n.recipeCompareLoadingPage,
              ),
            ),
        ],
      ),
    );
  }
}
