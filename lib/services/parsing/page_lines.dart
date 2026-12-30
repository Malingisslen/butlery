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

// Match only comment containers, never a partial class like "no-comments".
// A structured recipe inside the box always takes precedence.
const _discussions = {
  'comments',
  'comment-list',
  'commentlist',
  'comments-area',
  'wp-block-comments',
  'disqus_thread',
  'kommentarer',
};

bool _readerDiscussion(Element node) =>
    (_discussions.contains(node.id.toLowerCase()) ||
        node.classes.any((c) => _discussions.contains(c.toLowerCase()))) &&
    !node.attributes.containsKey('itemprop') &&
    node.querySelector(
          '[itemprop="recipeIngredient"], [itemprop="recipeInstructions"], [itemtype*="Recipe"]',
        ) ==
        null;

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

/// Every line the page holds as text, in page order: what the page-line
/// question is asked about, and what an own model would be given (FO-83).
///
/// Unlike [pageLines] it reads the whole page and keeps what CSS alone hides,
/// so a recipe behind a "show recipe" button is there. The AI was measured on
/// exactly these lines (BUT-2609): changing what a line is needs a new
/// measurement.
List<String> pageTextLines(
  Document document, {
  void Function()? onCommentsOmitted,
}) {
  final body = document.body;
  if (body == null) return const [];
  final lines = <String>[];
  final line = StringBuffer();
  void flush() {
    final text = line
        .toString()
        .replaceAll(_invisible, '')
        .replaceAll(_space, ' ')
        .trim();
    if (text.isNotEmpty) lines.add(text);
    line.clear();
  }

  void walk(Node node) {
    for (final child in node.nodes) {
      if (child is Text) {
        line.write(child.data);
      } else if (child is Element) {
        final name = child.localName;
        if (name == 'br') {
          flush();
          continue;
        }
        if (onCommentsOmitted != null && _readerDiscussion(child)) {
          flush();
          onCommentsOmitted();
          continue;
        }
        if (_notText.contains(name) ||
            _hiddenStyle.hasMatch(child.attributes['style'].orEmpty())) {
          continue;
        }
        final block = _blocks.contains(name);
        if (block) flush();
        walk(child);
        if (block) flush();
        if (name == 'td' || name == 'th') line.write(' ');
      }
    }
  }

  walk(body);
  flush();
  return lines;
}

final _space = RegExp(r'[\s\u00a0\u200b]+');
final _invisible = RegExp('[\u200c\u200d\u2060\ufeff\u00ad]');
final _hiddenStyle = RegExp(r'display\s*:\s*none', caseSensitive: false);

const _notText = {
  'script', 'style', 'noscript', 'svg', 'template', 'iframe', 'select', //
  'head',
};

const _blocks = {
  'p', 'div', 'li', 'ul', 'ol', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'tr', //
  'table', 'section', 'article', 'header', 'footer', 'nav', 'aside', 'main',
  'blockquote', 'pre', 'dl', 'dt', 'dd', 'figure', 'figcaption', 'form',
  'fieldset', 'address', 'hr', 'label', 'button', 'option', 'title', 'body',
};
