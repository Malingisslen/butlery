/// Cooking method and dish type tag calculation for Phase 1.
class Phase1MethodCalculator {
  /// Calculates cooking method tags from instructions.
  ///
  /// Uses word boundary matching to avoid false positives from substrings.
  /// Normalizes dashes/underscores for consistent matching.
  static Set<String> calculateCookingMethodTags(List<String> instructions) {
    final tags = <String>{};
    final text = instructions
        .join(' ')
        .toLowerCase()
        .replaceAll('-', '')
        .replaceAll('_', '');

    // Matches word at start boundary only, allowing Swedish suffixes
    // (e.g., "grilla"/"grillad"/"grillar" all match "grill").
    // Intentionally different from TagPhase1Base.containsSwedishWord which
    // checks both boundaries — here we need suffix flexibility.
    bool hasWord(String word) {
      final pattern = RegExp('(?:^|[^a-zåäö])$word', caseSensitive: false);
      return pattern.hasMatch(text);
    }

    // Whole-word match for English cooking terms so substrings never fire.
    bool hasExactWord(String word) {
      final pattern = RegExp(
        '(?:^|[^a-zåäö])$word(?=\$|[^a-zåäö])',
        caseSensitive: false,
      );
      return pattern.hasMatch(text);
    }

    // "baking powder" and "baking soda" are ingredients, not oven baking.
    final hasEnglishBake = RegExp(
      r'(?:^|[^a-zåäö])(?:oven|bake[ds]?|baking(?!\s+(?:powder|soda)\b)|roast(?:ed|ing|s)?)(?=$|[^a-zåäö])',
      caseSensitive: false,
    ).hasMatch(text);
    final hasDegreesF =
        text.contains('°f') ||
        RegExp(
          r'(?:^|[^a-zåäö])degrees?\s*f(?=$|[^a-zåäö])',
          caseSensitive: false,
        ).hasMatch(text);

    if ((hasWord('ugn') ||
            text.contains('°c') ||
            hasWord('grader') ||
            hasEnglishBake ||
            hasDegreesF) &&
        !hasWord('mikro') &&
        !hasWord('micro')) {
      tags.add('ugnsbakad');
    }

    final hasEnglishFry = RegExp(
      r'(?:^|[^a-zåäö])(?:(?<!deep\s?)(?<!air\s?)(?<!stir\s?)(?:fry|fried|frying)|'
      r'panfry|panfried|panfrying|saut[eé](?:ed|ing|s)?|sear(?:ed|ing|s)?)(?=$|[^a-zåäö])',
      caseSensitive: false,
    ).hasMatch(text);
    if (hasWord('stek') || hasWord('bryn') || hasEnglishFry) {
      tags.add('stekt');
    }
    if (hasWord('grill') ||
        hasExactWord('broil') ||
        hasExactWord('broiled') ||
        hasExactWord('broiling') ||
        hasExactWord('barbecue') ||
        hasExactWord('bbq')) {
      tags.add('grillad');
    }

    if (hasWord('koka') ||
        (hasWord('kok') && !text.contains('kokos')) ||
        hasWord('sjud') ||
        hasExactWord('boil') ||
        hasExactWord('boiled') ||
        hasExactWord('boiling') ||
        hasExactWord('simmer') ||
        hasExactWord('simmered') ||
        hasExactWord('simmering')) {
      tags.add('kokt');
    }

    if (hasWord('ångkok') ||
        hasWord('ånga') ||
        hasExactWord('steam') ||
        hasExactWord('steamed') ||
        hasExactWord('steaming')) {
      tags.add('ångkokt');
    }
    if (hasWord('pochera') ||
        hasWord('pocherad') ||
        hasExactWord('poach') ||
        hasExactWord('poached') ||
        hasExactWord('poaching')) {
      tags.add('pocherad');
    }
    if (hasWord('fritera') ||
        hasWord('friterad') ||
        hasWord('fritering') ||
        text.contains('deepfry') ||
        text.contains('deep fry') ||
        text.contains('deepfried') ||
        text.contains('deep fried') ||
        text.contains('deepfrying') ||
        text.contains('deep frying')) {
      tags.add('friterad');
    }

    if (text.contains('airfryer') || text.contains('air fryer')) {
      tags.add('airfryer');
    }
    if (text.contains('slow cooker') || text.contains('crock pot')) {
      tags.add('slow-cooker');
    }
    if (hasWord('tryckkokare') ||
        text.contains('instant pot') ||
        text.contains('pressure cooker')) {
      tags.add('tryckkokare');
    }
    if (text.contains('sous vide') || text.contains('sous-vide')) {
      tags.add('sous-vide');
    }
    if (hasWord('wok') ||
        text.contains('stirfry') ||
        text.contains('stir fry') ||
        text.contains('stirfried') ||
        text.contains('stir fried')) {
      tags.add('wokad');
    }
    if (hasWord('micro') || hasWord('mikro')) tags.add('microugn');
    if (hasWord('rök') && !hasWord('röra') && !hasWord('rörelse')) {
      tags.add('rökt');
    }

    return tags;
  }

  static final RegExp _biffDish = RegExp(
    r'(?<![a-zåäö])(pann)?biff(?!tomat)',
  );

  /// Calculates dish type tags from recipe title.
  static Set<String> calculateDishTypeTags(String title) {
    final tags = <String>{};
    final titleLower = title.toLowerCase();

    const dishTypes = {
      'soppa': ['soppa', 'buljong'],
      'sallad': ['sallad'],
      'gryta': ['gryta'],
      'gratäng': ['gratäng'],
      'curry': ['curry'],
      'smörgås': ['smörgås', 'macka'],
      'hamburgare': ['hamburgare', 'burger'],
      'pizza': ['pizza'],
      'taco': ['taco', 'tacos'],
      'bowl': ['bowl', 'poké', 'poke'],
      'paj': ['paj', 'pie', 'quiche'],
      'kaka': ['kaka', 'tårta'],
      'bröd': ['bröd'],
      'köttbullar': ['köttbull'],
      'omelett': ['omelett'],
      'pannkaka': ['pannkak', 'crêpe', 'crepe'],
      'våffla': ['våffl'],
      'smoothie': ['smoothie'],
      'wok': ['wok'],
      'dipp': ['dipp', 'dip'],
      'sås': ['sås'],
      'risotto': ['risotto'],
      'lasagne': ['lasagne', 'lasagnette'],
      'pytt': ['pytt'],
    };

    // English dish words matched with word boundaries to avoid substring false
    // positives (e.g. "bread" in "breadcrumbs" or "cake" in "pancake").
    const englishDishTypes = {
      'soppa': ['soup', 'soups', 'broth', 'chowder', 'bisque'],
      'sallad': ['salad', 'salads'],
      'gryta': ['stew', 'stews', 'casserole', 'casseroles'],
      'gratäng': ['gratin'],
      'smörgås': ['sandwich', 'sandwiches'],
      'kaka': ['cake', 'cakes'],
      'bröd': ['bread', 'breads'],
      'köttbullar': ['meatball', 'meatballs'],
      'omelett': ['omelet', 'omelets'],
      'pannkaka': ['pancake', 'pancakes'],
      'våffla': ['waffle', 'waffles'],
      'wok': ['stir-fry', 'stir fry'],
      'sås': ['sauce', 'gravy'],
      'lasagne': ['lasagna'],
    };

    // A word that begins with "biff", or "pannbiff": not the tomato, and not
    // the patties in "morotsbiffar".
    if (_biffDish.hasMatch(titleLower)) tags.add('biff');

    final isPancake =
        titleLower.contains('pannkak') || titleLower.contains('pancake');
    for (final entry in dishTypes.entries) {
      for (final keyword in entry.value) {
        if (titleLower.contains(keyword)) {
          if (entry.key == 'kaka' && isPancake) {
            continue;
          }
          tags.add(entry.key);
          break;
        }
      }
    }

    for (final entry in englishDishTypes.entries) {
      if (tags.contains(entry.key)) continue;
      if (entry.key == 'kaka' && isPancake) continue;
      for (final keyword in entry.value) {
        final pattern = RegExp(
          '(?:^|[^a-zåäö])${RegExp.escape(keyword)}(?=\$|[^a-zåäö])',
          caseSensitive: false,
        );
        if (pattern.hasMatch(titleLower)) {
          tags.add(entry.key);
          break;
        }
      }
    }

    return tags;
  }
}
