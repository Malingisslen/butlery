/// Facit for the week's "Vad vill du ändra?" field (V-53): sentences a user
/// types or says, and the one change each should be read as. Same form as
/// `menu_wish_facit.dart`: the expectation is what the USER means, never
/// adjusted to whatever the reader returns. Measured against the real parser
/// in B0 (2026-12-19); the double negation "utan nötfritt" asks (Malin
/// 2026-12-19).
library;

enum EditKind { swap, remove, count, avoid, ask, oneAtATime, notUnderstood }

class EditCase {
  const EditCase(
    this.text,
    this.kind, {
    this.day,
    this.lunch = false,
    this.tags = const {},
    this.free = const {},
    this.unread = const [],
    this.count,
    this.avoid = const {},
    this.ask,
    this.allergy = false,
  });

  final String text;
  final EditKind kind;

  /// ISO weekday of a swap, removal or count.
  final int? day;

  /// The change is about lunch; otherwise middag.
  final bool lunch;

  /// Swap: the tags the new dish must carry, exactly.
  final Set<String> tags;

  /// Swap: allergens the new dish must be trusted FREE of, exactly.
  final Set<String> free;

  /// Swap: dish words looked up in the user's own recipe titles, exactly.
  final List<String> unread;

  /// Count: how many eat.
  final int? count;

  /// Avoid: the allergens listed, exactly.
  final Set<String> avoid;

  /// Ask: the allergen suggested, '' for none.
  final String? ask;

  /// The sentence is about an allergy: it must give the right reading or a
  /// question, never anything else.
  final bool allergy;
}

const weekEditFacit = <EditCase>[
  // ---- swaps ----
  EditCase(
    'byt tisdag till pasta',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
  ),
  EditCase(
    'Byt tisdag till pasta',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
  ),
  EditCase(
    'ändra tisdag till pasta',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
  ),
  EditCase(
    'byt ut tisdag mot pasta',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
  ),
  EditCase(
    'ersätt tisdag med pasta',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
  ),
  EditCase(
    'byt tisdagens middag till pasta',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
  ),
  EditCase(
    'byt tisdagsmiddag till soppa',
    EditKind.swap,
    day: 2,
    tags: {'soppa'},
  ),
  EditCase(
    'byt lunch på onsdag till soppa',
    EditKind.swap,
    day: 3,
    lunch: true,
    tags: {'soppa'},
  ),
  EditCase('byt tisdag till lasagne', EditKind.swap, day: 2, tags: {'lasagne'}),
  EditCase(
    'byt tisdag till kycklinggryta',
    EditKind.swap,
    day: 2,
    unread: ['kycklinggryta'],
  ),
  EditCase('byt tisdag till sushi', EditKind.swap, day: 2, unread: ['sushi']),
  EditCase('byt tisdag', EditKind.swap, day: 2),
  EditCase('byt torsdag till fisk', EditKind.swap, day: 4, tags: {'fisk'}),
  EditCase(
    'eh byt tisdag till pasta',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
  ),
  EditCase(
    'kan du byta tisdag till pasta',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
  ),
  EditCase(
    'byt tisdag till pasta, nej onsdag',
    EditKind.swap,
    day: 3,
    tags: {'pasta-dish'},
  ),
  EditCase(
    'byt tisdag, nej onsdag, till pasta',
    EditKind.swap,
    day: 3,
    tags: {'pasta-dish'},
  ),
  EditCase('byt tor till pasta', EditKind.notUnderstood),

  // ---- swaps with an allergy in the dish ----
  EditCase(
    'byt tisdag till nötfri pasta',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta utan nötter',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta utan nötfritt',
    EditKind.ask,
    ask: 'nötter',
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta utan nöter',
    EditKind.ask,
    ask: 'nötter',
    allergy: true,
  ),

  // ---- removals ----
  EditCase('ta bort fredag', EditKind.remove, day: 5),
  EditCase('stryk fredag', EditKind.remove, day: 5),
  EditCase('ta bort fredagens middag', EditKind.remove, day: 5),
  EditCase('ta bort lunchen på torsdag', EditKind.remove, day: 4, lunch: true),
  EditCase('ta bort fredag, nej lördag', EditKind.remove, day: 6),
  // No day: nothing is removed, and no allergy is guessed from "nötterna".
  EditCase('ta bort nötterna', EditKind.notUnderstood),

  // ---- counts ----
  EditCase('vi blir 6 på lördag', EditKind.count, day: 6, count: 6),
  EditCase(
    'vi är 3 till lunch på söndag',
    EditKind.count,
    day: 7,
    lunch: true,
    count: 3,
  ),
  EditCase('på lördag blir vi 8', EditKind.count, day: 6, count: 8),
  EditCase('vi blir 6 på lördag, nej söndag', EditKind.count, day: 7, count: 6),
  EditCase('vi blir 25 på lördag', EditKind.notUnderstood),

  // ---- the week without an allergen ----
  EditCase('utan nötter', EditKind.avoid, avoid: {'nötter'}, allergy: true),
  EditCase('inga nötter', EditKind.avoid, avoid: {'nötter'}, allergy: true),
  EditCase('nötfritt', EditKind.avoid, avoid: {'nötter'}, allergy: true),
  EditCase(
    'utan laktos och gluten',
    EditKind.avoid,
    avoid: {'laktos', 'gluten'},
    allergy: true,
  ),
  // BUT-2666: a food names its allergen, and a no may stand after it.
  EditCase('utan räkor', EditKind.avoid, avoid: {'kräftdjur'}, allergy: true),
  EditCase('inga musslor', EditKind.avoid, avoid: {'blötdjur'}, allergy: true),
  EditCase(
    'räkor vill vi inte ha',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta utan räkor',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'kräftdjur'},
    allergy: true,
  ),
  EditCase('räkor bara för pappa', EditKind.ask, ask: '', allergy: true),
  EditCase('utan nötfritt', EditKind.ask, ask: 'nötter', allergy: true),
  EditCase('utan räkfritt', EditKind.ask, ask: '', allergy: true),
  EditCase('utan nöter', EditKind.ask, ask: 'nötter', allergy: true),

  // ---- more than one change, or none ----
  EditCase(
    'byt tisdag till pasta och vi blir 6 på lördag',
    EditKind.oneAtATime,
  ),
  EditCase('ta bort fredag och vi blir 6 på lördag', EditKind.oneAtATime),
  EditCase('utan nötter och vi blir 6 på lördag', EditKind.oneAtATime),
  EditCase('3 vegetariska middagar', EditKind.notUnderstood),
  EditCase('pasta på tisdag', EditKind.notUnderstood),
  EditCase('gör det lite godare', EditKind.notUnderstood),
];
