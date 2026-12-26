import 'dart:math';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';

/// A page without recipe data, read the way a person does: the article without
/// the menus, comments and other posts around it.
///
/// [html] is null when nothing on the page could be told apart.
typedef RecipePage = ({String? title, String? html});

RecipePage readRecipePage(String source) {
  final document = html_parser.parse(source);
  final heading = _recipeHeading(document);
  final title = heading == null
      ? null
      : _collapsed(heading.text).replaceFirst(_label, '');
  final removed =
      _removeOtherPosts(heading) +
      _removeSurroundings(document.documentElement!, heading);
  return (title: title, html: removed == 0 ? null : document.outerHtml);
}

final _whitespace = RegExp(r'[\s\u00a0]+');
String _collapsed(String text) => text.replaceAll(_whitespace, ' ').trim();

/// "Veckans recept: Linsgryta" is a column's name before the dish.
final _label = RegExp(
  r'^(?:(?:veckans|dagens|månadens)\s+)?recept\s*[:–—-]\s*',
  caseSensitive: false,
);

/// The heading that is also in the page's own name, so neither a menu's
/// heading nor the site's name becomes the recipe's title.
Element? _recipeHeading(Document document) {
  final name = _collapsed(
    (document.querySelector('title')?.text).orEmpty(),
  ).toLowerCase();
  if (name.isEmpty) return null;

  Element? best;
  var length = 0;
  for (final heading in document.querySelectorAll('h1, h2, h3')) {
    final text = _collapsed(heading.text).toLowerCase();
    if (text.length > max(length, 2) &&
        name.startsWith(text) &&
        !_letter.hasMatch(name.substring(text.length)) &&
        !_leadsHome(heading)) {
      best = heading;
      length = text.length;
    }
  }
  if (best != null) return best;

  // "Matbloggen: Linsgryta" ends on the dish, but "Så lagar du linsgryta -
  // Matbloggen" on the site. The dish is the heading right over the recipe.
  final over = _headingOverFirstAmount(document);
  final text = _collapsed((over?.text).orEmpty()).toLowerCase();
  final at = name.length - text.length;
  return text.length > 2 &&
          name.endsWith(text) &&
          (at == 0 || !_letter.hasMatch(name.substring(at - 1))) &&
          !_leadsHome(over!)
      ? over
      : null;
}

final _letter = RegExp(r'^\p{L}', unicode: true);

Element? _headingOverFirstAmount(Document document) {
  Element? heading;
  Element? found;
  bool walk(Node node) {
    for (final child in node.nodes) {
      if (child is Text) {
        if (PageTextRows.opensWithAmountOfFood(_collapsed(child.data))) {
          found = heading;
          return true;
        }
      } else if (child is Element) {
        if (_headings.contains(child.localName) &&
            !_ingredientsHeading.hasMatch(_collapsed(child.text))) {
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
    if (!_holdsRows(box) || !_lines(box).any(_isMethodHeading)) return 0;
    for (final other in others) {
      other.remove();
    }
    return others.length;
  }
  return 0;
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

const _comments = {
  'comment', 'comments', 'kommentar', 'kommentarer', 'kommentarsruta', //
  'wpdiscuz', 'trackbacks', 'pingbacks',
};
const _menus = {
  'menu', 'meny', 'nav', 'navigation', 'breadcrumb', 'breadcrumbs', //
  'related',
};
const _pageTags = {'html', 'head', 'body', 'main', 'article'};
final _nameParts = RegExp(r'[\s_-]+');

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
  final names = '${element.className} ${element.id}'.toLowerCase().split(
    _nameParts,
  );
  final comments = names.any(_comments.contains);
  final menu = element.localName == 'nav' || names.any(_menus.contains);
  final beside =
      element.localName == 'aside' ||
      element.localName == 'footer' ||
      names.contains('sidebar');
  if (!comments && !menu && !beside) return false;
  return !_isAround(element, heading) &&
      element.querySelector('main, article') == null &&
      !_holdsRows(element) &&
      // A menu's "Fisk" is a link. In a comment "Lax!" is an exclamation.
      (comments || !_lines(element, links: !menu).any(BareFoodRow.matches));
}

bool _isAround(Element box, Element? heading) {
  for (var at = heading; at != null; at = at.parent) {
    if (identical(at, box)) return true;
  }
  return false;
}

/// Themes name boxes loosely, so one that holds ingredients stays whatever it
/// is called: a lost row can hide an allergen.
bool _holdsRows(Element element) => _lines(element).any(
  (line) =>
      _ingredientsHeading.hasMatch(line) ||
      PageTextRows.opensWithAmountOfFood(line) ||
      PageTextRows.countsFood(line),
);

final _ingredientsHeading = RegExp(r'^ingrediens', caseSensitive: false);

Iterable<String> _lines(Element element, {bool links = true}) {
  final text = StringBuffer();
  void walk(Node node) {
    for (final child in node.nodes) {
      if (child is Text) {
        text.write(child.data.replaceAll('\n', ' '));
      } else if (child is Element && (links || child.localName != 'a')) {
        final apart = !_inline.contains(child.localName);
        if (apart) text.write('\n');
        walk(child);
        if (apart) text.write('\n');
      }
    }
  }

  walk(element);
  return text
      .toString()
      .split('\n')
      .map(_collapsed)
      .where((line) => line.isNotEmpty);
}

const _inline = {'a', 'b', 'em', 'i', 'small', 'span', 'strong', 'u'};
