import 'package:html_unescape/html_unescape.dart';

import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';

/// [html] with the rows of its amount tables on one line each, where the
/// source puts every cell on a line of its own.
///
/// Only where an amount stands in a cell of its own beside its food. A table
/// that lays two lists side by side ("2 dl mjölk", "1 msk smör") keeps its
/// cells apart: glued, both would be lost as foods.
String joinAmountCells(String html) {
  final lower = html.toLowerCase();
  final out = StringBuffer();
  var written = 0;
  for (
    var end = lower.indexOf('</table>');
    end >= 0;
    end = lower.indexOf('</table>', end + 1)
  ) {
    final start = lower.lastIndexOf('<table', end);
    if (start < written) continue;
    out
      ..write(html.substring(written, start))
      ..write(_joinedTable(html.substring(start, end)));
    written = end;
  }
  out.write(html.substring(written));
  return out
      .toString()
      .replaceAllMapped(
        _term,
        (m) => isAmountAlone(_text(m[2]!)) || isAmountAlone(_text(m[4]!))
            ? '${m[1]}${m[2]!.trim()}</dt>${m[3]}${m[4]!.trim()}</dd>'
            : m[0]!,
      )
      .replaceAllMapped(_item, _joinedItem)
      .replaceAllMapped(
        _amountOnLineAbove,
        (m) => isAmountAlone(_text(m[1]!)) ? '${m[1]!.trimRight()} ' : m[0]!,
      );
}

/// A list row whose amount, unit and food are boxes on lines of their own.
String _joinedItem(Match item) {
  final parts = [
    for (final part in item[0]!.split(_tag))
      if (_text(part) case final text when text.isNotEmpty) text,
  ];
  // Past "1", "st" and "burk à 400 g" one food is left. Two are two rows, and
  // "1", "Skala löken." is a step.
  final foods = [
    for (final part in parts)
      if (!isAmountAlone(part) &&
          !isAmountAlone('1 $part') &&
          !_pack.hasMatch(part))
        part,
  ];
  final joins =
      parts.length > 1 &&
      isAmountAlone(parts.first) &&
      parts.where(_opensOnNumber.hasMatch).length == 1 &&
      foods.length == 1 &&
      !foods.single.endsWith('.') &&
      !IngredientRowJudge.opensOnVerb(foods.single);
  return joins ? item[0]!.replaceAll(_space, ' ') : item[0]!;
}

String _joinedTable(String table) {
  final rows = [
    for (final row in _row.allMatches(table))
      [for (final cell in _cell.allMatches(row[0]!)) _text(cell[2]!)],
  ].where((cells) => cells.length == 2).toList();
  final amounts = rows
      .where((cells) => isAmountAlone(cells[0]) != isAmountAlone(cells[1]))
      .length;
  final amountTable = amounts > 0 && amounts * 2 >= rows.length;

  return table.replaceAllMapped(_row, (row) {
    final cells = _cell.allMatches(row[0]!).toList();
    final texts = [for (final cell in cells) _text(cell[2]!)];
    if (cells.any((cell) => _block.hasMatch(cell[2]!.trim())) ||
        // A cell the page never closed would be left out of the joined row.
        cells.length != _cellStart.allMatches(row[0]!).length) {
      return row[0]!;
    }
    final joins =
        amountTable &&
            cells.length == 2 &&
            !texts.every(_opensOnNumber.hasMatch) ||
        texts.where(isAmountAlone).length == 1 &&
            // "2", "dl", "mjölk"
            texts
                    .where((t) => t.isNotEmpty && !isAmountAlone(t))
                    .where((t) => !isAmountAlone('1 $t'))
                    .length ==
                1;
    if (!joins) return row[0]!;
    return '<tr>${[for (final cell in cells) '${cell[1]}${cell[2]!.trim()}${cell[3]}'].join()}';
  });
}

/// "3", "1 ½ dl", "2-3 msk", "2 stora": an amount that names no food.
bool isAmountAlone(String text) => _amountAlone.hasMatch(text.trim());

String _text(String html) => _unescape
    .convert(html.replaceAll(_tag, ' '))
    .replaceAll(_space, ' ')
    .trim();

final _unescape = HtmlUnescape();
final _space = RegExp(r'[\s\u00a0]+');
final _tag = RegExp(r'<[^>]*>');
final _row = RegExp(
  r'<tr\b[^>]*>(?:(?!</?tr\b)[\s\S])*',
  caseSensitive: false,
);
final _cell = RegExp(
  r'(<t[dh]\b[^>]*>)((?:(?!</?t[dhr]\b)[\s\S])*)(</t[dh]>)',
  caseSensitive: false,
);
final _cellStart = RegExp(r'<t[dh]\b', caseSensitive: false);

/// A row the source breaks after its amount ("2\n  msk socker"), inside one
/// piece of text, where a page shows no break.
final _amountOnLineAbove = RegExp(
  r'(?<=[>\n])([^<>\n]{1,20})\r?\n[^\S\n]*(?=\p{Ll})',
  unicode: true,
);
// One box around the whole row at most.
final _item = RegExp(
  r'<li\b[^>]*>\s*(?:<div\b[^>]*>)?'
  r'(?:(?!</?(?:li|br|p|div|ul|ol|dl|table|h[1-6])\b)[\s\S])*',
  caseSensitive: false,
);
final _term = RegExp(
  r'(<dt\b[^>]*>)([^<]*)</dt>\s*(<dd\b[^>]*>)([^<]*)</dd>',
  caseSensitive: false,
);
final _block = RegExp(
  r'<(?:br|p|div|li|ul|ol|dl|table|h[1-6])\b',
  caseSensitive: false,
);
final _pack = RegExp(r'^\p{L}+ à \d+ ?(?:g|kg|ml|cl|dl|l)$', unicode: true);
final _opensOnNumber = RegExp(r'^(?:ca\.?\s*)?[\d½¼¾⅓⅔⅛]');
final _amountAlone = RegExp(
  r'^(?:ca\.?\s*|cirka\s+)?[\d½¼¾⅓⅔⅛][\d\s½¼¾⅓⅔⅛.,/–-]*'
  '(?:(?:kg|hg|g|gram|dl|cl|ml|l|liter|msk|matsked(?:ar)?|tsk|tesked(?:ar)?|'
  'krm|kryddmått|st|styck(?:en)?|burk(?:ar)?|paket|pkt|förp|förpackning(?:ar)?|'
  'påsar?|ask(?:ar)?|klyft(?:a|or)|nypa|nypor|näve|nävar|knippen?|kruk(?:a|or)|'
  'skiv(?:a|or)|bit(?:ar)?|kvist(?:ar)?|stor[at]?|små|liten|medelstor[at]?|'
  r'cups?|oz|tbsp|tsp|lbs?)\.?)?$',
  caseSensitive: false,
);
