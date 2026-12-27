import 'package:html/dom.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/parsing/page_lines.dart';

/// The rows the page shows between its ingredients heading and its method
/// heading, for a site whose recipe data leaves them out.
///
/// All of them or none: a list that is nearly read hides an allergen and looks
/// whole. Without rows here the page is read as text instead.
List<String> ingredientRowsFromHtml(Document document) {
  final headings = document.querySelectorAll('h1, h2, h3, h4, h5, h6');
  final at = [
    for (final (i, heading) in headings.indexed)
      if (RecipeSectionDetector.isIngredientHeader(collapsed(heading.text))) i,
  ];
  if (at.length != 1) return const [];
  final next = headings.elementAtOrNull(at.single + 1);
  if (next == null || !HeadingWordLists.isMethodHeading(collapsed(next.text))) {
    return const [];
  }

  final box = _boxBetween(document.body!, headings[at.single], next);
  final table = _amountTable(box);
  if (table.isNotEmpty) return table;
  final lines = pageLines(box).toList();
  if (lines.length > _maxLines) return const [];
  final rows = lines.skipWhile(_besideList.hasMatch).toList();
  final page = PageTextRows.find(rows);
  // A card for something in the list says its name twice.
  final kept = {
    for (final (i, row) in rows.indexed)
      if (!page.contains(i)) _digit.hasMatch(row) ? '$i $row' : row: row,
  }.values.toList();
  final isList =
      kept.isNotEmpty &&
      (PageTextRows.opensWithAmountOfFood(kept.first) ||
          BareFoodRow.matches(kept.first)) &&
      kept.where(PageTextRows.opensWithAmountOfFood).length >= 3 &&
      !kept.any((row) => IngredientRowJudge.judge(row) == RowVerdict.step);
  return isList ? kept : const [];
}

/// The rows of a table with the amount in a cell of its own beside the food
/// ("5", "kyllingfileter"). None when a row stands outside it as well.
List<String> _amountTable(Element box) {
  final rows = [
    for (final row in box.querySelectorAll('tr'))
      [
        for (final cell in row.children)
          if (pageLines(cell).join(' ') case final text when text.isNotEmpty)
            text,
      ],
  ].where((cells) => cells.isNotEmpty).toList();
  final amounts = rows.where(
    (cells) =>
        cells.length == 2 &&
        _opensOnNumber.hasMatch(cells[0]) &&
        !_opensOnNumber.hasMatch(cells[1]),
  );
  if (amounts.length < 3 || amounts.length * 2 < rows.length) return const [];
  final beside = pageLines(box, skip: (e) => e.localName == 'table');
  return beside.any(
        (line) =>
            PageTextRows.opensWithAmountOfFood(line) ||
            BareFoodRow.matches(line),
      )
      ? const []
      : [for (final cells in rows) cells.join(' ')];
}

final _opensOnNumber = RegExp(r'^(?:ca\.?\s*)?[\d½¼¾⅓⅔]');

const _maxLines = 300;

final _digit = RegExp(r'\d');

/// "Under 30 minuter", "4", "portioner".
final _besideList = RegExp(
  r'^(?:(?:under|ca\.?|cirka)\s)?(?:\d{1,3}|(?:\d{1,3}\s)?'
  r'(?:portioner|personer|min(?:uter)?|tim(?:mar|me)?))$',
  caseSensitive: false,
);

Element _boxBetween(Element body, Element from, Element to) {
  final box = body.clone(false);
  final around = {..._boxesOf(from), ..._boxesOf(to)};
  var inside = false;
  var done = false;
  void walk(Node node) {
    for (final child in node.nodes) {
      if (done) return;
      if (identical(child, to)) {
        done = true;
      } else if (identical(child, from)) {
        inside = true;
      } else if (around.contains(child)) {
        walk(child);
      } else if (inside && !_unseen.contains(_tagOf(child))) {
        box.append(child.clone(true));
      }
    }
  }

  walk(body);
  return box;
}

Iterable<Element> _boxesOf(Element element) sync* {
  for (var at = element.parent; at != null; at = at.parent) {
    yield at;
  }
}

String _tagOf(Node node) => node is Element ? node.localName.orEmpty() : '';

const _unseen = {'script', 'style', 'noscript', 'template'};

/// "gresk yoghurt, hvitløk, salt og pepper, vann": the foods by name, where a
/// site writes them as one text without a single amount.
List<String> foodNamesInOneText(Object? own) {
  final text = own is List && own.length == 1 ? own.single : own;
  if (text is! String || text.contains(_amountOrBreak)) return const [];
  final names = [
    for (final name in text.split(','))
      if (name.trim().isNotEmpty) name.trim(),
  ];
  return names.length > 3 ? names : const [];
}

/// The [names] whose words stand together in none of [rows]: a food only the
/// data names is still a row.
Iterable<String> namesNotIn(List<String> rows, List<String> names) {
  Set<String> words(String text) => {
    for (final word in text.toLowerCase().split(_notALetter))
      if (word.isNotEmpty) word,
  };
  final read = [for (final row in rows) words(row)];
  return names.where((name) => !read.any((r) => r.containsAll(words(name))));
}

final _notALetter = RegExp(r'[^\p{L}]+', unicode: true);
final _amountOrBreak = RegExp(r'[\d½¼¾⅓⅔\r\n(]');

/// The servings the page shows alone right over [row], its first ("4
/// portioner"). Anywhere else they may belong to another recipe.
String? servingsOverRow(Document document, String row) {
  final body = document.body;
  if (body == null) return null;
  final lines = pageLines(body).toList();
  final at = lines.indexOf(row);
  return [
    for (var i = at - 1; i >= 0 && i >= at - 4; i--)
      if (_servingsAlone.hasMatch(lines[i])) lines[i],
  ].firstOrNull;
}

final _servingsAlone = RegExp(
  r'^(?:för |[^\d]+ [–-] )?\d{1,2}(?:\s*[-–]\s*\d{1,2})? '
  r'(?:portioner|personer|porsjoner)$',
  caseSensitive: false,
);
