import 'package:html/dom.dart';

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
  return const [];
}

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
