import 'package:html/dom.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';

/// Steps read from the page's own HTML, for a recipe whose structured data
/// names no `recipeInstructions` (Zeta lists its steps only in the page).
///
/// A list counts only when it sits inside the recipe (a schema.org `Recipe`
/// item, or an element whose class names a recipe) and the list itself or a
/// wrapper inside that recipe is named as steps. The first such list with
/// any text is taken whole, never merged with another, so menus and
/// ingredient lists elsewhere on the page cannot ride along.
List<String> recipeStepsFromHtml(Document document) {
  for (final list in document.querySelectorAll('ol, ul')) {
    if (!_namedAsStepsInsideRecipe(list)) continue;
    final steps = [
      for (final item in list.children)
        if (item.localName == 'li') ?_itemText(item),
    ];
    if (steps.isNotEmpty) return steps;
  }
  return _numberedParagraphs(document);
}

/// Hemköp writes "1. Vispa ...", "2. Tillsätt ..." as paragraphs in a box no
/// name tells apart. Three or more in order from 1 are a method.
List<String> _numberedParagraphs(Document document) {
  for (final first in document.querySelectorAll('p')) {
    final steps = <String>[];
    for (
      Element? at = first;
      at != null && at.localName == 'p';
      at = at.nextElementSibling
    ) {
      final match = _numbered.firstMatch((_itemText(at)).orEmpty());
      if (match?.group(1) != '${steps.length + 1}') break;
      steps.add(match!.group(2)!);
    }
    if (steps.length >= 3 && IngredientRowJudge.opensOnVerb(steps.first)) {
      return steps;
    }
  }
  return const [];
}

final _numbered = RegExp(r'^(\d{1,2})[.)]\s+(\S.*)$');

final _stepsName = RegExp(
  'instruction|method|direction|step|preparation',
  caseSensitive: false,
);

bool _namedAsStepsInsideRecipe(Element list) {
  var namedAsSteps = false;
  Element? node = list;
  // Themes put recipe-ish classes on <body>, which would make every
  // "payment-method" list on the page count as steps.
  while (node != null && node.localName != 'body' && node.localName != 'html') {
    final name = '${node.className} ${node.id}';
    // A page's path to the recipe can stand in the same box as the method.
    if (!namedAsSteps &&
        (node.localName == 'nav' ||
            name.toLowerCase().contains('breadcrumb'))) {
      return false;
    }
    if (_stepsName.hasMatch(name)) namedAsSteps = true;
    if (namedAsSteps && _isRecipeContainer(node)) return true;
    node = node.parent;
  }
  return false;
}

bool _isRecipeContainer(Element element) {
  final itemType = element.attributes['itemtype'];
  if (element.attributes.containsKey('itemscope') &&
      itemType != null &&
      itemType.contains('Recipe')) {
    return true;
  }
  return element.className.toLowerCase().contains('recipe');
}

String? _itemText(Element item) {
  final text = item.text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text.isEmpty ? null : text;
}

/// The li, p and span under [element] that each hold a step. A box around
/// others is one step, unless the boxes inside it hold all it says: read both
/// ways, `<li><span>Skala löken.</span></li>` would be the same step twice.
List<Element> stepBoxes(Element element) => [
  for (final child in element.children)
    if (const {'li', 'p', 'span'}.contains(child.localName))
      ..._stepsIn(child)
    else
      ...stepBoxes(child),
];

List<Element> _stepsIn(Element box) {
  final inside = stepBoxes(box);
  final blocks = inside.where((e) => e.localName != 'span').toList();
  String solid(String text) => text.replaceAll(RegExp(r'\s+'), '');
  return blocks.isNotEmpty &&
          solid(blocks.map((e) => e.text).join()) == solid(box.text)
      ? inside
      : [box];
}
