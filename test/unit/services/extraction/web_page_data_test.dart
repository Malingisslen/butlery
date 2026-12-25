import 'dart:async';
import 'dart:io';

import 'package:butlery/services/extraction/web_page_data.dart';
import 'package:butlery/services/extraction/web_scraper.dart';
import 'package:butlery/services/extraction/platform_detector.dart' as pd;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_support/fake_headless_webview.dart';

void main() {
  var cleared = 0;

  setUp(() {
    cleared = 0;
    WebPageData.reset();
    WebPageData.clearOverride = () async => cleared++;
  });
  tearDown(WebPageData.reset);

  test('empties the store when nothing reads', () async {
    await WebPageData.clear();
    expect(cleared, 1);
  });

  test('waits until every import has read its page', () async {
    final first = WebPageData.hold();
    final second = WebPageData.hold();
    await WebPageData.clear();
    first();
    first();
    await pumpEventQueue();
    expect(cleared, 0);
    second();
    await pumpEventQueue();
    expect(cleared, 1);
  });

  test('an import that ends empties nothing unasked', () async {
    WebPageData.hold()();
    await pumpEventQueue();
    expect(cleared, 0);
  });

  test('without a browser on the platform it still completes', () async {
    WebPageData.clearOverride = null;
    TestWidgetsFlutterBinding.ensureInitialized();
    await expectLater(WebPageData.clear(), completes);
  });

  for (final (name, read) in [
    (
      'a page read for its text',
      (WebScraper s) =>
          s.performExtraction('https://a.se/x', pd.SourcePlatform.recipesite),
    ),
    (
      'a page read for its code',
      (WebScraper s) =>
          s.fetchPage('https://a.se/x', pd.SourcePlatform.recipesite),
    ),
  ]) {
    test('$name keeps its cookies until it has been read', () {
      final before = InAppWebViewPlatform.instance;
      final browser = FakeWebViewPlatform();
      InAppWebViewPlatform.instance = browser;
      addTearDown(() {
        if (before != null) InAppWebViewPlatform.instance = before;
      });
      fakeAsync((async) {
        // Again, for this zone.
        WebPageData.reset();
        WebPageData.clearOverride = () async => cleared++;
        unawaited(
          read(
            WebScraper(
              dnsLookup: (_) async => [InternetAddress('93.184.216.34')],
            ),
          ),
        );
        async.flushMicrotasks();
        expect(browser.created, hasLength(1));
        unawaited(WebPageData.clear());
        async.flushMicrotasks();
        expect(cleared, 0);
        browser.created.single.failRequest(mainFrame: true);
        async.elapse(const Duration(minutes: 1));
        expect(cleared, 1);
      });
    });
  }
}
