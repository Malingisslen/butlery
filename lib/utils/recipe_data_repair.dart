import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/parsing/sanitizers/table_rows.dart';
import 'package:butlery/utils/recipe_html_rows.dart';
import 'package:butlery/utils/recipe_scraper.dart';

/// [data] with what the site broke in its own structured data put right from
/// the page around it: markup inside the steps, words written together, rows
/// that lost their amounts, and a method cut off with "...".
///
/// Only the page's own characters are used, and no ingredient is added or
/// dropped.
Map<String, dynamic> repairRecipeData(
  Map<String, dynamic> data,
  Document document,
) {
  final page = _PageText(document);
  final steps = _withoutMarkup(_withoutStars(data['recipeInstructions']));
  final whole = _wholeSteps(steps, document) ?? steps;
  return {
    ...data,
    if (data['recipeIngredient'] case final List<dynamic> rows)
      'recipeIngredient': _withAmounts([
        for (final row in _partsFromSuffix(rows))
          row is String ? page.respaced(_plainRow(row)) : row,
      ], document),
    if (whole != null) 'recipeInstructions': _respacedSteps(whole, page),
    // A template's own word, never filled in.
    if (data['description'] case final String said
        when _unfilled.hasMatch(said))
      'description': null,
    if (data['recipeYield'] == null)
      'recipeYield': ?_servingsOver(data['recipeIngredient'], document),
  };
}

String? _servingsOver(Object? rows, Document document) =>
    rows is List && rows.firstOrNull is String
    ? servingsOverRow(document, _plainRow(rows.first as String))
    : null;

/// A method written with stars for bold and slant. A bold label alone
/// ("**Såsen**") heads a part and is no step, nor is "Gör så här:".
dynamic _withoutStars(dynamic value) => switch (value) {
  String() => value.replaceAllMapped(_starred, (m) => m[2]!),
  List() => [
    for (final entry in value)
      if (!_isLabelAlone(entry)) _withoutStars(entry),
  ],
  Map() => {
    ...value,
    if (value['text'] case final String text) 'text': _withoutStars(text),
    if (value['itemListElement'] != null)
      'itemListElement': _withoutStars(value['itemListElement']),
  },
  _ => value,
};

bool _isLabelAlone(dynamic entry) {
  final text = entry is Map ? entry['text'] : entry;
  if (text is! String) return false;
  final label = _starredLabel.firstMatch(text)?.group(1);
  return label != null &&
          _isLabel(label) &&
          !IngredientRowJudge.opensOnVerb(label) ||
      HeadingWordLists.instructionBlockMarkers.contains(
        text.trim().toLowerCase().replaceFirst(_colon, ''),
      );
}

final _unfilled = RegExp(r'^[a-z]+(?:_[a-z]+)+$');

final _colon = RegExp(r'\s*:$');
final _starredLabel = RegExp(r'^\s*\*\*([^*]+)\*\*\s*$');
final _starred = RegExp(
  r'(?<![\p{L}\d*])(\*{1,2})(?=\S)([^*\n]*[^*\s])\1(?![\p{L}\d*])',
  unicode: true,
);

/// [rows] whose every row ends on the part it belongs to ("2 ägg - (Vaniljsås)")
/// with the part over its rows instead, and "deciliter (dl)" as "dl".
List<dynamic> _partsFromSuffix(List<dynamic> rows) {
  final short = [
    for (final row in rows)
      row is String
          ? row.replaceFirstMapped(_unitTwice, (m) => '${m[1]}${m[2]}')
          : row,
  ];
  final read = [
    for (final row in short)
      row is String ? _partSuffix.firstMatch(row.trim()) : null,
  ];
  if (read.length < 3 || read.contains(null)) return short;
  final parts = [for (final match in read) match![2]!];
  // Runs of rows, not a remark that happens to end each one.
  final heads = [
    for (final (i, part) in parts.indexed)
      if (i == 0 || part != parts[i - 1]) part,
  ];
  // One for all says something of the food ("(Laktosfri)"), and is kept.
  if (heads.length < 2 ||
      heads.toSet().length != heads.length ||
      heads.length * 2 > read.length) {
    return short;
  }
  return [
    for (final (i, match) in read.indexed) ...[
      if (i == 0 || parts[i] != parts[i - 1]) '${parts[i]}:',
      match![1]!,
    ],
  ];
}

final _partSuffix = RegExp(
  r'^(.*?\S)\s*[-–,]\s*\((\p{Lu}[^()\d]{1,38})\)$',
  unicode: true,
);
final _unitTwice = RegExp(
  r'^(\s*[\d.,/½¼¾⅓⅔⅛\s–-]+)(?:gram|kilogram|deciliter|milliliter|centiliter|'
  r'liter|matsked(?:ar)?|tesked(?:ar)?|kryddmått) '
  r'\((g|kg|dl|ml|cl|l|msk|tsk|krm)\)(?=\s)',
  caseSensitive: false,
);

/// [rows] with the amounts the page shows beside them, when the data names the
/// ingredients alone.
///
/// All or nothing: unless every row is found, in order, in a box of its own
/// after its amount, no row is touched. A guessed amount is worse than none.
List<dynamic> _withAmounts(List<dynamic> rows, Document document) {
  if (rows.length < 3 || rows.length > _PageText._maxRows) return rows;
  if (rows.any((row) => row is! String || _opensOnNumber.hasMatch(row))) {
    return rows;
  }
  final found = <String>[];
  final amounts = <String>[];
  Element? last;
  for (final box in document.querySelectorAll('li, tr, div, p, dl')) {
    if (found.length == rows.length) break;
    if (last != null && _isInside(box, last)) continue;
    final parts = [
      for (final child in box.children) ?_nonEmpty(_collapsed(child.text)),
    ];
    if (parts.isEmpty || parts.length > 3) continue;
    final row = rows[found.length] as String;
    if (_squashed(parts.last) != _squashed(row)) continue;
    final amount = parts.take(parts.length - 1).join(' ');
    if (amount.isNotEmpty && !isAmountAlone(amount)) return rows;
    last = box;
    amounts.add(amount);
    found.add(amount.isEmpty ? row : '$amount $row');
  }
  if (found.length != rows.length) return rows;
  // "1", "2", "3" beside the rows is their order, not how much.
  final numbered = [for (var i = 1; i <= amounts.length; i++) '$i'];
  return amounts.indexed.every(
        (a) => a.$2.replaceFirst('.', '') == numbered[a.$1],
      )
      ? rows
      : found;
}

bool _isInside(Element box, Element outer) {
  for (var at = box.parent; at != null; at = at.parent) {
    if (identical(at, outer)) return true;
  }
  return false;
}

String? _nonEmpty(String text) => text.isEmpty ? null : text;

final _opensOnNumber = RegExp(r'^\s*(?:ca\.?\s*)?[\d½¼¾⅓⅔⅛]');

String _plainRow(String row) {
  if (!_tag.hasMatch(row)) return row;
  // A block tag separates words that only it stood between.
  final apart = row.replaceAllMapped(
    _tag,
    (tag) => _blockTag.hasMatch(tag[0]!) ? ' ${tag[0]} ' : tag[0]!,
  );
  final plain = _collapsed(html_parser.parseFragment(apart).text.orEmpty());
  return plain.isEmpty ? row : plain;
}

dynamic _respacedSteps(dynamic value, _PageText page) => switch (value) {
  String() => value.contains('\n') ? value : page.respaced(value),
  List() => [for (final entry in value) _respacedSteps(entry, page)],
  Map() => {
    ...value,
    if (value['text'] case final String text)
      'text': _respacedSteps(text, page),
    if (value['itemListElement'] != null)
      'itemListElement': _respacedSteps(value['itemListElement'], page),
  },
  _ => value,
};

final _tag = RegExp(
  r'</?(?:ol|ul|li|p|div|br|h[1-6]|strong|b|em|i|u|span|a)(?:\s[^<>]*)?/?>',
  caseSensitive: false,
);
const _blocks = {
  'ol', 'ul', 'li', 'p', 'div', 'br', //
  'h1', 'h2', 'h3', 'h4', 'h5', 'h6',
};
final _blockTag = RegExp(
  r'^</?(?:ol|ul|li|p|div|br|h[1-6])[\s/>]',
  caseSensitive: false,
);
const _unseen = {'script', 'style', 'noscript', 'template', 'head'};
final _heading = RegExp(r'^h[1-6]$');

/// A `recipeInstructions` value whose texts carry no HTML tags. A text built of
/// lists or paragraphs becomes one step per item.
dynamic _withoutMarkup(dynamic value) {
  switch (value) {
    case String():
      final steps = _stepsFromMarkup(value);
      return steps == null
          ? value
          : steps.length == 1
          ? steps.single
          : steps;
    case List():
      return [
        for (final entry in value)
          ...switch (_withoutMarkup(entry)) {
            final List<dynamic> many when entry is! List => many,
            final one => [one],
          },
      ];
    case Map():
      final nested = value['itemListElement'];
      if (nested != null) {
        return {...value, 'itemListElement': _withoutMarkup(nested)};
      }
      final text = value['text'];
      final steps = text is String ? _stepsFromMarkup(text) : null;
      if (steps == null) return value;
      final maps = [
        for (final step in steps) {...value, 'text': step},
      ];
      return maps.length == 1 ? maps.single : maps;
    default:
      return value;
  }
}

/// The steps in [text] when it is written as HTML, or null when it is not or
/// holds no text.
List<String>? _stepsFromMarkup(String text) {
  final source = _tag.hasMatch(text) ? text : decodeHtmlEntities(text);
  if (!_tag.hasMatch(source)) return null;

  final fragment = html_parser.parseFragment(source);
  if (fragment.querySelector(_blocks.join(',')) == null) {
    final plain = fragment.text.orEmpty().trim();
    return plain.isEmpty ? null : [plain];
  }

  final steps = <({String text, bool item, bool linkOnly})>[];
  final current = StringBuffer();
  var unlinked = false;
  void flush({bool item = false}) {
    final line = _collapsed(current.toString());
    if (line.isNotEmpty) {
      steps.add((text: line, item: item, linkOnly: !unlinked));
    }
    current.clear();
    unlinked = false;
  }

  void walk(Node node, {bool item = false, bool link = false}) {
    for (final child in node.nodes) {
      if (child is Text) {
        current.write(child.data);
        if (!link && child.data.trim().isNotEmpty) unlinked = true;
      } else if (child is Element && !_unseen.contains(child.localName)) {
        if (_heading.hasMatch(child.localName.orEmpty()) &&
            _isLabel(child.text)) {
          // A heading names a part of the method, like a HowToSection's name.
          flush(item: item);
          continue;
        }
        final block = _blocks.contains(child.localName);
        final inItem = item || child.localName == 'li';
        if (block) flush(item: item);
        walk(child, item: inItem, link: link || child.localName == 'a');
        if (block) flush(item: inItem);
      }
    }
  }

  walk(fragment);
  flush();

  // After a list of steps, a line that is only a link leads to other recipes.
  final lastItem = steps.lastIndexWhere((s) => s.item);
  final kept = [
    for (final (i, step) in steps.indexed)
      if (lastItem < 0 || i <= lastItem || !step.linkOnly) step.text,
  ];
  return kept.isEmpty ? null : kept;
}

/// A short heading is a label, a long one or a sentence is a step.
bool _isLabel(String heading) {
  final text = _collapsed(heading);
  return !text.endsWith('.') && text.split(' ').length <= 6;
}

final _cutOff = RegExp(r'\s*(?:\.{3}|…)\s*$');

/// The method from the page's own list or paragraphs when the last step in
/// [value] is cut off, or null when it is whole or the page has no fuller text
/// that begins the same way.
List<String>? _wholeSteps(dynamic value, Document document) {
  final steps = value is String ? [value] : recipeInstructionTexts(value);
  if (steps.isEmpty || !_cutOff.hasMatch(steps.last)) return null;
  // Numbered steps in one text are split when read, so match all of it.
  final cut = _squashed(
    decodeHtmlEntities(steps.join(' ')).replaceFirst(_cutOff, ''),
  );
  if (cut.length < 30 || cut.length > 5000) return null;

  final blocks = [
    for (final element in document.querySelectorAll('li, p').take(2000))
      if (element.querySelector('li, p') == null)
        if (_collapsed(element.text) case final text when text.isNotEmpty)
          (element: element, text: text),
  ];
  // Split steps have lost their numbers, so compare without them.
  final bare = [
    for (final block in blocks)
      (
        plain: _squashed(block.text),
        unnumbered: _squashed(block.text.replaceFirst(_leadingNumber, '')),
      ),
  ];
  for (var start = 0; start < blocks.length; start++) {
    for (final numbered in [true, false]) {
      final joined = StringBuffer();
      var read = '';
      var end = start;
      while (end < blocks.length &&
          read.length < cut.length &&
          cut.startsWith(read)) {
        joined.write(numbered ? bare[end].plain : bare[end].unnumbered);
        read = joined.toString();
        end++;
      }
      if (!read.startsWith(cut) || _cutOff.hasMatch(blocks[end - 1].text)) {
        continue;
      }
      final last = blocks[end - 1].element;
      final found = [for (final b in blocks.sublist(start, end)) b.text];
      for (
        var next = last.nextElementSibling;
        next != null && next.localName == last.localName;
        next = next.nextElementSibling
      ) {
        final text = _collapsed(next.text);
        if (text.isEmpty) continue;
        // The page's own talk stands in paragraphs too.
        if (last.localName == 'p' && !_goesOn(found.last, next, text)) {
          continue;
        }
        found.add(text);
      }
      return found;
    }
  }
  return null;
}

/// Whether [next] is the step after [above]: the next number, or without
/// numbers anything but the page's own talk. A line too many is seen and
/// removed, while a lost step is not noticed.
bool _goesOn(String above, Element next, String text) {
  int? number(String step) => int.tryParse(
    (_leadingNumber.firstMatch(step)?.group(1)).orEmpty(),
  );
  final before = number(above);
  return before == null
      ? !_isOnlyLinks(next, text) &&
            !_pageTalk.hasMatch(text) &&
            HeadingWordLists.recipeTrailerKind(text) == null
      : number(text) == before + 1;
}

bool _isOnlyLinks(Element element, String text) =>
    _squashed(element.querySelectorAll('a').map((a) => a.text).join()) ==
    _squashed(text);

final _pageTalk = RegExp(
  r'nyhetsbrev|instagram|facebook|pinterest|tiktok|youtube|blogg|'
  r'kommentar|prenumerera|följ (?:mig|oss)|tack för',
  caseSensitive: false,
);

final _leadingNumber = RegExp(r'^(\d{1,2})\s*[.):]\s*');
final _whitespace = RegExp(r'[\s\u00a0]+');

String _collapsed(String text) => text.replaceAll(_whitespace, ' ').trim();
String _squashed(String text) => text.replaceAll(_whitespace, '');

/// What the page shows, searchable without regard to its spaces.
class _PageText {
  _PageText(this._document);

  final Document _document;
  late final String _shown = _read();
  late final String _dense = _squashed(_shown);

  /// Where each character of [_dense] stands in [_shown].
  late final List<int> _positions = [
    for (var i = 0; i < _shown.length; i++)
      if (_shown[i] != ' ') i,
  ];

  /// Every row reads the whole page, so a hostile page is left as it is.
  static const _maxRows = 500;
  static const _maxPage = 500000;
  int _asked = 0;

  static const _inline = {
    'a', 'abbr', 'b', 'bdi', 'button', 'cite', 'code', 'data', 'del', //
    'dfn', 'em', 'font', 'i', 'ins', 'label', 'mark', 'q', 's', 'small',
    'span', 'strong', 'sub', 'sup', 'time', 'u', 'wbr',
  };

  String _read() {
    final text = StringBuffer();
    void walk(Node node) {
      for (final child in node.nodes) {
        if (child is Text) {
          text.write(child.data);
        } else if (child is Element && !_unseen.contains(child.localName)) {
          final apart = !_inline.contains(child.localName);
          if (apart) text.write(' ');
          walk(child);
          if (apart) text.write(' ');
        }
      }
    }

    walk(_document);
    return _collapsed(text.toString());
  }

  /// [row] with the spaces the page shows inside it, when the page shows the
  /// same characters with more of them ("rödpaprika" beside "röd paprika").
  /// Unchanged when the page also has it as written, or shows it two ways.
  String respaced(String row) {
    final written = _collapsed(decodeHtmlEntities(row));
    final dense = _squashed(written);
    if (dense.length < 4 || ++_asked > _maxRows || _shown.length > _maxPage) {
      return row;
    }
    if (_shown.contains(written)) return row;

    final spellings = <String>{};
    for (
      var at = _dense.indexOf(dense);
      at >= 0;
      at = _dense.indexOf(dense, at + 1)
    ) {
      final from = _positions[at];
      final to = _positions[at + dense.length - 1] + 1;
      if (from > 0 && _shown[from - 1] != ' ') continue;
      if (to < _shown.length && _letter.hasMatch(_shown[to])) continue;
      spellings.add(_shown.substring(from, to));
    }
    if (spellings.length != 1) return row;
    final spelling = spellings.single;
    return _breaks(spelling).containsAll(_breaks(written)) ? spelling : row;
  }

  static final _letter = RegExp(r'[\p{L}\d]', unicode: true);

  /// How many characters stand before each space in [text].
  static Set<int> _breaks(String text) {
    final breaks = <int>{};
    var count = 0;
    for (var i = 0; i < text.length; i++) {
      text[i] == ' ' ? breaks.add(count) : count++;
    }
    return breaks;
  }
}
