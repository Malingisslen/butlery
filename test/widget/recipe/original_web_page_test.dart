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
      expect(hosts, isEmpty, reason: 'still on its way');
      page.params.onPageCommitVisible!(
        page.controller,
        WebUri('https://annan.se/x'),
      );
      await tester.pump();
      expect(find.byType(StateWidget), findsNothing);
      expect(hosts, ['annan.se']);
      page.answerWith(500);
      expect(failed, 0);
      await close(tester);
    });
  });

  group('the page a caller follows', () {
    const first = 'https://matbloggen.se/lax';
    const second = 'https://matbloggen.se/dill';
    late FakeWebViewPlatform browser;
    late List<String> pages;
    late List<(String, String)> read;
    late List<String> refused;

    setUp(() {
      final before = InAppWebViewPlatform.instance;
      InAppWebViewPlatform.instance = browser = FakeWebViewPlatform()
        ..pages = ['<html/>'];
      pages = [];
      read = [];
      refused = [];
      addTearDown(() {
        WebPageData.reset();
        if (before != null) InAppWebViewPlatform.instance = before;
      });
    });

    Widget web({Key? key, WebPageBack? back}) => createLocalizedTestApp(
      child: OriginalWebPage(
        key: key,
        page: Uri.parse(first),
        back: back,
        onHost: (_) {},
        onFailed: () {},
        onPage: pages.add,
        onRead: (url, html) => read.add((url, html)),
        onRefused: refused.add,
      ),
    );

    Future<FakePageView> open(WidgetTester tester, {WebPageBack? back}) async {
      WebPageData.reset();
      WebPageData.clearOverride = () async {};
      await tester.pumpWidget(web(back: back));
      await tester.pump();
      return browser.shown.last..create();
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    }

    testWidgets('each new address is told once, and a #fragment is no new '
        'page', (tester) async {
      final page = await open(tester);
      page
        ..start(first)
        ..visit(first)
        ..visit('$first#kommentarer')
        ..visit(second);
      expect(pages, [first, second]);
      await close(tester);
    });

    testWidgets('a page is read while it loads and again when it has', (
      tester,
    ) async {
      final page = await open(tester);
      page.start(first);
      expect(read, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      expect(read, [(first, '<html/>')]);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 4));
      expect(read, hasLength(3));
      page.stop();
      await tester.pump();
      expect(read, hasLength(4));
      await close(tester);
    });

    testWidgets('markup still standing while the next page is on its way is '
        'not handed on as that page', (tester) async {
      final page = await open(tester);
      page.start(second);
      browser.pageAddress = first;
      await tester.pump(const Duration(seconds: 1));
      expect(browser.reads, 1);
      expect(read, isEmpty);

      browser.pageAddress = '$second#top';
      page.stop();
      await tester.pump();
      expect(read, [(second, '<html/>')]);
      await close(tester);
    });

    testWidgets('a page that answers with nothing is left at that', (
      tester,
    ) async {
      browser.pages = [''];
      final page = await open(tester);
      page.start(first);
      await tester.pump(const Duration(seconds: 1));
      expect(read, isEmpty);
      // The plugin's own reader would fetch the address past our checks.
      expect(browser.htmlAsked, 0);
      await close(tester);
    });

    testWidgets('markup is not handed on when another page is announced '
        'during the read', (tester) async {
      final page = await open(tester);
      page.start(first);
      browser.onReadHtml = () {
        browser.onReadHtml = null;
        page.visit(second);
        browser.shownUrl = WebUri(first);
      };
      await tester.pump(const Duration(seconds: 1));
      expect(browser.reads, 1);
      expect(read, isEmpty);
      await close(tester);
    });

    testWidgets('a refused link on a shown page tells its site and the page '
        'stays', (tester) async {
      final page = await open(tester);
      page.commit();
      await tester.pump();
      expect(
        await page.navigate('https://www.youtube.com/watch?v=x'),
        NavigationActionPolicy.CANCEL,
      );
      expect(
        await page.navigate(
          'https://www.instagram.com/embed',
          mainFrame: false,
        ),
        NavigationActionPolicy.ALLOW,
      );
      expect(
        await page.navigate('market://details?id=se.annan.app'),
        NavigationActionPolicy.CANCEL,
      );
      expect(refused, ['www.youtube.com']);
      expect(find.byType(InAppWebView), findsOneWidget);
      await close(tester);
    });

    testWidgets('an http link can be followed again after back, but a page '
        'that sends itself there is stopped', (tester) async {
      final back = WebPageBack();
      final page = await open(tester, back: back);
      page.commit();
      const link = 'http://matbloggen.se/lax';
      await page.navigate(link);
      expect(refused, isEmpty);
      browser.history = 1;
      await back();
      await page.navigate(link);
      expect(refused, isEmpty);
      expect(browser.loaded, [first, first]);

      await page.navigate(link);
      expect(refused, ['matbloggen.se']);
      await close(tester);
    });

    testWidgets('back steps in the page, and says so when there is nothing '
        'earlier', (tester) async {
      final back = WebPageBack();
      expect(await back(), isFalse);
      await open(tester, back: back);
      browser.history = 1;
      expect(await back(), isTrue);
      expect(browser.stepsBack, 1);
      expect(await back(), isFalse);
      expect(browser.stepsBack, 1);
      await close(tester);
    });

    testWidgets('back still works when a new browser replaces the old one', (
      tester,
    ) async {
      final back = WebPageBack();
      WebPageData.reset();
      WebPageData.clearOverride = () async {};
      await tester.pumpWidget(web(key: const ValueKey(1), back: back));
      await tester.pump();
      browser.shown.last.create();
      await tester.pumpWidget(web(key: const ValueKey(2), back: back));
      await tester.pump();
      browser.shown.last.create();
      browser.history = 1;
      expect(await back(), isTrue);
      expect(browser.stepsBack, 1);
      await close(tester);
      expect(await back(), isFalse);
    });
  });
}
