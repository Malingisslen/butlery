import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:html/dom.dart';

/// Which entries of a structured recipe list the page itself shows as group
/// headings (BUT-2621: Köket lists "Tomatsås" among its ingredients as a
/// plain string and draws it as an `h3` above that group's rows).
///
/// Returned as indices into [entries]. An entry taken for a heading may leave
/// the list allergen tagging reads, so every condition must hold: a heading
/// element carries exactly the entry's text, the row above that heading is
/// the entry before, the first row of the list below it is the entry after,
/// and no list row on the page carries the text. The neighbours are what tell
/// a heading from a row that happens to share its name on a page whose
/// structured data leaves the headings out.
Set<int> entriesShownAsHeadings(Document document, List<String> entries) {
  final blocks = <_Block>[];
  _collect(document.body, blocks);
  if (!blocks.any((b) => b.heading != null)) return const {};

  final rows = {
    for (final item in document.querySelectorAll('li'))
      _clean(item.text).toLowerCase(),
  };
  final texts = entries.map(_clean).toList();

  bool isHeading(int i) {
    if (rows.contains(texts[i].toLowerCase())) return false;
    for (var b = 0; b < blocks.length - 1; b++) {
      if (blocks[b].heading != texts[i]) continue;
      if (blocks[b + 1].rows?.first != texts[i + 1]) continue;
      if (i == 0 || (b > 0 && blocks[b - 1].rows?.last == texts[i - 1])) {
        return true;
      }
    }
    return false;
  }

  return {
    for (var i = 0; i < texts.length - 1; i++)
      if (isHeading(i)) i,
  };
}

/// A heading element or a list with at least one non-empty row, in page order.
class _Block {
  const _Block.heading(String this.heading) : rows = null;
  const _Block.list(List<String> this.rows) : heading = null;

  final String? heading;
  final List<String>? rows;
}

final _headingTag = RegExp(r'^h[2-6]$');

void _collect(Element? element, List<_Block> blocks) {
  for (final child in element?.children ?? const <Element>[]) {
    final tag = child.localName.orEmpty();
    if (_headingTag.hasMatch(tag)) {
      blocks.add(_Block.heading(_clean(child.text)));
    } else if (tag == 'ul' || tag == 'ol') {
      final rows = [
        for (final item in child.children)
          if (item.localName == 'li')
            if (_clean(item.text) case final text when text.isNotEmpty) text,
      ];
      if (rows.isNotEmpty) blocks.add(_Block.list(rows));
    } else {
      _collect(child, blocks);
    }
  }
}

String _clean(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();
