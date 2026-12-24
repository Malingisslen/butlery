import 'dart:async';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/extraction/web_page_data.dart';
import 'package:butlery/services/recipe/original_page_policy.dart';
import 'package:butlery/widgets/common/state_widget.dart';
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

/// The original's own web page, untouched, in a browser that remembers nothing.
class OriginalWebPage extends StatefulWidget {
  const OriginalWebPage({
    required this.page,
    required this.onHost,
    required this.onFailed,
    super.key,
  });

  /// Has passed [OriginalPagePolicy.pageFor].
  final Uri page;

  /// The host of the page now shown. There is no address bar, so the caller
  /// must let the user see it.
  final ValueChanged<String> onHost;

  /// The first page did not come: gone, refused or no network.
  final VoidCallback onFailed;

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
  final _steps = OriginalPageSteps();

  /// What a page left when the app was closed in the middle of it goes before
  /// the next one is opened.
  late final Future<void> _emptied = WebPageData.clear();
  bool _shown = false;
  bool _failed = false;

  @override
  void dispose() {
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
          if (action.isForMainFrame) _fail();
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
              onUpdateVisitedHistory: (_, url, _) => _tellHost(url),
              onPageCommitVisible: (_, _) => _markShown(),
              onLoadStop: (_, _) => _markShown(),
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
                message: context.l10n.recipeCompareLoadingPage,
              ),
            ),
        ],
      ),
    );
  }
}
