const linkedRecipeCode = 'Abcdefghij0123456789Zz';

/// What `getLinkedRecipe` answers for an ordinary recipe
/// (`LinkedRecipeAnswer` in `functions/src/recipes/recipe-link-view.ts`), in
/// the loosely typed maps the functions plugin hands over.
Map<Object?, Object?> linkedRecipeAnswer([
  Map<String, Object?> changes = const {},
]) => <Object?, Object?>{
  'title': 'Dillkött',
  'timeMinutes': 45,
  'portions': 4,
  'yieldText': null,
  'source': <Object?, Object?>{
    'site': 'recept.example',
    'url': 'https://recept.example/dillkott',
  },
  'ingredients': <Object?>[
    <Object?, Object?>{
      'heading': '',
      'rows': <Object?>['1 kg kalvkött'],
    },
    <Object?, Object?>{
      'heading': 'Sås',
      'rows': <Object?>['3 dl grädde', '1 kvist dill'],
    },
  ],
  'steps': <Object?>[
    <Object?, Object?>{
      'heading': '',
      'rows': <Object?>['Koka köttet.'],
    },
    <Object?, Object?>{
      'heading': 'Sås',
      'rows': <Object?>['Red av såsen.'],
    },
  ],
  'missingParts': <Object?>[],
  'photoUrl': 'https://butlery.se/r/$linkedRecipeCode/bild',
  ...changes,
};
