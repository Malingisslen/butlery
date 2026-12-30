// claude:large-file-ok — answer-key data; splitting it would only scatter the table.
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
    this.words = const {},
    this.week,
    this.remembered,
    this.ask,
    this.allergy = false,
  });

  final String text;
  final EditKind kind;

  /// ISO weekday of a swap, removal, count or avoid.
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

  /// Avoid: the allergens listed, exactly. [day] and [lunch] when it is about
  /// one of them, [tags], [free] and [unread] when a dish was asked for instead.
  final Set<String> avoid;

  /// Avoid: the foods that are no allergen, exactly. Swap: the foods the new
  /// dish must be without.
  final Set<String> words;

  /// Swap: the allergens and foods the whole week is to be without, as the rest
  /// of the sentence says written alone; null when it is about the dish alone.
  final Set<String>? week;

  /// Avoid, and a swap with [week]: the foods the week is to remember. Null
  /// when the case does not say.
  final Set<String>? remembered;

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

  // ---- a swap that also says something of the whole week (BUT-2674) ----
  EditCase(
    'byt tisdag till pasta, vi tål inte nötter',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'Byt tisdag till pasta. Vi tål inte nötter.',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta och vi tål inte nötter',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta\nvi tål inte nötter',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta vi tål inte nötter',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta (vi tål inte nötter)',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta, inga nötter',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta. Utan nötter.',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta, utan nötter',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta och utan nötter',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta, nötfritt',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta, nötallergi',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta för nötallergiker',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta, jag är allergisk mot nötter',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta, nötter tål vi inte',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till fisk, vi tål inte nötter',
    EditKind.swap,
    day: 2,
    tags: {'fisk'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till kycklinggryta. vi tål inte nötter',
    EditKind.swap,
    day: 2,
    free: {'nötter'},
    unread: ['kycklinggryta'],
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt lunch på onsdag till soppa, vi tål inte nötter',
    EditKind.swap,
    day: 3,
    lunch: true,
    tags: {'soppa'},
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag, vi tål inte nötter',
    EditKind.swap,
    day: 2,
    free: {'nötter'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta, vi tål inte nötter och ägg',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter', 'ägg'},
    week: {'nötter', 'ägg'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta utan ägg, vi tål inte nötter',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter', 'ägg'},
    week: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta, vi tål inte lax',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    words: {'lax'},
    week: {'lax'},
    remembered: {'lax'},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta, vi tål inte lök',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    words: {'lök'},
    week: {'lök'},
    remembered: {'lök'},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta, utan ansjovis',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    words: {'ansjovis'},
    week: {'ansjovis'},
    remembered: {'ansjovis'},
    allergy: true,
  ),
  // The dish's own no, as before.
  EditCase(
    'byt tisdag till pasta utan nötter och utan ägg',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    free: {'nötter', 'ägg'},
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta, utan lök',
    EditKind.swap,
    day: 2,
    tags: {'pasta-dish'},
    words: {'lök'},
  ),
  EditCase(
    'byt tisdag till ris, inte pasta',
    EditKind.swap,
    day: 2,
    tags: {'rice-dish'},
    words: {'pasta-dish'},
  ),
  EditCase(
    'byt tisdag till pasta, inte så stark',
    EditKind.notUnderstood,
  ),
  EditCase(
    'byt tisdag utan nötter',
    EditKind.swap,
    day: 2,
    free: {'nötter'},
    allergy: true,
  ),
  // No safe place to part them, so the app asks.
  EditCase(
    'byt tisdag till pasta till Lisa som inte tål nötter',
    EditKind.ask,
    ask: 'nötter',
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta eftersom vi inte tål nötter',
    EditKind.ask,
    ask: 'nötter',
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta, nötter',
    EditKind.ask,
    ask: 'nötter',
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta och nötterna också',
    EditKind.ask,
    ask: 'nötter',
    allergy: true,
  ),
  EditCase(
    'byt tisdag till pasta med räkor, ägg och ost',
    EditKind.ask,
    ask: '',
    allergy: true,
  ),

  // ---- removals ----
  EditCase('ta bort fredag', EditKind.remove, day: 5),
  EditCase('stryk fredag', EditKind.remove, day: 5),
  EditCase('ta bort fredagens middag', EditKind.remove, day: 5),
  EditCase('ta bort lunchen på torsdag', EditKind.remove, day: 4, lunch: true),
  EditCase('ta bort fredag, nej lördag', EditKind.remove, day: 6),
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

  // ---- a food taken away or changed for another ----
  EditCase(
    'ta bort räkor',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'ta bort räkorna',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'ta bort alla räkor',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'ta bort rätter med räkor',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'ta bort räkorna från menyn',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'kan du ta bort räkorna',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'stryk räkorna',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'byt ut räkorna',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase('byt räkor', EditKind.avoid, avoid: {'kräftdjur'}, allergy: true),
  EditCase(
    'ersätt räkorna',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'byt ut räkorna mot något annat',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'inga fler räkor',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'ta bort nötterna',
    EditKind.avoid,
    avoid: {'nötter'},
    allergy: true,
  ),
  EditCase(
    'ta bort räkor och nötter',
    EditKind.avoid,
    avoid: {'kräftdjur', 'nötter'},
    allergy: true,
  ),
  EditCase(
    'ta bort räkor och lök',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    words: {'lök'},
    allergy: true,
  ),
  EditCase(
    'utan lök och räkor',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    words: {'lök'},
    allergy: true,
  ),
  EditCase('ta bort lök', EditKind.avoid, words: {'lök'}),
  EditCase('ta bort löken', EditKind.avoid, words: {'löken'}),
  EditCase('ta bort laxen', EditKind.avoid, words: {'laxen'}),
  EditCase('byt ut kycklingen', EditKind.avoid, words: {'kycklingen'}),
  EditCase('ta bort tacos', EditKind.avoid, words: {'tacos'}),
  EditCase('ta bort riset', EditKind.avoid, words: {'riset'}),
  EditCase('ingen lök', EditKind.avoid, words: {'lök'}),
  EditCase('utan socker', EditKind.avoid, words: {'socker'}),
  EditCase('ingen pasta', EditKind.avoid, words: {'pasta'}),
  // A food that may be an allergy is about the whole week, whatever day is
  // named and however it is said.
  EditCase(
    'ta bort räkorna på fredag',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'ta bort fredagens räkor',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'byt ut räkorna på fredag',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'inga räkor på fredag',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'utan nötter på fredag',
    EditKind.avoid,
    avoid: {'nötter'},
    allergy: true,
  ),
  EditCase(
    'på fredag inga räkor',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'fredag utan räkor',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'vill inte ha räkor på fredag',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'ta bort räkorna på fredag, nej lördag',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'ta bort räkorna till lunch på fredag',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'inga räkor till lunch på fredag',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'inga räkor på fredag och ingen fisk på lördag',
    EditKind.avoid,
    avoid: {'kräftdjur', 'fisk'},
    allergy: true,
  ),
  EditCase(
    'ta bort räkorna och löken på fredag',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    words: {'löken'},
    allergy: true,
  ),
  EditCase('ingen lax på fredag', EditKind.avoid, words: {'lax'}),
  EditCase('ta bort laxen på fredag', EditKind.avoid, words: {'laxen'}),
  EditCase('ta bort grädden på fredag', EditKind.avoid, words: {'grädden'}),
  // Nor may the day narrow a food the app only does not know as an allergen.
  EditCase(
    'ta bort ansjovisen på fredag',
    EditKind.avoid,
    words: {
      'ansjovisen',
    },
  ),
  EditCase('ingen tahini på fredag', EditKind.avoid, words: {'tahini'}),
  EditCase('ta bort hummusen på fredag', EditKind.avoid, words: {'hummusen'}),
  EditCase('ingen couscous på fredag', EditKind.avoid, words: {'couscous'}),
  EditCase('ingen bulgur på fredag', EditKind.avoid, words: {'bulgur'}),
  EditCase('inga nudlar på fredag', EditKind.avoid, words: {'nudlar'}),
  EditCase('ingen pasta på fredag', EditKind.avoid, words: {'pasta'}),
  EditCase('ta bort brödet på fredag', EditKind.avoid, words: {'brödet'}),
  EditCase('ta bort glassen på fredag', EditKind.avoid, words: {'glassen'}),
  EditCase(
    'ta bort löken och pastan på fredag',
    EditKind.avoid,
    words: {
      'löken',
      'pastan',
    },
  ),
  EditCase(
    'inga morötter på fredag',
    EditKind.avoid,
    words: {
      'morötter',
    },
    day: 5,
  ),
  // A plain food goes from the day named.
  EditCase('ta bort löken på fredag', EditKind.avoid, words: {'löken'}, day: 5),
  EditCase('ingen lök på fredag', EditKind.avoid, words: {'lök'}, day: 5),
  EditCase(
    'ta bort löken på fredag, nej lördag',
    EditKind.avoid,
    words: {'löken'},
    day: 6,
  ),
  EditCase(
    'ta bort löken till lunch på fredag',
    EditKind.avoid,
    words: {'löken'},
    day: 5,
    lunch: true,
  ),
  EditCase(
    'ingen lök till lunch på fredag',
    EditKind.avoid,
    words: {'lök'},
    day: 5,
    lunch: true,
  ),
  EditCase(
    'byt ut räkorna mot kyckling',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    tags: {'kyckling'},
    allergy: true,
  ),
  EditCase(
    'byt räkorna till kyckling',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    tags: {'kyckling'},
    allergy: true,
  ),
  EditCase(
    'ersätt räkorna med kyckling',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    tags: {'kyckling'},
    allergy: true,
  ),
  EditCase(
    'byt ut räkorna på fredag mot kyckling',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    tags: {'kyckling'},
    allergy: true,
  ),
  EditCase(
    'byt räkorna mot kyckling på fredag',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    tags: {'kyckling'},
    allergy: true,
  ),
  EditCase(
    'byt fredagens räkor mot kyckling',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    tags: {'kyckling'},
    allergy: true,
  ),
  EditCase(
    'byt fredag från räkor till kyckling',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    tags: {'kyckling'},
    allergy: true,
  ),
  EditCase(
    'byt räkorna mot något utan nötter',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    free: {'nötter'},
    allergy: true,
  ),
  // The food that goes must not come back as the dish asked for.
  EditCase(
    'byt fredagens lök mot kyckling',
    EditKind.avoid,
    words: {'lök'},
    day: 5,
    tags: {'kyckling'},
  ),
  EditCase(
    'byt fredagens pasta mot ris',
    EditKind.avoid,
    words: {'pasta'},
    tags: {'rice-dish'},
  ),
  EditCase('byt fredagens pasta', EditKind.avoid, words: {'pasta'}),
  // A no after the new dish is about the week, not only about that dish.
  EditCase(
    'byt räkorna mot kyckling, vi tål inte nötter',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'byt räkorna mot kyckling vi tål inte nötter',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'byt löken mot pasta, inga nötter',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'byt löken mot pasta, utan nötter',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'byt ut löken mot pasta, nötallergi',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase('byt löken mot pasta, nötter', EditKind.oneAtATime, allergy: true),
  // Voice input ends its sentences.
  EditCase(
    'byt räkorna mot kyckling. utan nötter',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'Byt räkorna mot kyckling. Utan nötter.',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'byt räkorna mot kyckling! nötfritt',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'byt räkorna mot kyckling\nutan nötter',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'kan du byta räkorna mot kyckling? utan nötter',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'byt räkorna mot kyckling… utan nötter',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'Hej! Byt räkorna mot kyckling. Tack!',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    tags: {'kyckling'},
    allergy: true,
  ),
  EditCase(
    'Ta bort räkorna.',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    allergy: true,
  ),
  EditCase(
    'byt räkorna mot kyckling på fredag, nötter ger utslag',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'byt räkorna mot kyckling och nötterna också',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'byt räkorna mot kyckling och utan nötter',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'byt räkorna mot kyckling, nötfritt',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'byt räkorna mot pasta utan nötter hela veckan',
    EditKind.oneAtATime,
    allergy: true,
  ),
  EditCase(
    'byt räkorna mot pasta utan nötter och utan ägg',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    tags: {'pasta-dish'},
    free: {'nötter', 'ägg'},
    allergy: true,
  ),
  EditCase(
    'byt räkorna mot nötfri pasta',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    tags: {'pasta-dish'},
    free: {'nötter'},
    allergy: true,
  ),
  // A word that may change what is to go, or that the app does not know.
  EditCase(
    'ta bort räkorna men inte laxen',
    EditKind.ask,
    ask: '',
    allergy: true,
  ),
  EditCase('ta bort pasta med räkor', EditKind.ask, ask: '', allergy: true),
  EditCase('ta bort räkorna idag', EditKind.ask, ask: '', allergy: true),
  EditCase('inga räkor idag', EditKind.ask, ask: '', allergy: true),
  EditCase('ta bort räkorna till lunch', EditKind.ask, ask: '', allergy: true),
  EditCase(
    'ta bort lök från fredagens gryta',
    EditKind.ask,
    ask: '',
    allergy: true,
  ),
  EditCase('ta bort räkkor', EditKind.ask, ask: '', allergy: true),
  EditCase('ta bort blorp', EditKind.ask, ask: '', allergy: true),
  EditCase('ta bort räkpastan', EditKind.ask, ask: 'kräftdjur', allergy: true),
  EditCase(
    'byt räkorna mot något räkfritt',
    EditKind.ask,
    ask: '',
    allergy: true,
  ),
  EditCase(
    'på fredag, nötter tål vi inte',
    EditKind.avoid,
    avoid: {'nötter'},
    allergy: true,
  ),
  EditCase(
    'på fredag klarar vi inte nötter',
    EditKind.avoid,
    avoid: {'nötter'},
    allergy: true,
  ),
  EditCase(
    'vi får gäster på fredag, inga nötter',
    EditKind.avoid,
    avoid: {'nötter'},
    allergy: true,
  ),
  EditCase('ta bort räkorna och vi blir 6 på lördag', EditKind.oneAtATime),
  EditCase('ta bort räkor fredag och lördag', EditKind.oneAtATime),
  EditCase('ta bort fredag och räkorna', EditKind.oneAtATime),
  EditCase(
    'ingen lök på fredag och ingen svamp på lördag',
    EditKind.oneAtATime,
  ),
  EditCase('utan lök, mer fisk', EditKind.oneAtATime),
  EditCase('utan ägg, pasta', EditKind.oneAtATime),
  EditCase('ta bort alla middagar', EditKind.notUnderstood),
  EditCase('ta bort lunchen', EditKind.notUnderstood),
  EditCase('byt ut veckan', EditKind.notUnderstood),
  EditCase('inget krångel', EditKind.notUnderstood),
  EditCase('kyckling men utan lök', EditKind.notUnderstood),
  EditCase('byt fredag pasta', EditKind.swap, day: 5, tags: {'pasta-dish'}),
  EditCase('byt tisdag till räkor', EditKind.swap, day: 2, tags: {'räkor'}),
  EditCase('byt tisdag till en annan rätt', EditKind.swap, day: 2),

  // ---- what the week remembers of a food taken away (BUT-2674) ----
  EditCase(
    'ta bort ansjovisen',
    EditKind.avoid,
    words: {'ansjovisen'},
    remembered: {'ansjovisen'},
  ),
  EditCase(
    'ta bort laxen',
    EditKind.avoid,
    words: {'laxen'},
    remembered: {'laxen'},
  ),
  EditCase(
    'ta bort tahinin',
    EditKind.avoid,
    words: {'tahinin'},
    remembered: {'tahinin'},
  ),
  EditCase(
    'ta bort hummusen',
    EditKind.avoid,
    words: {'hummusen'},
    remembered: {'hummusen'},
  ),
  EditCase(
    'ta bort brödet',
    EditKind.avoid,
    words: {'brödet'},
    remembered: {'brödet'},
  ),
  EditCase(
    'ta bort nudlarna',
    EditKind.avoid,
    words: {'nudlarna'},
    remembered: {'nudlarna'},
  ),
  EditCase(
    'ta bort löken',
    EditKind.avoid,
    words: {'löken'},
    remembered: {},
  ),
  EditCase(
    'ta bort potatisen',
    EditKind.avoid,
    words: {'potatisen'},
    remembered: {},
  ),
  EditCase(
    'ta bort kycklingen',
    EditKind.avoid,
    words: {'kycklingen'},
    remembered: {},
  ),
  EditCase(
    'ta bort pastan',
    EditKind.avoid,
    words: {'pastan'},
    remembered: {},
  ),
  EditCase(
    'ta bort pizzan',
    EditKind.avoid,
    words: {'pizzan'},
    remembered: {},
  ),
  EditCase(
    'ta bort soppan',
    EditKind.avoid,
    words: {'soppan'},
    remembered: {},
  ),
  EditCase(
    'ta bort köttbullarna',
    EditKind.avoid,
    words: {'köttbullarna'},
    remembered: {},
  ),
  EditCase(
    'byt fredagens tacos',
    EditKind.avoid,
    words: {'tacos'},
    remembered: {},
  ),
  EditCase(
    'ta bort räkorna och löken på fredag',
    EditKind.avoid,
    avoid: {'kräftdjur'},
    words: {'löken'},
    remembered: {},
    allergy: true,
  ),
  EditCase(
    'ta bort nötterna',
    EditKind.avoid,
    avoid: {'nötter'},
    remembered: {},
    allergy: true,
  ),
  // An allergy makes the week remember all that is named.
  EditCase(
    'vi tål inte lax',
    EditKind.avoid,
    words: {'lax'},
    remembered: {'lax'},
  ),
  EditCase(
    'vi tål inte lök',
    EditKind.avoid,
    words: {'lök'},
    remembered: {'lök'},
  ),
  EditCase(
    'vi tål inte pasta',
    EditKind.avoid,
    words: {'pasta'},
    remembered: {'pasta', 'pasta-dish'},
  ),
  EditCase(
    'vi tål inte peston',
    EditKind.avoid,
    words: {'peston'},
    remembered: {'peston'},
  ),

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
