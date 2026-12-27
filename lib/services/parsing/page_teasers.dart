import 'package:html/dom.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/parsing/page_lines.dart';

/// Removes the cards and headlines that lead to a paper's other articles, and
/// returns how many went.
///
/// Themes name those boxes as they like, but each is a heading in a link. Only
/// when the page has at least two: one alone can be the sauce this dish needs.
/// A box where [isRow] is true for a line stays whatever it links to, since a
/// lost row can hide an allergen. "5 saker du kan använda olivolja till" counts
/// things, and is a headline.
int removeTeasers(
  Document document,
  Element? heading, {
  required bool Function(String) isRow,
}) {
  final teasers = <Element>[];
  // "Pistagebitar": a name that short could head a part of this recipe, unless
  // the page is full of cards.
  final short = <Element>[];
  for (final link in document.querySelectorAll('a[href]')) {
    final teaser = _teaserIn(link);
    if (teaser == null || link.attributes['href']!.contains('#')) continue;
    final box = _boxOf(teaser);
    final headline = collapsed(_headlineOf(teaser).text);
    if (heading != null && _overlap(box, heading) ||
        _measured.hasMatch(headline) ||
        _headsRows(box) ||
        pageLines(box).any((line) => line != headline && isRow(line)) ||
        pageLines(box, links: false).any(BareFoodRow.matches)) {
      continue;
    }
    (headline.split(' ').length < 4 ? short : teasers).add(box);
  }
  if (teasers.length > 2) teasers.addAll(short);
  if (teasers.length < 2) return 0;
  final parents = {for (final teaser in teasers) ?teaser.parent};
  for (final teaser in teasers) {
    teaser.remove();
  }
  // "Relaterat" over nothing.
  for (Element? around in parents) {
    while (around != null &&
        !_page.contains(around.localName) &&
        _onlyAHeading(around)) {
      final empty = around;
      around = empty.parent;
      empty.remove();
    }
  }
  return teasers.length;
}

/// A linked "Jordnötssås med lime och chili" right over a list is a part of
/// this recipe, whatever it links to.
bool _headsRows(Element box) {
  final siblings = box.parent!.nodes;
  for (final next in siblings.skip(siblings.indexOf(box) + 1)) {
    if (next is Text && next.text.trim().isNotEmpty) return true;
    if (next is! Element || collapsed(next.text).isEmpty) continue;
    return _lists.contains(next.localName) ||
        _lists.any((list) => next.querySelector(list) != null) ||
        next.localName == 'p' && pageLines(next).any(BareFoodRow.matches);
  }
  return false;
}

const _lists = {'ul', 'ol', 'table', 'dl'};

bool _onlyAHeading(Element box) {
  final lines = pageLines(box).toList();
  return lines.isEmpty ||
      lines.length == 1 &&
          box
              .querySelectorAll('h2, h3, h4, h5, h6')
              .any((h) => collapsed(h.text) == lines.single);
}

Element _headlineOf(Element teaser) =>
    _heading.hasMatch(teaser.localName.orEmpty())
    ? teaser
    : teaser.querySelector('h2, h3, h4, h5, h6')!;

final _measured = RegExp(
  r'(?:\d|[½¼¾⅓⅔⅛])\s*(?:kg|hg|g|gram|dl|cl|ml|l|liter|msk|tsk|krm)(?!\p{L})',
  caseSensitive: false,
  unicode: true,
);

/// The card [link] is, or the headline it fills.
Element? _teaserIn(Element link) {
  final inner = link.querySelector('h2, h3, h4, h5, h6');
  final headline = inner ?? _headingAround(link);
  if (headline == null) return null;
  if (inner != null) return link;
  final text = collapsed(headline.text);
  return text == collapsed(link.text) && text.split(' ').length > 3
      ? headline
      : null;
}

Element? _headingAround(Element link) {
  for (var at = link.parent; at != null; at = at.parent) {
    if (_heading.hasMatch(at.localName.orEmpty())) return at;
    if (at.children.length > 1) return null;
  }
  return null;
}

/// The date and the opening lines stand beside the headline in its own box.
Element _boxOf(Element teaser) {
  var box = teaser;
  for (
    var around = box.parent;
    around != null &&
        !_page.contains(around.localName) &&
        around.querySelectorAll('h1, h2, h3, h4, h5, h6').length == 1;
    around = around.parent
  ) {
    box = around;
  }
  return box;
}

bool _overlap(Element box, Element heading) {
  bool holds(Element outer, Element inner) {
    for (Element? at = inner; at != null; at = at.parent) {
      if (identical(at, outer)) return true;
    }
    return false;
  }

  return holds(box, heading) || holds(heading, box);
}

final _heading = RegExp(r'^h[2-6]$');
const _page = {'html', 'body', 'main'};
