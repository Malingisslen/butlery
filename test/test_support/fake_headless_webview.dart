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

  Future<NavigationActionPolicy?> navigate(String url) async =>
      await params.shouldOverrideUrlLoading!(
        _controller,
        NavigationAction(
          isForMainFrame: true,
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
    if (_platform.scriptThrows) throw StateError('script failed');
    return _platform.scriptResult;
  }

  @override
  Future<String?> getHtml() async {
    final i = _platform.reads++;
    return _platform.pages[i < _platform.pages.length
        ? i
        : _platform.pages.length - 1];
  }
}
