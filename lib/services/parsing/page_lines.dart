import 'package:html/dom.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';

final anyWhitespace = RegExp(r'[\s\u00a0]+');

String collapsed(String text) => text.replaceAll(anyWhitespace, ' ').trim();

/// What [heading] says, without the date a blog writes inside it.
String headingText(Element heading) => collapsed(
  heading.nodes
      .where((node) => node is! Element || node.localName != 'time')
      .map((node) => node.text.orEmpty())
      .join(),
);

/// The lines [element] shows, one per box. Without [links] what only leads
/// elsewhere is left out, and [skip] leaves out whole boxes.
Iterable<String> pageLines(
  Element element, {
  bool links = true,
  bool Function(Element)? skip,
}) {
  final text = StringBuffer();
  void walk(Node node) {
    for (final child in node.nodes) {
      if (child is Text) {
        text.write(child.data.replaceAll('\n', ' '));
      } else if (child is Element &&
          (links || child.localName != 'a') &&
          !(skip?.call(child) ?? false)) {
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
      .map(collapsed)
      .where((line) => line.isNotEmpty);
}

const _inline = {'a', 'b', 'em', 'i', 'small', 'span', 'strong', 'u'};

/// "Linsgryta | Matbloggen": the dish, when a box on the page says just that.
String? dishBesideSiteName(Document document) {
  final name = collapsed((document.querySelector('title')?.text).orEmpty());
  final dish = name.split(' | ').first;
  return dish != name &&
          dish.length > 3 &&
          pageLines(document.body!, links: false).any((line) => line == dish)
      ? dish
      : null;
}
