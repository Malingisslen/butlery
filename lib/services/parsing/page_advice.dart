import 'package:html/dom.dart';

import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/parsing/page_box_names.dart';
import 'package:butlery/services/parsing/page_lines.dart';
import 'package:butlery/services/parsing/page_part_headings.dart';

/// "Så här gör du köttfärslimpan".
final _methodLead = RegExp(
  r'^(?:så här gör du|gör så här|så gör du) ',
  caseSensitive: false,
);

/// A page can go on for long under the method with advice and questions, which
/// read as steps. The first heading of a higher rank that says so ends the
/// recipe; one that does not ("Glasyr") may head a part of it.
///
/// Only when no row stands below it: a lost row can hide an allergen.
int removeAdvice(
  Document document, {
  required bool Function(Element, {required bool Function(Element) apart})
  holdsRows,
}) {
  final headings = document.querySelectorAll('h1, h2, h3, h4');
  final method = headings.lastIndexWhere(
    (e) =>
        HeadingWordLists.isMethodHeading(collapsed(e.text)) ||
        _methodLead.hasMatch(collapsed(e.text)),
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
  if (next == null) return _removeBeside(headings, method, holdsRows);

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
  final page = below.where((e) => !unseenTags.contains(e.localName)).toList();
  bool apart(Element e) => isCommentBox(e) || unseenTags.contains(e.localName);
  if (page.any((e) => holdsRows(e, apart: apart))) return 0;
  for (final element in page) {
    element.remove();
  }
  return page.length;
}

/// "Tips" and "Vanliga frågor" of the method heading's own rank, each up to the
/// next heading. A lower one belongs to a step, or to an article further down.
int _removeBeside(
  List<Element> headings,
  int method,
  bool Function(Element, {required bool Function(Element) apart}) holdsRows,
) {
  var removed = 0;
  for (final heading in headings.skip(method + 1)) {
    if (heading.localName != headings[method].localName ||
        // One that links is a headline, which page_teasers.dart judges.
        heading.querySelector('a[href]') != null ||
        !_advice.hasMatch(collapsed(heading.text))) {
      continue;
    }
    final said = siblingsUnder(heading);
    if (said.any((e) => holdsRows(e, apart: isCommentBox))) continue;
    for (final element in [heading, ...said]) {
      element.remove();
    }
    removed++;
  }
  return removed;
}

final _advice = RegExp(
  r'^(?:så (?:får|lyckas|blir|undviker|förvarar)|tips|information|frågor|'
  r'vanliga (?:frågor|misstag|fel)|varför|hur länge|förvaring|hållbarhet|'
  r'näringsvärden?|variationer|läs mer)(?!\p{L})|\?$',
  caseSensitive: false,
  unicode: true,
);
