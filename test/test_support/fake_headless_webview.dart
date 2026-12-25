import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for the platform's headless browser, so that `WebScraper` can be
/// driven without a device: the test reports progress and errors, and says
/// what the page holds each time it is read.
class FakeWebViewPlatform extends InAppWebViewPlatform {
  FakeWebViewPlatform({this.unavailable = false});

  /// Creating a browser throws, as on a platform without one.
  final bool unavailable;

  /// The browsers asked for.
  final List<FakeHeadlessWebView> created = [];

  int attempts = 0;

  /// What each read of the page answers; the last one repeats.
  List<String> pages = [''];

  int reads = 0;

  /// Reads through the plugin's own `getHtml`.
  int htmlAsked = 0;

  /// The address the page on screen is at, as the browser answers it.
  WebUri? shownUrl;

  /// The address the page itself gives, when the browser is already naming
  /// the next one.
  String? pageAddress;

  /// The address the page gives once its text has been read.
  String? addressAfterText;

  /// Runs while the markup is being handed over.
  void Function()? onReadHtml;

  /// Earlier pages the browser on screen can step back to.
  int history = 0;

  int stepsBack = 0;

  /// What a script run in the page answers, such as its readable text.
  Object? scriptResult;

  /// Running a script in the page throws.
  bool scriptThrows = false;

  @override
  PlatformHeadlessInAppWebView createPlatformHeadlessInAppWebView(
    PlatformHeadlessInAppWebViewCreationParams params,
  ) {
    attempts++;
    if (unavailable) throw UnimplementedError('no browser');
    shownUrl = params.initialUrlRequest?.url;
    final view = FakeHeadlessWebView(params, this);
    created.add(view);
    return view;
  }

  /// The pages asked for on screen. A rebuild asks again; the last one holds.
  final List<FakePageView> shown = [];

  /// Where the app itself sent a page on screen.
  final List<String> loaded = [];

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) {
    final view = FakePageView(params, this);
    shown.add(view);
    return view;
  }
}

/// A web page on screen, driven by the test.
class FakePageView extends PlatformInAppWebViewWidget {
  FakePageView(super.params, this._platform) : super.implementation();

  final FakeWebViewPlatform _platform;

  late final dynamic controller = params.controllerFromPlatform!(
    _FakeController(_platform),
  );

  Future<NavigationActionPolicy?> navigate(
    String url, {
    bool mainFrame = true,
  }) async => await params.shouldOverrideUrlLoading!(
    controller,
    NavigationAction(
      isForMainFrame: mainFrame,
      request: URLRequest(url: WebUri(url)),
    ),
  );

  /// The browser is made, as the platform does before anything loads.
  void create() => params.onWebViewCreated!(controller);

  /// A new page starts loading.
  void start(String url) {
    _platform.shownUrl = WebUri(url);
    params.onLoadStart!(controller, WebUri(url));
  }

  /// The address changes, with or without a load.
  void visit(String url) {
    _platform.shownUrl = WebUri(url);
    params.onUpdateVisitedHistory!(controller, WebUri(url), false);
  }

  void commit() => params.onPageCommitVisible!(controller, _platform.shownUrl);

  void stop() => params.onLoadStop!(controller, null);

  WebResourceRequest _request(bool mainFrame) => WebResourceRequest(
    url: WebUri('https://example.com/x'),
    isForMainFrame: mainFrame,
  );

  void answerWith(int status, {bool mainFrame = true}) =>
      params.onReceivedHttpError!(
        controller,
        _request(mainFrame),
        WebResourceResponse(statusCode: status),
      );

  void failWith(WebResourceErrorType type, {bool mainFrame = true}) =>
      params.onReceivedError!(
        controller,
        _request(mainFrame),
        WebResourceError(description: 'failed', type: type),
      );

  @override
  Widget build(BuildContext context) => const SizedBox.expand();

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      params.controllerFromPlatform!(controller) as T;

  @override
  void dispose() {}
}

class FakeHeadlessWebView extends PlatformHeadlessInAppWebView {
  FakeHeadlessWebView(super.params, this._platform) : super.implementation();

  final FakeWebViewPlatform _platform;

  late final Object _controller =
      params.controllerFromPlatform!(_FakeController(_platform)) as Object;

  void finishLoading() => params.onProgressChanged!(_controller, 100);

  void failRequest({required bool mainFrame}) => params.onReceivedError!(
    _controller,
    WebResourceRequest(
      url: WebUri('https://example.com/x'),
      isForMainFrame: mainFrame,
    ),
    WebResourceError(
      description: 'failed',
      type: WebResourceErrorType.UNKNOWN,
    ),
  );

  Future<NavigationActionPolicy?> navigate(
    String url, {
    bool mainFrame = true,
  }) async => await params.shouldOverrideUrlLoading!(
    _controller,
    NavigationAction(
      isForMainFrame: mainFrame,
      request: URLRequest(url: WebUri(url)),
    ),
  );

  @override
  Future<void> run() async {}

  bool isDisposed = false;

  @override
  Future<void> dispose() async => isDisposed = true;

  @override
  PlatformInAppWebViewController? get webViewController => null;
}

class _FakeController extends Fake implements PlatformInAppWebViewController {
  _FakeController(this._platform);

  final FakeWebViewPlatform _platform;

  @override
  Future<void> loadUrl({
    required URLRequest urlRequest,
    @Deprecated('Use allowingReadAccessTo instead')
    Uri? iosAllowingReadAccessTo,
    WebUri? allowingReadAccessTo,
  }) async => _platform.loaded.add('${urlRequest.url}');

  @override
  Future<dynamic> evaluateJavascript({
    required String source,
    ContentWorld? contentWorld,
  }) async {
    if (source == 'location.href') {
      return _platform.addressAfterText ??
          _platform.pageAddress ??
          '${_platform.shownUrl}';
    }
    if (source.contains('location.href')) {
      final address = _platform.pageAddress ?? '${_platform.shownUrl}';
      final html = _nextPage();
      return html.isEmpty ? null : [address, html];
    }
    if (_platform.scriptThrows) throw StateError('script failed');
    return _platform.scriptResult;
  }

  @override
  Future<bool> canGoBack() async => _platform.history > 0;

  @override
  Future<void> goBack() async {
    _platform.history--;
    _platform.stepsBack++;
  }

  @override
  Future<String?> getHtml() async {
    _platform.htmlAsked++;
    return _nextPage();
  }

  String _nextPage() {
    final i = _platform.reads++;
    _platform.onReadHtml?.call();
    return _platform.pages[i < _platform.pages.length
        ? i
        : _platform.pages.length - 1];
  }
}
