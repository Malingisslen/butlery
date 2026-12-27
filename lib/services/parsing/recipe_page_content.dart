import 'dart:math';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/parsing/page_box_names.dart';
import 'package:butlery/services/parsing/page_lines.dart';
import 'package:butlery/services/parsing/page_part_headings.dart';
import 'package:butlery/services/parsing/page_teasers.dart';
import 'package:butlery/services/parsing/yield_portions.dart';

/// A page without recipe data, read the way a person does: the article without
/// the menus, comments and other posts around it.
///
/// [html] is null when nothing on the page could be told apart.
typedef RecipePage = ({String? title, String? html});

RecipePage readRecipePage(String source) {
  final document = html_parser.parse(source);
  final heading = _recipeHeading(document);
  final title = heading == null
      ? dishBesideSiteName(document)
      : (_sharedStart(document, heading) ?? headingText(heading)).replaceFirst(
          _label,
          '',
        );
  final cut =
      _removeBelowMethod(document) +
      removeTeasers(document, heading, isRow: _isRow) +
      markPartHeadings(document);
  // The page's name goes along: the first line is read as the dish, and must
  // never be a row ("Jordnötter").
  // A dish that no heading names could stand outside the box.
  final name = document.querySelector('title');
  if (name != null && heading != null) {
    if (_postBody(document) case final body?) {
      _removeSurroundings(body, heading);
      return (title: title, html: '${name.outerHtml}${body.outerHtml}');
    }
  }
  final removed =
      cut +
      _removeAbove(heading) +
      _removeOtherPosts(heading) +
      _removeSurroundings(document.documentElement!, heading);
  return (title: title, html: removed == 0 ? null : document.outerHtml);
}

/// "Veckans recept: Linsgryta" is a column's name before the dish.
final _label = RegExp(
  r'^(?:(?:veckans|dagens|månadens)\s+)?recept\s*[:–—-]\s*',
  caseSensitive: false,
);

/// The heading that is also in the page's own name, so neither a menu's
/// heading nor the site's name becomes the recipe's title.
Element? _recipeHeading(Document document) {
  final name = collapsed(
    (document.querySelector('title')?.text).orEmpty(),
  ).toLowerCase();
  if (name.isEmpty) return null;

  Element? best;
  var length = 0;
  for (final heading in document.querySelectorAll('h1, h2, h3')) {
    final text = headingText(heading).toLowerCase();
    if (text.length > max(length, 2) &&
        name.startsWith(text) &&
        !_letter.hasMatch(name.substring(text.length)) &&
        !_leadsHome(heading)) {
      best = heading;
      length = text.length;
    }
  }
  // Themes hide a heading for screen readers, with the site's name in it.
  if (best != null && best.localName != 'h1' && length == name.length) {
    final shown = document.querySelectorAll('h1').where((h1) {
      final text = headingText(h1).toLowerCase();
      return text.length > 2 &&
          name.startsWith(text) &&
          _siteAfter.hasMatch(name.substring(text.length)) &&
          !_leadsHome(h1);
    }).firstOrNull;
    if (shown != null) return shown;
  }
  if (best != null) return best;

  for (final heading in document.querySelectorAll('h1, h2, h3')) {
    if (_sharedStart(document, heading) != null && !_leadsHome(heading)) {
      return heading;
    }
  }

  // "Matbloggen: Linsgryta" ends on the dish, but "Så lagar du linsgryta -
  // Matbloggen" on the site. The dish is the heading right over the recipe.
  // A blog's theme says which one that is.
  for (final heading in [
    ...document.querySelectorAll('.post-title, .entry-title'),
    ?_headingOverFirstAmount(document),
  ]) {
    final text = headingText(heading).toLowerCase();
    final at = name.length - text.length;
    if (text.length > 2 &&
        name.endsWith(text) &&
        (at == 0 || !_letter.hasMatch(name.substring(at - 1))) &&
        !_leadsHome(heading)) {
      return heading;
    }
  }
  return null;
}

final _letter = RegExp(r'^\p{L}', unicode: true);
final _siteAfter = RegExp(r'^\s*[–—|-]\s');

/// "Linsgryta – så gör du den bäst" in a page named "Linsgryta – så lyckas du":
/// the dish is what both say before the dash. A heading that stands whole in
/// the name says its own dish ("Kyckling – thailändsk stil").
String? _sharedStart(Document document, Element heading) {
  final name = collapsed((document.querySelector('title')?.text).orEmpty());
  final text = headingText(heading);
  final start = text.split(_dash).first;
  return start.length > 3 &&
          start != text &&
          !name.toLowerCase().startsWith(text.toLowerCase()) &&
          !_label.hasMatch('$start: ') &&
          start != name &&
          start.toLowerCase() == name.split(_dash).first.toLowerCase()
      ? start
      : null;
}

final _dash = RegExp(r'\s[–—-]\s');

/// A page can go on for long under the method with advice and questions, which
/// read as steps. The first heading of a higher rank that says so ends the
/// recipe; one that does not ("Glasyr") may head a part of it.
///
/// Only when no row stands below it: a lost row can hide an allergen.
int _removeBelowMethod(Document document) {
  final headings = document.querySelectorAll('h1, h2, h3, h4');
  final method = headings.lastIndexWhere(
    (e) => _isMethodHeading(collapsed(e.text)),
  );
  if (method < 0) return 0;
  final rank = headings[method].localName!;
  final next = headings
      .skip(method + 1)
      .where(
        (e) =>
            e.localName!.compareTo(rank) < 0 &&
            _advice.hasMatch(collapsed(e.text)),
      )
      .firstOrNull;
  if (next == null) return 0;

  final below = <Element>[];
  for (Element? at = next; at != null; at = at.parent) {
    final siblings = at.parent?.nodes ?? const <Node>[];
    for (final node in siblings.skip(
      siblings.indexOf(at) + (at == next ? 0 : 1),
    )) {
      if (node is Element) below.add(node);
      // Bare text between line breaks cannot be judged line by line here.
      if (node is Text && node.text.trim().isNotEmpty) return 0;
    }
  }
  final page = below.where((e) => !_unseen.contains(e.localName)).toList();
  bool apart(Element e) => isCommentBox(e) || _unseen.contains(e.localName);
  if (page.any((e) => _holdsRowsFor(e, apart: apart))) return 0;
  for (final element in page) {
    element.remove();
  }
  return page.length;
}

final _advice = RegExp(
  r'^(?:så (?:får|lyckas|blir|undviker|förvarar)|tips|information|frågor|'
  r'vanliga (?:frågor|misstag|fel)|varför|hur länge|förvaring|hållbarhet|'
  r'näringsvärden?|variationer|läs mer)(?!\p{L})|\?$',
  caseSensitive: false,
  unicode: true,
);

/// Whether a row stands in [element] outside what [apart] names.
bool _holdsRowsFor(Element element, {required bool Function(Element) apart}) {
  if (apart(element) || _namesAnotherPage(element)) return false;
  return pageLines(element, skip: (e) => apart(e) || _namesAnotherPage(e)).any(
        (line) =>
            _isRow(line) || RecipeSectionDetector.isIngredientHeader(line),
      ) ||
      // Food with no amount is a row, but in a link it is one of the blog's
      // labels.
      pageLines(element, links: false, skip: apart).any(BareFoodRow.matches);
}

Element? _headingOverFirstAmount(Document document) {
  Element? heading;
  Element? found;
  bool walk(Node node) {
    for (final child in node.nodes) {
      if (child is Text) {
        if (PageTextRows.opensWithAmountOfFood(collapsed(child.data))) {
          found = heading;
          return true;
        }
      } else if (child is Element) {
        if (_headings.contains(child.localName) &&
            !_ingredientsHeading.hasMatch(collapsed(child.text))) {
          heading = child;
        }
        if (walk(child)) return true;
      }
    }
    return false;
  }

  walk(document);
  return found;
}

const _headings = {'h1', 'h2', 'h3'};

bool _leadsHome(Element heading) {
  final link = heading.querySelector('a[href]') ?? _linkAround(heading);
  final target = Uri.tryParse(link?.attributes['href'] ?? '-');
  return target != null &&
      !target.hasFragment &&
      (target.path.isEmpty || target.path == '/');
}

Element? _linkAround(Element element) {
  final parent = element.parent;
  return parent?.localName == 'a' ? parent : null;
}

/// Blogs load the next posts under the one that was linked. They stand beside
/// it in the same kind of box, each under a heading that links to the post.
///
/// Only when the linked post holds a whole recipe of its own and at least two
/// others follow it: a single linked box can be the sauce this dish needs.
int _removeOtherPosts(Element? heading) {
  for (var box = heading?.parent; box != null; box = box.parent) {
    if (box.className.isEmpty) continue;
    final siblings = [...?box.parent?.children].skipWhile((e) => e != box);
    final others = [
      for (final other in siblings.skip(1))
        if (other.localName == box.localName &&
            other.className == box.className &&
            _headingLeadsAway(other))
          other,
    ];
    if (others.length < 2) continue;
    if (!_holdsRows(box) || !pageLines(box).any(_isMethodHeading)) return 0;
    for (final other in others) {
      other.remove();
    }
    return others.length;
  }
  return 0;
}

/// The post alone under its own title, or null when it could not be told from
/// the page around it.
String? recipePostHtml(String source) {
  final document = html_parser.parse(source);
  final heading = _recipeHeading(document);
  _removeBelowMethod(document);
  removeTeasers(document, heading, isRow: _isRow);
  tidyPost(document);
  final body = heading == null ? null : _postBody(document);
  if (body == null) return null;
  _removeSurroundings(body, heading);
  return _holds(body, heading!)
      ? body.outerHtml
      : '${heading.outerHtml}${body.outerHtml}';
}

/// The names blog themes give the box that holds the post's own text.
const _postBodies = {
  'post-body', 'entry-content', 'post-content', 'article-body', //
  'articlebody', 'post-entry',
};

/// The box holding the post itself. Labels, the writer's profile and the
/// blog's other posts stand outside it, under names no list can cover.
///
/// Only when exactly one such box on the page holds both a list and a method,
/// and no row stands outside it but in the comments: a lost row can hide an
/// allergen.
Element? _postBody(Document document) {
  final bodies = [
    for (final box in document.querySelectorAll('[class], [itemprop]'))
      if (_isPostBody(box) && _holdsRecipe(box)) box,
  ];
  final outermost = [
    for (final box in bodies)
      if (!bodies.any((other) => other != box && _holds(other, box))) box,
  ];
  if (outermost.length != 1) return null;
  final body = outermost.single;
  bool apart(Element e) =>
      identical(e, body) ||
      _unseen.contains(e.localName) ||
      isComments(e) && !_holds(e, body);
  final page = document.documentElement!;
  return _holdsRowsFor(page, apart: apart) ? null : body;
}

/// "6 sätt att variera potatisgratängen", alone in its link, is another post
/// and "Choklad" a label. A linked "2 ägg" or "1 dl jordnötssmör" is a row.
bool _namesAnotherPage(Element element) {
  if (element.localName != 'a') return false;
  final line = collapsed(element.text);
  return line == collapsed((element.parent?.text).orEmpty()) &&
      !_measured.hasMatch(line) &&
      !(_digit.hasMatch(line) && BareFoodRow.matches(line));
}

final _digit = RegExp(r'\d');

final _measured = RegExp(
  r'(?:\d|[½¼¾⅓⅔⅛])\s*(?:kg|hg|g|gram|dl|cl|ml|l|liter|msk|tsk|krm|st|'
  r'burk|paket|pkt|förp|påse|klyft(?:a|or)|näve|nypa|knippe|kruka)(?!\p{L})',
  caseSensitive: false,
  unicode: true,
);

const _unseen = {
  'head', 'script', 'style', 'noscript', 'template', //
  // A blog's menu on a phone is a list to choose from: "Ost", "Frön".
  'select', 'datalist',
};

bool _isPostBody(Element box) {
  if (_pageTags.contains(box.localName) && box.localName != 'article') {
    return false;
  }
  final names = '${box.className} ${box.attributes['itemprop'].orEmpty()}'
      .toLowerCase()
      .split(anyWhitespace);
  return names.any(_postBodies.contains);
}

bool _holds(Element box, Element inner) {
  for (Element? at = inner; at != null; at = at.parent) {
    if (identical(at, box)) return true;
  }
  return false;
}

bool _holdsRecipe(Element box) {
  final lines = pageLines(box).toList();
  return (lines.where(PageTextRows.opensWithAmountOfFood).length >= 3 ||
          lines.any(_ingredientsHeading.hasMatch)) &&
      (lines.any(_isMethodHeading) ||
          // "Gör så här: Blanda ihop ..." on one line.
          lines.any((line) => _isMethodHeading(line.split(':').first)) ||
          lines.where(IngredientRowJudge.opensOnVerb).length >= 2);
}

/// A heading that links to "#sas" is a part of this very recipe.
bool _headingLeadsAway(Element box) {
  final links = box.querySelectorAll('h1 a[href], h2 a[href], h3 a[href]');
  return links.isNotEmpty &&
      links.every((a) => !a.attributes['href']!.contains('#'));
}

bool _isMethodHeading(String line) =>
    HeadingWordLists.instructionBlockMarkers.contains(
      line.toLowerCase().replaceFirst(RegExp(r'\s*[:.]$'), ''),
    );

const _pageTags = {'html', 'head', 'body', 'main', 'article'};

/// What stands above the dish's name is the site's. A row, a bare food, the
/// list's heading or the portions anywhere there says it is not, and then
/// nothing goes: a lost row can hide an allergen.
int _removeAbove(Element? heading) {
  final above = <Element>[];
  for (var at = heading; at != null; at = at.parent) {
    if (at.localName == 'body') break;
    for (
      var box = at.previousElementSibling;
      box != null;
      box = box.previousElementSibling
    ) {
      above.add(box);
    }
  }
  for (final box in above) {
    final lines = pageLines(box).toList();
    if (lines.any(_isRow) ||
        lines.any(RecipeSectionDetector.isIngredientHeader) ||
        portionsOnOwnLine(lines) != null ||
        // A menu's "Fisk" is a link.
        pageLines(box, links: false).any(BareFoodRow.matches)) {
      return 0;
    }
  }
  for (final box in above) {
    box.remove();
  }
  return above.length;
}

int _removeSurroundings(Element element, Element? heading) {
  var removed = 0;
  for (final child in [...element.children]) {
    if (_isSurrounding(child, heading)) {
      child.remove();
      removed++;
    } else {
      removed += _removeSurroundings(child, heading);
    }
  }
  return removed;
}

bool _isSurrounding(Element element, Element? heading) {
  if (_pageTags.contains(element.localName)) return false;
  final names = namesOf(element);
  final comments = names.any(commentNames.contains);
  final menu =
      element.localName == 'nav' ||
      names.any(menuNames.contains) ||
      element.classes.any(postLinkNames.contains) ||
      element.localName == 'figcaption' ||
      element.classes.contains('wp-caption-text');
  final beside =
      element.localName == 'aside' ||
      element.localName == 'footer' ||
      names.contains('sidebar') ||
      // A window that opens over the page: sign in, get the newsletter.
      names.contains('modal') ||
      // Stars are a list with no words in it.
      (names.contains('cta') || names.contains('rating')) &&
          element.querySelectorAll('li').every((e) => e.text.trim().isEmpty) ||
      // The button beside a list: "Print", "Skriv ut".
      const {'a', 'button'}.contains(element.localName) &&
          names.contains('print') ||
      element.attributes['role'] == 'dialog';
  if (_choosesPage(element)) return true;
  if (!comments && !menu && !beside) return false;
  return !_isAround(element, heading) &&
      element.querySelector('main, article') == null &&
      !_holdsRows(element) &&
      // A menu's "Fisk" is a link. In a comment "Lax!" is an exclamation.
      (comments || !pageLines(element, links: !menu).any(BareFoodRow.matches));
}

/// A list to choose from whose every choice is another page's address.
bool _choosesPage(Element element) {
  if (element.localName != 'select') return false;
  final values = [
    for (final choice in element.querySelectorAll('option[value]'))
      if (choice.attributes['value']!.trim() case final value
          when value.isNotEmpty)
        value,
  ];
  return values.isNotEmpty && values.every(_address.hasMatch);
}

final _address = RegExp(r'^(?:https?:/)?/');

bool _isAround(Element box, Element? heading) {
  for (var at = heading; at != null; at = at.parent) {
    if (identical(at, box)) return true;
  }
  return false;
}

/// Themes name boxes loosely, so one that holds ingredients stays whatever it
/// is called: a lost row can hide an allergen.
bool _holdsRows(Element element) => pageLines(element).any(_isRow);

bool _isRow(String line) =>
    _ingredientsHeading.hasMatch(line) ||
    !_isNumberedStep(line) &&
        (PageTextRows.opensWithAmountOfFood(line) ||
            PageTextRows.countsFood(line));

/// "2. Lägg inte för många kikärtor på samma plåt": the number is no amount.
bool _isNumberedStep(String line) {
  final number = _stepNumber.firstMatch(line);
  if (number == null) return false;
  final text = line.substring(number.end);
  return IngredientRowJudge.opensOnVerb(text) && !_digit.hasMatch(text);
}

final _stepNumber = RegExp(r'^\d{1,2}[.)]\s+');

final _ingredientsHeading = RegExp(r'^ingrediens', caseSensitive: false);
