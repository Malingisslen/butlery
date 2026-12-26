import 'package:html/dom.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/parsers/line_role.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/parsing/heading_food.dart';
import 'package:butlery/services/parsing/page_lines.dart';

/// Writes "Kryddmix" as "Kryddmix:" where the page has it as a heading right
/// over a row, so the text read afterwards still knows it heads a part of the
/// list. Returns how many were marked.
///
/// A heading that names food no row under it holds is left alone: it would
/// leave the rows, and tagging reads only those.
int markPartHeadings(Document document) {
  var marked = 0;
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

/// What stands beside [heading], up to the next heading.
List<String> _rowsUnder(Element heading) {
  final rows = <String>[];
  for (
    var next = heading.nextElementSibling;
    next != null && !_heading.hasMatch(next.localName.orEmpty());
    next = next.nextElementSibling
  ) {
    final items = next.querySelectorAll('li, tr');
    rows.addAll(
      [
        for (final row in items.isEmpty ? [next] : items) collapsed(row.text),
      ].where((row) => row.isNotEmpty),
    );
  }
  return rows;
}

final _heading = RegExp(r'^h[1-6]$');
