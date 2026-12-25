/// Hosts for "Sök recept på nätet" (BUT-2484 del 8): before a search, and a
/// site with a recipe on it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/extraction/web_page_data.dart';
import 'package:butlery/viewmodels/recipe_web_search_viewmodel.dart';
import 'package:butlery/views/recipe_web_search_view.dart';

import '../../../test_support/fake_headless_webview.dart';
import '../state_host.dart';

const _site = 'https://www.matbloggen.se/laxpudding';

/// The view is always opened on top of the import box, so it has a back arrow.
Future<void> _open(WidgetTester tester, Widget view) async {
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  navigator.push(MaterialPageRoute<void>(builder: (_) => view)).ignore();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

final reviewWebSearchHosts = <String, StateHost>{
  'RecipeWebSearchView': StateHost(
    build: (_) async => const Scaffold(),
    reach: (tester, _) => _open(tester, const RecipeWebSearchView()),
  ),
  'RecipeWebSearchFound': StateHost(
    build: (_) async => const Scaffold(),
    reach: (tester, ctx) async {
      final browser = FakeWebViewPlatform();
      InAppWebViewPlatform.instance = browser;
      WebPageData.reset();
      WebPageData.clearOverride = () async {};
      ctx.disposers.add(WebPageData.reset);
      ctx.closing = const Duration(seconds: 1);
      final search = RecipeWebSearchViewModel(
        readRecipe: (_) async => (title: 'Laxpudding', ingredients: 5),
      )..searchFor('laxpudding');
      await _open(tester, RecipeWebSearchView(viewModel: search));
      final page = browser.shown.last;
      browser.shownUrl = WebUri(_site);
      page.params.onUpdateVisitedHistory!(
        page.controller,
        WebUri(_site),
        false,
      );
      page.params.onPageCommitVisible!(page.controller, WebUri(_site));
      await search.pageRead(_site, 'recipe');
      await tester.pump();
    },
  ),
};
