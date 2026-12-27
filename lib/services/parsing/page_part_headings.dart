import 'package:html/dom.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/line_role.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/parsing/heading_food.dart';
import 'package:butlery/services/parsing/page_lines.dart';

/// Writes "Kryddmix" as "Kryddmix:" where the page has it as a heading right
/// over a row, so the text read afterwards still knows it heads a part of the
/// list. Returns how many were marked.
///
/// A heading that names food no row under it holds is left alone: it would
/// leave the rows, and tagging reads only those.
int markPartHeadings(Document document) {
  var marked = tidyHeadings(document);
  var begun = false;
  for (final block in document.querySelectorAll(
    'h1, h2, h3, h4, h5, h6, p, li, tr',
  )) {
    final text = collapsed(block.text);
    if (!block.localName!.startsWith('h')) {
      begun = begun || PageTextRows.opensWithAmountOfFood(text);
      continue;
    }
    if (!begun || text.isEmpty || text.length > 40 || text.endsWith(':')) {
      continue;
    }
    if (LineRoles.of('$text:').kind != LineRoleKind.heading) continue;
    final rows = _rowsUnder(block);
    if (rows.isEmpty || !PageTextRows.opensWithAmountOfFood(rows.first)) {
      continue;
    }
    if (PageTextRows.namesFood(text) &&
        !headingFoodIsInRows(text, rows, known: null)) {
      continue;
    }
    block.append(Text(':'));
    marked++;
  }
  return marked;
}

/// Makes the headings say what stands below them, and returns how many
/// changed.
int tidyHeadings(Document document) =>
    _plainHeadings(document) +
    _removeEquipment(document) +
    _markBoldParts(document);

/// Writes "Kall sås" as "Kall sås:" where the page has it in bold on a line of
/// its own both over rows and over steps.
///
/// Food in it that the rows under it do not hold leaves it as it is: tagging
/// reads the rows.
int _markBoldParts(Document document) {
  final body = document.body;
  if (body == null) return 0;
  final lines = pageLines(body).toList();
  final bold = <String, List<Element>>{};
  for (final element in document.querySelectorAll('strong, b')) {
    final text = collapsed(element.text);
    if (text.isEmpty) continue;
    if (element.querySelector('strong, b') == null) {
      bold.putIfAbsent(text, () => []).add(element);
    }
  }
  var marked = 0;
  for (final MapEntry(key: text, value: elements) in bold.entries) {
    final at = [
      for (final (i, line) in lines.indexed)
        if (line == text) i,
    ];
    if (text.endsWith(':') || at.length != 2 || elements.length != 2) continue;
    final rows = lines
        .skip(at.first + 1)
        .takeWhile((line) => !bold.containsKey(line))
        .toList();
    if (rows.isEmpty ||
        !PageTextRows.opensWithAmountOfFood(rows.first) ||
        !_saysHow((lines.elementAtOrNull(at.last + 1)).orEmpty()) ||
        LineRoles.of('$text:').kind != LineRoleKind.heading ||
        PageTextRows.namesFood(text) &&
            !headingFoodIsInRows(text, rows, known: null) &&
            !headingNamesOnlyItsRows(text, rows, known: null)) {
      continue;
    }
    for (final element in elements) {
      element.text = '$text:';
      element.append(Element.tag('br'));
      marked++;
    }
  }
  return marked;
}

bool _saysHow(String line) =>
    line.endsWith('.') || IngredientRowJudge.opensOnVerb(line);

/// Readies a post that is read as bare text, where headings no longer show.
void tidyPost(Document document) {
  tidyHeadings(document);
  _rowsWithoutSentences(document);
  _removeStory(document);
}

/// Writes "Valfri fisk. Jag valde torsk här." as "Valfri fisk (Jag valde torsk
/// här)" in a list right under the ingredients heading. Read as text the
/// sentence would be a step, and those are not read for allergens.
void _rowsWithoutSentences(Document document) {
  for (final heading in document.querySelectorAll('h2, h3, h4, h5, h6')) {
    final list = heading.nextElementSibling;
    if (!const {'ul', 'ol'}.contains(list?.localName) ||
        !RecipeSectionDetector.isIngredientHeader(
          collapsed(heading.text).toLowerCase(),
        )) {
      continue;
    }
    for (final row in list!.querySelectorAll('li')) {
      final text = collapsed(row.text);
      if (text.length > 200 || row.querySelector('ul, ol') != null) continue;
      final said = _rowAndRemark.firstMatch(text);
      // "2 msk. Sojasås": what stands before the full stop is no food.
      if (said == null || _amountOnly.hasMatch(said[1]!)) continue;
      final remark = said[2].orEmpty();
      row.text = remark.isEmpty ? said[1] : '${said[1]} ($remark)';
    }
  }
}

/// Removes the paragraphs over the ingredients heading of a post that has a
/// method heading below it: read as text they would be steps. One with a number
/// in it can state the servings or a row, and stays.
void _removeStory(Document document) {
  final blocks = document.querySelectorAll('h2, h3, h4, h5, h6, p');
  bool heads(Element e, bool Function(String) says) =>
      e.localName != 'p' && says(collapsed(e.text).toLowerCase());
  final list = blocks.indexWhere(
    (e) => heads(e, RecipeSectionDetector.isIngredientHeader),
  );
  final method = blocks.indexWhere(
    (e) => heads(e, HeadingWordLists.instructionBlockMarkers.contains),
  );
  if (list < 0 || method < list) return;
  for (final story in blocks.take(list)) {
    final text = collapsed(story.text);
    if (story.localName == 'p' &&
        text.length > 80 &&
        // "Till servering: ..." is a label with what it names.
        !text.contains(RegExp(r'[\d½¼¾⅓⅔]|^[^.]{0,40}:'))) {
      story.remove();
    }
  }
}

/// "Gör så här (går att förbereda)" and "Ingredienser – Ugnsbakad fisk" say
/// what is below them before the parenthesis or the dash. A number after it can
/// be the servings, and stays.
int _plainHeadings(Document document) {
  var changed = 0;
  final page = collapsed(
    (document.querySelector('title')?.text).orEmpty(),
  ).toLowerCase();
  for (final heading in document.querySelectorAll('h2, h3, h4, h5, h6')) {
    final text = collapsed(heading.text);
    final said = _saidMore.firstMatch(text);
    if (said == null || said[2]!.contains(RegExp(r'\d'))) continue;
    // "Ingredienser – plus jordnötter" names food that no row may hold, unless
    // it is the dish.
    final more = said[2]!.replaceFirst(RegExp(r'^[\s–—-]+'), '');
    if (PageTextRows.namesFood(more) && !page.contains(more.toLowerCase())) {
      continue;
    }
    final plain = said[1]!.trim();
    if (!HeadingWordLists.instructionBlockMarkers.contains(
          plain.toLowerCase(),
        ) &&
        !RecipeSectionDetector.isIngredientHeader(plain.toLowerCase())) {
      continue;
    }
    heading.text = plain;
    changed++;
  }
  return changed;
}

/// Not "ca. 2 dl": a sentence begins with a capital.
final _rowAndRemark = RegExp(
  r'^(.*?\p{L}{3,})[.!](?:\s+(\p{Lu}[^()]*?))?[.!]?$',
  unicode: true,
);

final _amountOnly = RegExp(
  r'\d|[½¼¾⅓⅔]|(?:^|\s)(?:msk|tsk|krm|burk|förp|pkt|paket|port|klyft|gram|liter|'
  r'styck|knippe|påse|näve|nypa|tesked|matsked)$',
  caseSensitive: false,
);

final _saidMore = RegExp(r'^([^(–—-]+?)\s*((?:\(|\s[–—-]\s).+)$');

/// A list of tools under its own heading. Food in it says it is no such list.
int _removeEquipment(Document document) {
  var removed = 0;
  for (final heading in document.querySelectorAll('h2, h3, h4, h5, h6')) {
    if (!_equipment.hasMatch(collapsed(heading.text))) continue;
    final tools = siblingsUnder(heading);
    if (tools.any((e) => pageLines(e).any(_isFood))) continue;
    for (final element in [heading, ...tools]) {
      element.remove();
    }
    removed++;
  }
  return removed;
}

bool _isFood(String line) =>
    PageTextRows.opensWithAmountOfFood(line) || PageTextRows.namesFood(line);

final _equipment = RegExp(
  r'^(?:utrustning|redskap|köksredskap)\s*:?$',
  caseSensitive: false,
);

/// What stands beside [heading], up to the next heading.
List<String> _rowsUnder(Element heading) {
  final rows = <String>[];
  for (final next in siblingsUnder(heading)) {
    final items = next.querySelectorAll('li, tr');
    rows.addAll(
      [
        for (final row in items.isEmpty ? [next] : items) collapsed(row.text),
      ].where((row) => row.isNotEmpty),
    );
  }
  return rows;
}

/// The boxes beside [heading], up to the next heading.
List<Element> siblingsUnder(Element heading) {
  final under = <Element>[];
  for (
    var next = heading.nextElementSibling;
    next != null && !_heading.hasMatch(next.localName.orEmpty());
    next = next.nextElementSibling
  ) {
    under.add(next);
  }
  return under;
}

final _heading = RegExp(r'^h[1-6]$');
