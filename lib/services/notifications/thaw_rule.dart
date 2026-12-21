/// Which kind of frozen food needs to come out the evening before.
enum ThawKind { mince, poultry, fish, shellfish, bread, sausage, meat }

/// Pure rule for the thaw reminder: only food that has to be thawed counts.
/// Vegetables and berries that are cooked frozen (peas, spinach) never do, so
/// a freezer shelf guessed from a product's usual storage cannot cause a
/// "take out the peas" notification.
abstract final class ThawRule {
  static const List<(ThawKind, List<String>)> _stems = [
    (ThawKind.mince, ['färs']),
    (
      ThawKind.poultry,
      ['kyckling', 'kalkon', 'anka', 'lårfilé', 'vingar'],
    ),
    (
      ThawKind.shellfish,
      ['räka', 'räkor', 'skaldjur', 'mussl', 'bläckfisk', 'hummer', 'krabba'],
    ),
    (
      ThawKind.fish,
      [
        'fisk',
        'lax',
        'torsk',
        'sej',
        'kolja',
        'rödspätta',
        'makrill',
        'abborre',
        'gös',
        'röding',
        'hälleflundra',
        'tonfisk',
        'pangasius',
        'rödtunga',
        'gädda',
      ],
    ),
    (
      ThawKind.bread,
      [
        'bröd',
        'baguette',
        'limpa',
        'ciabatta',
        'focaccia',
        'pizza',
        'lasagne',
        'färdigrätt',
      ],
    ),
    (ThawKind.sausage, ['korv', 'bacon', 'pancetta', 'skinka']),
    (
      ThawKind.meat,
      [
        'kött',
        'fläsk',
        'lamm',
        'biff',
        'entrecote',
        'oxfilé',
        'ytterfilé',
        'innerfilé',
        'högrev',
        'karré',
        'kotlett',
        'revben',
        'bringa',
        'schnitzel',
        'pannbiff',
        'lever',
        'filé',
      ],
    ),
  ];

  /// Words that make a name something that is not thawed: stock, sauces,
  /// crumbs, tinned or dry goods.
  static const List<String> _notThawed = [
    'buljong',
    'fond',
    'krydda',
    'kryddmix',
    'sås',
    'ströbröd',
    'knäckebröd',
    'brödsmulor',
    'smulor',
    'pulver',
    'tärning',
    'ostron',
    'ansjovis',
    'sardell',
    'soja',
    'paté',
    'pastej',
    'pesto',
    'kaviar',
    'extrakt',
    'kokos',
    'burk',
    'konserv',
    'torkad',
    'mjölk',
    'grädde',
    'hamburgerbröd',
  ];

  static final RegExp _fresh = RegExp('färsk[a-zåäö]*');

  /// The kind of thaw an ingredient line needs, or null when it needs none.
  static ThawKind? kindOf(String ingredientName) {
    // "färsk" (fresh) contains "färs" (mince): remove it before matching.
    final name = ingredientName.toLowerCase().replaceAll(_fresh, ' ');
    for (final word in _notThawed) {
      if (name.contains(word)) return null;
    }
    for (final (kind, stems) in _stems) {
      for (final stem in stems) {
        if (name.contains(stem)) return kind;
      }
    }
    return null;
  }

  /// The freezer item that has to be taken out for a dish, or null. A dish
  /// needs thawing when one of its ingredient lines is of the same kind as an
  /// item the freezer holds.
  static String? freezerItemFor({
    required Iterable<String> ingredientNames,
    required Map<ThawKind, String> freezerByKind,
  }) {
    for (final name in ingredientNames) {
      final kind = kindOf(name);
      final item = kind == null ? null : freezerByKind[kind];
      if (item != null) return item;
    }
    return null;
  }

  /// The thawable freezer items, first of each kind.
  static Map<ThawKind, String> freezerByKind(Iterable<String> freezerItems) {
    final byKind = <ThawKind, String>{};
    for (final item in freezerItems) {
      final kind = kindOf(item);
      if (kind != null) byKind.putIfAbsent(kind, () => item);
    }
    return byKind;
  }
}
