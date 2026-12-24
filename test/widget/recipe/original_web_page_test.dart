import 'package:butlery/services/extraction/web_page_data.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/recipe/original_web_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/fake_headless_webview.dart';

void main() {
  test('the browser remembers nothing, reaches no files and opens nothing by '
      'itself', () {
    final s = OriginalWebPage.settings(textZoom: 130);
    expect(s.incognito, isTrue);
    expect(s.cacheEnabled, isFalse);
    expect(s.thirdPartyCookiesEnabled, isFalse);
    expect(s.sharedCookiesEnabled, isFalse);
    expect(s.saveFormData, isFalse);
    expect(s.useShouldOverrideUrlLoading, isTrue);
    expect(s.javaScriptCanOpenWindowsAutomatically, isFalse);
    expect(s.supportMultipleWindows, isFalse);
    expect(s.useOnDownloadStart, isFalse);
    expect(s.allowFileAccess, isFalse);
    expect(s.allowContentAccess, isFalse);
    expect(s.allowFileAccessFromFileURLs, isFalse);
    expect(s.allowUniversalAccessFromFileURLs, isFalse);
    expect(s.mixedContentMode, MixedContentMode.MIXED_CONTENT_NEVER_ALLOW);
    expect(s.geolocationEnabled, isFalse);
    expect(s.safeBrowsingEnabled, isTrue);
    expect(s.isInspectable, isFalse);
    expect(s.requestedWithHeaderOriginAllowList, isEmpty);
    expect(s.mediaPlaybackRequiresUserGesture, isTrue);
    expect(s.textZoom, 130);
  });

  test('a page is shown inside the app on phones only', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      expect(
        OriginalWebPage.isSupported,
        platform == TargetPlatform.android || platform == TargetPlatform.iOS,
        reason: '$platform',
      );
    }
  });

  group('the page on screen', () {
    late FakeWebViewPlatform browser;
    late int cleared;
    late int failed;
    late List<String> hosts;

    setUp(() {
      final before = InAppWebViewPlatform.instance;
      InAppWebViewPlatform.instance = browser = FakeWebViewPlatform();
      cleared = failed = 0;
      hosts = [];
      addTearDown(() {
        WebPageData.reset();
        if (before != null) InAppWebViewPlatform.instance = before;
      });
    });

    Future<FakePageView> open(WidgetTester tester) async {
      // Here and not in setUp, which runs in another zone.
      WebPageData.reset();
      WebPageData.clearOverride = () async => cleared++;
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: OriginalWebPage(
            page: Uri.parse('https://www.matbloggen.se/kottbullar'),
            onHost: hosts.add,
            onFailed: () => failed++,
          ),
        ),
      );
      await tester.pump();
      return browser.shown.last;
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    }

    testWidgets('what pages left is emptied before it opens and after it '
        'closes', (tester) async {
      await open(tester);
      expect(cleared, 1);
      await close(tester);
      expect(cleared, 2);
    });

    testWidgets('every change of page is judged', (tester) async {
      final page = await open(tester);
      expect(
        await page.navigate('https://www.matbloggen.se/kottbullar'),
        NavigationActionPolicy.ALLOW,
      );
      page.params.onLoadStop!(page.controller, null);
      await tester.pump();
      for (final url in [
        'intent://scan/#Intent;end',
        'file:///etc/hosts',
        'javascript:alert(1)',
        'https://192.168.1.1/',
      ]) {
        expect(
          await page.navigate(url),
          NavigationActionPolicy.CANCEL,
          reason: url,
        );
      }
      expect(failed, 0, reason: 'the page already there stays');
      await close(tester);
    });

    testWidgets('an unsecured link is opened secured instead', (tester) async {
      final page = await open(tester);
      expect(
        await page.navigate('http://www.matbloggen.se/annat'),
        NavigationActionPolicy.CANCEL,
      );
      expect(browser.loaded, ['https://www.matbloggen.se/annat']);
      expect(failed, 0);
      await close(tester);
    });

    testWidgets('a first page that is refused counts as not shown', (
      tester,
    ) async {
      final page = await open(tester);
      await page.navigate('file:///etc/hosts');
      expect(failed, 1);
      await close(tester);
    });

    testWidgets('camera, microphone and place are refused', (tester) async {
      final page = await open(tester);
      final answer = await page.params.onPermissionRequest!(
        page.controller,
        PermissionRequest(
          origin: WebUri('https://www.matbloggen.se'),
          resources: [PermissionResourceType.CAMERA],
        ),
      );
      expect(answer!.action, PermissionResponseAction.DENY);
      final place = await page.params.onGeolocationPermissionsShowPrompt!(
        page.controller,
        'https://www.matbloggen.se',
      );
      expect(place!.allow, isFalse);
      expect(place.retain, isFalse);
      await close(tester);
    });

    testWidgets('only the page itself being gone counts as gone, and once', (
      tester,
    ) async {
      final page = await open(tester);
      page
        ..answerWith(404, mainFrame: false)
        ..answerWith(403)
        ..failWith(WebResourceErrorType.UNKNOWN, mainFrame: false)
        ..failWith(WebResourceErrorType.CANCELLED);
      expect(failed, 0);
      page.answerWith(410);
      expect(failed, 1);
      page.failWith(WebResourceErrorType.HOST_LOOKUP);
      expect(failed, 1);
      await close(tester);
    });

    testWidgets('a page that has come stays when a later one fails, and the '
        'caller learns its site', (tester) async {
      final page = await open(tester);
      expect(find.byType(StateWidget), findsOneWidget);
      page.params.onUpdateVisitedHistory!(
        page.controller,
        WebUri('https://annan.se/x'),
        false,
      );
      page.params.onPageCommitVisible!(page.controller, null);
      await tester.pump();
      expect(find.byType(StateWidget), findsNothing);
      expect(hosts, ['annan.se']);
      page.answerWith(500);
      expect(failed, 0);
      await close(tester);
    });
  });
}
