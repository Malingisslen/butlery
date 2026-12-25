/// BUT-2484: "Sök recept på nätet" as the user meets it, over a browser the
/// test drives.
library;

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/extraction/web_page_data.dart';
import 'package:butlery/viewmodels/recipe_web_search_viewmodel.dart';
import 'package:butlery/views/recipe_web_search_view.dart';
import 'package:butlery/widgets/recipe/original_web_page.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';

import '../infrastructure/helpers/widget_test_app.dart';
import '../test_support/fake_headless_webview.dart';

const _field = ValueKey('web-search-field');
const _card = ValueKey('web-search-found');
const _fetch = ValueKey('btn-web-search-fetch');
const _engine = 'https://duckduckgo.com/?q=lax+recept';
const _lax = 'https://www.matbloggen.se/lax';
const _dill = 'https://www.matbloggen.se/dill';

void main() {
  late FakeWebViewPlatform browser;
  late String title;
  FoundRecipePage? chosen;
  late bool closed;

  setUp(() {
    final before = InAppWebViewPlatform.instance;
    InAppWebViewPlatform.instance = browser = FakeWebViewPlatform()
      ..pages = ['<html>lax</html>'];
    title = 'Laxpudding';
    chosen = null;
    closed = false;
    addTearDown(() {
      WebPageData.reset();
      if (before != null) InAppWebViewPlatform.instance = before;
    });
  });

  Future<void> open(WidgetTester tester) async {
    // Here and not in setUp, which runs in another zone.
    WebPageData.reset();
    WebPageData.clearOverride = () async {};
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              chosen = await Navigator.of(context).push<FoundRecipePage>(
                MaterialPageRoute(
                  builder: (_) => RecipeWebSearchView(
                    viewModel: RecipeWebSearchViewModel(
                      readRecipe: (_) async => (title: title, ingredients: 5),
                    ),
                  ),
                ),
              );
              closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// The browser loads for ever in a test, so nothing here settles.
  Future<void> frames(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<FakePageView> search(WidgetTester tester, String words) async {
    await tester.enterText(find.byType(TextField), words);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await frames(tester);
    return browser.shown.last..create();
  }

  /// The page at [url] comes onto the screen and finishes loading.
  Future<void> arrive(
    WidgetTester tester,
    FakePageView page,
    String url,
  ) async {
    page
      ..start(url)
      ..visit(url)
      ..commit()
      ..stop();
    await frames(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  Future<void> systemBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await frames(tester);
  }

  testWidgets('starts by saying how it works, with the field focused and no '
      'page', (tester) async {
    await open(tester);

    expect(find.textContaining('DuckDuckGo'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    expect(browser.shown, isEmpty);
    await close(tester);
  });

  testWidgets('a search opens the engine, and the field stays in the bar', (
    tester,
  ) async {
    await open(tester);

    final page = await search(tester, 'lax');
    await arrive(tester, page, _engine);

    final opened = page.params.initialUrlRequest!.url!.uriValue;
    expect(opened.host, 'duckduckgo.com');
    expect(opened.queryParameters['q'], 'lax recept');
    expect(find.textContaining('DuckDuckGo'), findsNothing);
    expect(find.byKey(_field), findsOneWidget);
    expect(find.byKey(_card), findsNothing);
    await close(tester);
  });

  testWidgets('on a site the bar names it, and the card offers the recipe '
      'until another page opens', (tester) async {
    await open(tester);
    final page = await search(tester, 'lax');

    page
      ..start(_lax)
      ..visit(_lax)
      ..commit();
    await frames(tester);
    expect(find.text('matbloggen.se'), findsOneWidget);
    expect(find.byType(ButlerySearchBox), findsNothing);
    expect(find.byKey(_card), findsNothing, reason: 'not read yet');

    page.stop();
    await frames(tester);
    expect(find.text('Laxpudding'), findsOneWidget);
    expect(find.text('5 ingredienser'), findsOneWidget);
    expect(find.byKey(_fetch), findsOneWidget);

    page.start(_dill);
    await frames(tester);
    expect(find.byKey(_card), findsNothing);
    await close(tester);
  });

  testWidgets('Hämta closes the view with the page that was read', (
    tester,
  ) async {
    await open(tester);
    final page = await search(tester, 'lax');
    await arrive(tester, page, _lax);
    browser.history = 3;

    await tester.tap(find.byKey(_fetch));
    await frames(tester);

    expect(closed, isTrue);
    expect(chosen!.url, _lax);
    expect(chosen!.html, '<html>lax</html>');
    expect(browser.stepsBack, 0);
    await close(tester);
  });

  testWidgets('a page that does not come offers another try', (tester) async {
    await open(tester);
    final page = await search(tester, 'lax');

    page.failWith(WebResourceErrorType.HOST_LOOKUP);
    await frames(tester);
    expect(find.textContaining('Sidan kunde inte visas'), findsOneWidget);
    final asked = browser.shown.length;

    await tester.tap(find.text('Försök igen'));
    await frames(tester);

    expect(find.textContaining('Sidan kunde inte visas'), findsNothing);
    expect(browser.shown.length, greaterThan(asked));
    expect(
      browser.shown.last.params.initialUrlRequest!.url!.host,
      'duckduckgo.com',
    );
    await close(tester);
  });

  testWidgets('system back steps back in the page, and leaves when there is '
      'no earlier page', (tester) async {
    await open(tester);
    final page = await search(tester, 'lax');
    await arrive(tester, page, _lax);
    browser.history = 1;

    await systemBack(tester);
    expect(browser.stepsBack, 1);
    expect(closed, isFalse);

    await systemBack(tester);
    expect(closed, isTrue);
    expect(chosen, isNull);
    await close(tester);
  });

  testWidgets('two quick presses on back leave only the search', (
    tester,
  ) async {
    await open(tester);
    await arrive(tester, await search(tester, 'lax'), _engine);

    await Future.wait([
      tester.binding.handlePopRoute(),
      tester.binding.handlePopRoute(),
    ]);
    await tester.pumpAndSettle();

    expect(find.text('open'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a second search gets its own browser, and back steps in that '
      'one', (tester) async {
    await open(tester);
    final first = await search(tester, 'lax');
    await arrive(tester, first, _engine);
    final second = await search(tester, 'sill');
    expect(
      second.params.initialUrlRequest!.url!.uriValue.queryParameters['q'],
      'sill recept',
    );
    browser.history = 1;

    await systemBack(tester);

    expect(browser.stepsBack, 1);
    expect(closed, isFalse);
    await close(tester);
  });

  testWidgets('a link to a site that is not shown here is named, and the page '
      'stays', (tester) async {
    await open(tester);
    final page = await search(tester, 'lax');
    await arrive(tester, page, _lax);

    await page.navigate('https://www.youtube.com/watch?v=x');
    await frames(tester);

    expect(find.text('youtube.com går inte att visa här.'), findsOneWidget);
    expect(find.text('matbloggen.se'), findsOneWidget);
    expect(find.byKey(_card), findsOneWidget);
    await close(tester);
  });

  testWidgets('the card never covers the page, where cookie buttons are', (
    tester,
  ) async {
    await open(tester);
    final page = await search(tester, 'lax');
    final before = tester.state(find.byType(OriginalWebPage));
    await arrive(tester, page, _lax);
    await tester.pump(const Duration(seconds: 1));
    await frames(tester);

    final card = tester.getRect(find.byKey(_card));
    final shown = tester.getRect(find.byType(OriginalWebPage));
    expect(shown.bottom, lessThanOrEqualTo(card.top));
    expect(tester.state(find.byType(OriginalWebPage)), same(before));
    await close(tester);
  });

  testWidgets('a long recipe title fits a narrow phone at double text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    title =
        'Mormors ugnsbakade laxpudding med brynt smör, rårörda lingon och '
        'mycket färsk dill';
    await open(tester);
    final page = await search(tester, 'lax');
    await arrive(tester, page, _lax);

    final card = tester.getRect(find.byKey(_card));
    expect(card.left, greaterThanOrEqualTo(0));
    expect(card.right, lessThanOrEqualTo(320));
    expect(card.bottom, lessThanOrEqualTo(640));
    expect(tester.getRect(find.byKey(_fetch)).right, lessThanOrEqualTo(320));
    expect(tester.takeException(), isNull);
    await close(tester);
  });
}
