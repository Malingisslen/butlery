import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/parsers/line_role.dart';
import 'package:butlery/services/import/recipe_web_search.dart';
import 'package:butlery/utils/recipe_html_headings.dart';
import 'package:butlery/utils/recipe_scraper.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' show parse;

/// A page the user found a recipe on, as it stood on the screen.
typedef FoundRecipePage = ({String url, String html, RecipeOnPage recipe});

/// What the card says of the recipe on a page; [title] may be empty.
typedef RecipeOnPage = ({String title, int ingredients});

/// The recipe the import would read out of [html] without AI, or null.
RecipeOnPage? recipeOnPage(String html) {
  final page = parse(html);
  final data = extractRecipeFromDocument(page).data;
  final entries = [
    for (final row in switch (data?['recipeIngredient']) {
      final List<dynamic> rows => rows.map((row) => '$row'),
      final String text => text.split('\n'),
      _ => const <String>[],
    })
      if (decodeHtmlEntities(row).trim() case final text when text.isNotEmpty)
        text,
  ];
  // Some sites list their group headings among the ingredients.
  final headings = entriesShownAsHeadings(page, entries);
  final ingredients = entries.indexed.where((entry) {
    final kind = LineRoles.of(entry.$2).kind;
    return !headings.contains(entry.$1) &&
        kind != LineRoleKind.heading &&
        kind != LineRoleKind.blockMarker;
  }).length;
  if (ingredients == 0) return null;
  final name = data?['name'];
  return (title: name is String ? name.trim() : '', ingredients: ingredients);
}

/// Off the UI thread: a recipe page can be megabytes of markup.
Future<RecipeOnPage?> _readAside(String html) => compute(recipeOnPage, html);

/// "Sök recept på nätet": which page is shown and whether it holds a recipe.
/// Neither the words searched for nor the pages are logged or kept.
class RecipeWebSearchViewModel extends BaseViewModel {
  RecipeWebSearchViewModel({
    Future<RecipeOnPage?> Function(String html)? readRecipe,
  }) : _readRecipe = readRecipe ?? _readAside;

  final Future<RecipeOnPage?> Function(String html) _readRecipe;

  Uri? _start;
  int _search = 0;
  String _host = '';
  String _pageUrl = '';
  bool _failed = false;
  FoundRecipePage? _found;

  /// One page is read at a time, and only the latest of those waiting: a site
  /// that keeps changing its address must not pile up work.
  bool _reading = false;
  ({String url, String html})? _next;

  /// What the browser opens for the current search; null before the first.
  Uri? get start => _start;

  /// Counts the searches, so that each gets a browser of its own.
  int get search => _search;

  /// The site shown, or null while the search engine is.
  String? get site =>
      _host.isEmpty || RecipeWebSearch.isEngine(_host) ? null : _host;

  bool get failed => _failed;

  /// The recipe page now shown, or null when the page holds none.
  FoundRecipePage? get found => _found;

  void searchFor(String typed) {
    final address = RecipeWebSearch.addressFor(typed);
    if (address == null) return;
    _start = address;
    _open();
  }

  void retry() {
    if (_start != null) _open();
  }

  void _open() {
    _search++;
    _host = '';
    _pageUrl = '';
    _failed = false;
    _found = null;
    notifyListeners();
  }

  void showHost(String host) {
    if (host == _host) return;
    _host = host;
    notifyListeners();
  }

  /// Another page is on its way in, so what the last one held no longer counts.
  void pageChanged(String url) {
    _pageUrl = url;
    if (_found == null) return;
    _found = null;
    notifyListeners();
  }

  void pageCouldNotBeShown() {
    _failed = true;
    notifyListeners();
  }

  /// The latest reading counts: a page can fill in its recipe piece by piece.
  Future<void> pageRead(String url, String html) async {
    if (html == _found?.html ||
        url != _pageUrl ||
        html.length > RecipeWebSearch.maxPageLength) {
      return;
    }
    final host = (Uri.tryParse(url)?.host).orEmpty();
    if (host.isEmpty || RecipeWebSearch.isEngine(host)) return;
    if (_reading) {
      _next = (url: url, html: html);
      return;
    }
    _reading = true;
    RecipeOnPage? recipe;
    try {
      recipe = await _readRecipe(html).timeout(const Duration(seconds: 10));
    } catch (_) {
      // A page the reader cannot take in, or never gets through, holds no
      // recipe for us.
      recipe = null;
    }
    _reading = false;
    final next = _next;
    _next = null;
    if (isDisposed) return;
    if (recipe != null && url == _pageUrl) {
      _found = (
        url: RecipeWebSearch.withoutTracking(url),
        html: html,
        recipe: recipe,
      );
      notifyListeners();
    }
    if (next != null) await pageRead(next.url, next.html);
  }
}
